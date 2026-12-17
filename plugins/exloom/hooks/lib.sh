#!/usr/bin/env bash
# exloom — shared hook library. SOURCED by the hooks; never executed directly.
#
# Checklist validation, branch classification and JSON extraction live here so
# that every hook answers "is this branch reviewed?" the same way. Two hooks with
# their own copy of that logic drift, and the drift shows up as a push refused
# for a reason no other hook agrees with.
#
# All functions assume the caller has already cd'd to the repo root when they
# touch git. Every git failure fails OPEN (return/exit 0 at the call site) —
# exloom blocks on missing evidence, never on an infrastructure hiccup.

# Resolved once, so block messages can print a command that actually runs.
# `${CLAUDE_PLUGIN_ROOT}` is interpolated into plugin.json by the harness and is
# NOT set in the Bash tool environment, so a remediation command built from it
# would fail with "No such file or directory" and leave the bypass as the only
# reachable option.
EXLOOM_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"

# Repository policy (.exloom.yml), loaded once here so every hook reads it
# through the same functions. A push gate and a /review-init that each parsed the
# file their own way would eventually disagree about a change's tier, and that
# disagreement surfaces as a block nobody can explain.
# shellcheck source=/dev/null
[[ -r "$EXLOOM_LIB_DIR/policy.sh" ]] && . "$EXLOOM_LIB_DIR/policy.sh"

# ---------- JSON field extraction (jq -> python3 -> sed) ----------
# Extract a top-level string field from hook input. Args: <json> <field>.
# The sed fallback truncates at the first quote, so callers that need a value
# which may contain quotes (a shell command) must NOT rely on it — see the raw
# fallback in block-unverified-push.sh.
exloom_json_field() {
  local json="$1" field="$2" out=""
  if command -v jq >/dev/null 2>&1; then
    out="$(printf '%s' "$json" | jq -r --arg f "$field" '.[$f] // empty' 2>/dev/null || true)"
  fi
  if [[ -z "$out" ]] && command -v python3 >/dev/null 2>&1; then
    out="$(printf '%s' "$json" | FIELD="$field" python3 -I -c 'import json,os,sys
try:
    print(json.load(sys.stdin).get(os.environ["FIELD"],""))
except Exception:
    print("")' 2>/dev/null || true)"
  fi
  if [[ -z "$out" ]]; then
    out="$(printf '%s' "$json" | _exloom_sed_str "$field")"
  fi
  out="${out//$'\r'$'\n'/$'\n'}"   # see exloom_tool_input: jq on Windows emits CRLF
  printf '%s' "$out"
}

# Read a JSON string value with sed, when neither jq nor python3 is available.
#
# Do not "simplify" this to `s/.*"key" *: *"\([^"]*\)".*/\1/`. That form fails
# open twice over: `[^"]*` stops at the first quote byte, truncating any value
# containing an escaped quote, and the leading `.*` is greedy, so it matches the
# LAST occurrence of the key rather than the first.
#
# Here `\\.` consumes an escaped pair before `[^"\\]` can stop on it, and
# `head -1` takes the first occurrence. The value stays JSON-escaped, which is
# what shape-matching wants — `\"` is not a quote character in the command.
_exloom_sed_str() {
  grep -o "\"$1\"[[:space:]]*:[[:space:]]*\"\(\\\\.\|[^\"\\\\]\)*\"" 2>/dev/null \
    | head -1 | sed -e "s/^\"$1\"[[:space:]]*:[[:space:]]*\"//" -e 's/"$//'
}

# Remove heredoc BODIES and here-string operands, keeping everything else, so a
# scanner sees write targets rather than prose.
#
# Commands AFTER the terminator must still be scanned. Truncating at the first
# `<<` would let `cat <<< '' ; rm <target>` through, which is the whole reason a
# scanner cannot simply ignore everything past a redirection.
#
# Written with bash string operations rather than awk: the caller flattens
# newlines first, so there is nothing awk buys here, and a small awk program
# nested inside three layers of quoting is far harder to test on its own.
exloom_strip_heredocs() {
  local s="$1" pre rest tag
  # A here-string carries a word, not a body.
  s="$(printf '%s' "$s" | sed -E "s/<<<[[:space:]]*(\"[^\"]*\"|'[^']*'|[^[:space:];&|]*)/ /g")"
  while [[ "$s" == *"<<"* ]]; do
    pre="${s%%<<*}"
    rest="${s#*<<}"
    rest="${rest#-}"                       # <<- strips leading tabs in the body
    rest="${rest#"${rest%%[![:space:]]*}"}" # skip space between << and the tag
    tag="${rest%%[[:space:]]*}"
    tag="${tag//\'/}"; tag="${tag//\"/}"
    if [[ -z "$tag" ]]; then s="$pre"; break; fi
    rest="${rest#*"$tag"}"
    # Keep whatever follows the terminator: commands after a heredoc are
    # ordinary commands and must still be scanned.
    if [[ "$rest" == *" $tag "* ]]; then
      s="$pre ${rest#*" $tag "}"
    else
      s="$pre"   # unterminated body: nothing after it can be a target
    fi
  done
  printf '%s' "$s"
}

# Read a key from the NESTED tool_input object. Same ladder, same reasons.
# Every hook that gates a tool call must use this rather than scanning the raw
# payload: a hook that cannot parse its input must not conclude "allow".
exloom_tool_input() {
  local json="$1" key="$2" out=""
  if command -v jq >/dev/null 2>&1; then
    out="$(printf '%s' "$json" | jq -r --arg k "$key" '.tool_input[$k] // empty' 2>/dev/null || true)"
  fi
  if [[ -z "$out" ]] && command -v python3 >/dev/null 2>&1; then
    out="$(printf '%s' "$json" | KEY="$key" python3 -I -c 'import json,os,sys
try:
    v = (json.load(sys.stdin).get("tool_input") or {}).get(os.environ["KEY"], "")
    print(v if isinstance(v, str) else "")
except Exception:
    print("")' 2>/dev/null || true)"
  fi
  if [[ -z "$out" ]]; then
    out="$(printf '%s' "$json" | _exloom_sed_str "$key")"
  fi
  # jq built for Windows writes CRLF, so a multi-line command arrives as
  # `cmd\r\nnext` and every downstream word or line match sees `next\r` rather
  # than `next`. That is enough to defeat the heredoc-terminator match in
  # exloom_strip_heredocs, which then treats the body as unterminated and drops
  # the real write target. Git Bash is the primary environment here, so a scanner
  # that does not normalise line endings is a scanner that fails open. Normalise
  # CRLF only; a lone CR is left alone.
  out="${out//$'\r'$'\n'/$'\n'}"
  printf '%s' "$out"
}

# ---------- branch classification ----------
# A protected branch is one the gate deliberately skips (work committed straight
# to an integration branch is out of scope). Defaults: main|master|dev|develop
# plus empty/HEAD. A repo may ADD its own integration branches (e.g. pre-dev) via
# a COMMITTED .claude/exloom-protected-branches (one bash-glob per line, # comments).
# Additive, never subtractive — main/master/dev/develop stay protected.
exloom_is_protected_branch() {
  local br="$1" pat
  [[ -z "$br" || "$br" == "HEAD" ]] && return 0
  case "$br" in main|master|dev|develop) return 0 ;; esac
  local pfile=".claude/exloom-protected-branches"
  if [[ -f "$pfile" ]] && git ls-files --error-unmatch "$pfile" >/dev/null 2>&1; then
    while IFS= read -r pat || [[ -n "$pat" ]]; do
      pat="${pat%%#*}"; pat="$(printf '%s' "$pat" | tr -d '[:space:]')"
      [[ -z "$pat" ]] && continue
      # shellcheck disable=SC2254
      case "$br" in $pat) return 0 ;; esac
    done < "$pfile"
  fi
  return 1
}

# Is the review gate active on branch $1 (default: the current branch)?
#
# A committed .claude/exloom-gate.enabled is REPO-WIDE: every branch is gated and
# no branch can decline, which is what a team that adopted exloom together wants.
# It wins over everything else.
#
# Without it the gate is PER BRANCH and the user's own choice, because a mixed
# team has developers who never opted in and a committed switch gates them too.
# The yes is a checklist COMMITTED on the branch. The working tree does not
# count: a file there is one `touch` from gating someone who declined and one
# `rm` from ungating a branch that agreed.
#
# Any checklist among the branch's own first-parent commits counts, not only the
# one named for the branch, so a rename does not revoke the yes; merges from the
# base are excluded, because a checklist that arrived with someone else's merged
# work was never this branch's choice.
#
# No base found means the branch's commits cannot be told from its base's, not
# that the branch declined. The whole reachable history is read instead, merges
# included, because a gate that opens there would unreview everyone whose
# integration branch is named something exloom_fork_point does not guess.
exloom_gate_active() {   # exloom_gate_active [branch]
  local br="${1:-}" root base range fp=--first-parent
  root="$(git rev-parse --show-toplevel 2>/dev/null)" || return 1
  [[ -n "$root" ]] || return 1
  [[ -f "$root/.claude/exloom-gate.enabled" ]] && return 0
  [[ -n "$br" ]] || br="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)"
  [[ -n "$br" && "$br" != "HEAD" ]] || return 1
  git rev-parse --verify --quiet "$br" >/dev/null 2>&1 || return 1
  base="$(exloom_fork_point "$br" 2>/dev/null)"
  if [[ -n "$base" ]]; then range="${base}..${br}"; else range="$br"; fp=""; fi
  [[ -n "$(git log ${fp:+"$fp"} --format=%H "$range" \
             -- ':(top,glob).claude/reviews/*.md' ':(top,glob).claude/reviews/**/*.md' \
             2>/dev/null | head -1)" ]]
}

# Should the gate skip branch $1 entirely via .claude/exloom-skip-branches?
# This is a deliberate widening of an enforcement boundary, so it is honored ONLY
# when the file is COMMITTED (an uncommitted skip-list would be an invisible
# personal bypass), and every match is logged to stderr so a skip is never silent.
# Intended for branches that never reach a protected branch (spike/*, tmp/*,
# experiment/*) — NOT for integration/merge branches (a botched merge is new,
# unreviewed code). See the review-gate skill.
exloom_is_skip_branch() {
  local br="$1" pat sfile=".claude/exloom-skip-branches"
  [[ -f "$sfile" ]] || return 1
  git ls-files --error-unmatch "$sfile" >/dev/null 2>&1 || return 1
  while IFS= read -r pat || [[ -n "$pat" ]]; do
    pat="${pat%%#*}"; pat="$(printf '%s' "$pat" | tr -d '[:space:]')"
    [[ -z "$pat" ]] && continue
    # shellcheck disable=SC2254
    case "$br" in $pat)
      echo "exloom: branch '$br' matches skip pattern '$pat' in $sfile — gate skipped (audit)" >&2
      return 0 ;;
    esac
  done < "$sfile"
  return 1
}

# ---------- push target parsing ----------
# Given a git push command line, echo the newline-separated list of SOURCE branch
# names whose code the push ships — the branch each refspec's LEFT side names,
# because the checklist is keyed to the code being pushed and not to the remote
# destination.
#
#   git push origin foo            -> foo
#   git push origin HEAD:foo       -> HEAD   (caller maps HEAD to the current branch)
#   git push origin mybranch:foo   -> mybranch
#   git push / git push origin     -> nothing, meaning "the current branch"
#
# A `__DELETE__` line marks a refspec that ships no code (`:branch`, `--delete`,
# `tag <name>`). `--all` and `--mirror` echo nothing, because they cannot be
# scoped; the caller falls back to the current branch.
#
# Reading the left side is what stops `git push origin other-branch`, run from a
# reviewed branch, shipping an unreviewed one.
exloom_push_target_branches() {
  local cmd="$1" i t pushidx=-1 skip_next=0 deletion=0 allrefs=0 tagsonly=0
  local -a toks=() positionals=() refspecs=()
  read -r -a toks <<< "$cmd"
  for i in "${!toks[@]}"; do
    if [[ "${toks[$i]}" == "push" ]]; then pushidx=$i; break; fi
  done
  [[ $pushidx -lt 0 ]] && return 0
  for ((i=pushidx+1; i<${#toks[@]}; i++)); do
    t="${toks[$i]}"
    case "$t" in ';'|'&&'|'||'|'|'|'&') break ;; esac
    if [[ $skip_next -eq 1 ]]; then skip_next=0; continue; fi
    # A shell redirection is not a refspec. Without this, `git push origin 2>&1`
    # parses as a push of a branch named `2>&1`, and the block message tells the
    # author to start a checklist for a branch that does not exist — an
    # argument-parsing slip that reads to them as a review failure.
    case "$t" in
      [0-9]*'>&'[0-9]*|'&>'*|'>'*|'>>'*|[0-9]*'>'*|'<'*) continue ;;
    esac
    case "$t" in
      --all|--mirror) allrefs=1; continue ;;
      --tags) tagsonly=1; continue ;;
      --delete|-d) deletion=1; continue ;;
      --repo|-o|--push-option|--exec|--receive-pack) skip_next=1; continue ;;
      --repo=*|--push-option=*|--exec=*|--receive-pack=*) continue ;;
      -*) continue ;;
    esac
    positionals+=( "$t" )
  done
  [[ $allrefs -eq 1 ]] && return 0
  # positionals[0] is the remote; the rest are refspecs.
  if [[ ${#positionals[@]} -ge 2 ]]; then refspecs=( "${positionals[@]:1}" ); fi
  if [[ $deletion -eq 1 ]]; then echo "__DELETE__"; return 0; fi
  if [[ ${#refspecs[@]} -eq 0 ]]; then
    [[ $tagsonly -eq 1 ]] && echo "__DELETE__"
    return 0
  fi
  local r src skipnext=0
  for r in "${refspecs[@]}"; do
    if [[ $skipnext -eq 1 ]]; then skipnext=0; continue; fi
    r="${r#\"}"; r="${r%\"}"; r="${r#\'}"; r="${r%\'}"   # strip surrounding quotes
    # `git push origin tag <name>` ships a tag, not branch code — no review needed.
    if [[ "$r" == "tag" ]]; then echo "__DELETE__"; skipnext=1; continue; fi
    if [[ "$r" == :* ]]; then echo "__DELETE__"; continue; fi   # :dst = delete
    src="${r%%:*}"                # LEFT of the colon (source), or the whole token
    src="${src#+}"               # strip force '+'
    # A tag refspec ships a tag, not branch code.
    if [[ "$src" == refs/tags/* ]]; then echo "__DELETE__"; continue; fi
    if [[ "$src" != refs/heads/* ]] && git show-ref --verify -q "refs/tags/${src}" 2>/dev/null        && ! git show-ref --verify -q "refs/heads/${src}" 2>/dev/null; then
      echo "__DELETE__"; continue
    fi
    src="${src#refs/heads/}"
    [[ -n "$src" ]] && echo "$src"
  done
}

# ---------- tier derivation ----------
# The tier decides which gates apply, so letting the author declare it after
# the fact reopens every loop the gate is meant to close. This derives a
# MINIMUM tier from the diff itself, using the same rules /review-init shows,
# and exloom_validate_checklist blocks when a recorded tier is below it.
# Over-declaration is always allowed — going one tier higher is the documented
# response to uncertainty.
#
# Echoes 0-3 and returns 0; returns 1 when there is no fork point (the gate
# blocks and asks for a base) and 2 when the diff is empty (nothing to check). Deliberately encodes only rules
# that are unambiguous from a file list — "frontend AND backend changed" and
# "more than one module" need stack knowledge the hook does not have, and stay
# with the skill as judgment.

# exloom_recorded_base <tip>
#   Prints the branch this branch's checklist says it forked from, or nothing.
#
# Read from the checklist at <tip>, so it must be committed to count - the same
# rule the tier, the lane and every receipt live under. A value that names no ref
# here is ignored by the caller, which falls back to the built-in candidates and
# so to a FURTHER base and a HIGHER tier. That is the safe direction for a typo.
exloom_recorded_base() {   # exloom_recorded_base <tip>
  local tip="$1" branch file val
  branch="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)" || return 0
  [[ -n "$branch" && "$branch" != "HEAD" ]] || return 0
  file=".claude/reviews/${branch}.md"
  val="$(MSYS_NO_PATHCONV=1 git show "${tip}:${file}" 2>/dev/null \
         | sed -n 's/^\*\*Base branch:\*\*[[:space:]]*//p' | head -1 \
         | tr -d '\r' | tr -d '[:space:]')"
  # `auto` is the template's shipped value and means "derive it": not an answer,
  # and deliberately not a `<placeholder>`, because an unstated base is a valid
  # end state rather than a gap somebody must fill.
  case "${val:-}" in ''|'<'*|auto|AUTO|Auto) return 0 ;; esac
  printf '%s' "$val"
}

# The fork point: the NEAREST candidate base wins, not the first that resolves.
# Where `main` is a release branch and `dev` the integration branch, taking main
# puts the whole release gap into the diff and every branch derives Tier 3.
# `origin/HEAD` is not consulted — it names the branch a clone checks out, which
# is a different question from where this work forked.
# <from> with what <to> has since merged in from its base, as a tree: a diff from
# it to <to> is the branch's own work. Falls back to <from> on a conflicted merge.
exloom_own_base() {   # exloom_own_base <from> <to>
  local fork t
  fork="$(exloom_fork_point "$2" 2>/dev/null)"
  if [[ -n "$fork" ]] && ! git merge-base --is-ancestor "$fork" "$1" 2>/dev/null      && t="$(git merge-tree --write-tree "$1" "$fork" 2>/dev/null)" && [[ -n "$t" ]]; then
    printf '%s' "${t%%$'
'*}"; return 0
  fi
  printf '%s' "$1"
}

exloom_fork_point() {   # exloom_fork_point <tip>
  local tip="$1"

  # Memoised, and the refs listed in ONE call. Probing ten candidate names with
  # three git subprocesses each would cost seconds per gate evaluation on
  # Windows, where a process spawn is expensive — and both exloom_derive_tier and
  # exloom_check_verdicts call this.
  local key; key="$(git rev-parse -q --verify "$tip^{commit}" 2>/dev/null)|$(tr -d '\r' < ".claude/reviews/$(git rev-parse --abbrev-ref HEAD 2>/dev/null).md" 2>/dev/null | grep -m1 '^\*\*Base branch:\*\*')"
  if [[ "${_EXLOOM_FP_TIP:-}" == "$key" && -n "${_EXLOOM_FP:-}" ]]; then
    printf '%s' "$_EXLOOM_FP"; return 0
  fi

  local cand mb dist best="" best_dist="" existing recorded=""

  # A branch may record the base it actually forked from, in its own checklist.
  # Without it the derivation guesses from a fixed list of integration-branch
  # names, and a repo that calls its integration branch anything else forks from
  # `main` instead - inheriting every file changed in the gap as though this
  # branch had touched it, and citing a path the diff does not contain.
  #
  # Recorded per branch and never repo-wide: a hotfix off a release branch and a
  # feature off the integration branch have different answers.
  #
  # It is read from the COMMITTED checklist, so it travels in the diff a reviewer
  # reads. That visibility is the whole safety argument: a stated base can lower
  # the derived tier, so it has to be as legible as a bypass receipt rather than
  # silently changing what the gate asks for.
  recorded="$(exloom_recorded_base "$tip")"
  existing="$(git for-each-ref --format='%(refname:short)'                 refs/remotes/origin refs/heads 2>/dev/null)"

  if [[ -n "$recorded" ]]; then
    case "
${existing}
" in
      *"
${recorded}
"*) ;;
      *) echo "exloom: the checklist records base branch '${recorded}', which is not a ref here - deriving from the built-in candidates instead" >&2
         recorded="" ;;
    esac
  fi
  # origin first: a local branch can sit near HEAD and shrink the diff.
  local pass cands
  for pass in origin local; do
    if [[ "$pass" == "origin" ]]; then
      cands="$recorded origin/main origin/master origin/dev origin/develop origin/development origin/trunk"
    else
      cands="main master dev develop development trunk"
    fi
    for cand in $cands; do
      case "
${existing}
" in *"
${cand}
"*) ;; *) continue ;; esac
      mb="$(git merge-base "$tip" "$cand" 2>/dev/null)" || continue
      [[ -n "$mb" ]] || continue
      dist="$(git rev-list --count "${mb}..${tip}" 2>/dev/null)" || continue
      [[ "$dist" =~ ^[0-9]+$ ]] || continue
      if [[ -z "$best_dist" || "$dist" -lt "$best_dist" ]]; then
        best="$mb"; best_dist="$dist"
        [[ "$dist" -eq 0 ]] && break
      fi
    done
    [[ -n "$best" ]] && break
  done
  [[ -n "$best" ]] || return 1
  [[ "$pass" == "local" ]] && echo "exloom: no origin/ base branch here; deriving from a local branch, which may be nearer HEAD than the real base" >&2
  _EXLOOM_FP_TIP="$key"; _EXLOOM_FP="$best"
  printf '%s' "$best"
}

# Records why a tier was chosen: one line per matched rule,
#     <path>\t<rule>\t<source>
#
# A tier with no stated cause is a number people argue with. With one, the
# checklist, the PR reader and anything re-deriving the tier in CI all see the
# same reasoning, and a rule that matched the wrong file is visible rather than
# mysterious.
_exloom_tier_reason() {   # _exloom_tier_reason <files> <ere> <rule-label>
  local hit
  hit="$(printf '%s\n' "$1" | grep -Em1 "$2" 2>/dev/null || true)"
  [[ -n "$hit" ]] || hit='(no file)'
  _EXLOOM_TIER_REASONS="${_EXLOOM_TIER_REASONS}${hit}	${3}	built-in"$'\n'
}

exloom_tier_reasons() { printf '%s' "${_EXLOOM_TIER_REASONS:-}"; }

# A test command first pinned on this branch counts only once a person confirmed that exact file.
exloom_test_command_unconfirmed() {   # <checklist> <tip> <worktree 0|1> [disk]: disk reads the working file
  local base want
  base="$(exloom_fork_point "$2" 2>/dev/null)"; [[ -n "$base" ]] || return 1
  git cat-file -e "${base}:.claude/exloom-test-command" 2>/dev/null && return 1
  if [[ "${4:-}" == disk ]]; then
    [[ -f .claude/exloom-test-command ]] || return 1
    want="$(exloom_spec_fingerprint .claude/exloom-test-command)"
  else
    MSYS_NO_PATHCONV=1 git cat-file -e "$2:.claude/exloom-test-command" 2>/dev/null || return 1
    want="$(MSYS_NO_PATHCONV=1 git show "$2:.claude/exloom-test-command" | exloom_spec_fingerprint)"
  fi
  ! _exloom_person_log "$1" "$2" "$3" | grep -qF "\"key\":\"test-command\",\"answer\":\"$want\""
}

exloom_derive_tier() {
  local tip="$1" base files f n docs_only=1 pol_tier=""
  _EXLOOM_TIER_REASONS=""
  base="$(exloom_fork_point "$tip")"
  [[ -n "$base" ]] || return 1
  # Review artifacts are not the change under review.
  files="$(git diff --name-only "$base" "$tip" -- . ':(exclude).claude/reviews' 2>/dev/null)"
  # A first test command is set-up; the gate holds the push until a person confirms it.
  if ! git cat-file -e "${base}:.claude/exloom-test-command" 2>/dev/null; then
    files="$(printf '%s\n' "$files" | grep -vxF '.claude/exloom-test-command')"
  fi
  [[ -n "$files" ]] || return 2

  # Repository policy runs alongside the built-in rules, never instead of them.
  # The effective tier is the highest anything matched, so a repo can teach the
  # gate its own vocabulary — `identity`, `iam`, `rbac` — and cannot use the same
  # file to lower a protection the built-ins already applied.
  #
  # Called plainly, NOT inside a command substitution: the reasons are published
  # through a global, and a subshell would discard them, leaving a tier with no
  # explanation attached.
  exloom_policy_tier "$files" >/dev/null 2>&1 || true
  pol_tier="${_EXLOOM_POL_TIER:-}"
  _EXLOOM_TIER_REASONS="${_EXLOOM_POL_REASONS:-}"

  # Docs-only is checked FIRST, before any path rule, so a markdown file that
  # happens to live under `auth/` or `identity/` does not score Tier 3 on a path
  # match. Matching a glob does not make a document into code, and this ordering
  # is what makes that true for repository rules as well as built-in ones.
  while IFS= read -r f; do
    [[ -z "$f" ]] && continue
    case "$f" in
      *.md|docs/*|README*|*/README*) ;;
      *) docs_only=0; break ;;
    esac
  done <<< "$files"
  if [[ $docs_only -eq 1 ]]; then _EXLOOM_TIER_REASONS=""; printf '0'; return 0; fi

  _exloom_max_tier() {   # _exloom_max_tier <built-in>
    if [[ -n "$pol_tier" && "$pol_tier" -gt "$1" ]]; then printf '%s' "$pol_tier"
    else printf '%s' "$1"; fi
  }

  # Tier 3 — data migration, or the security surface /review-init enumerates.
  #
  # `auth` matches as a WORD, not a substring, because the tier has no escape
  # hatch: a bare substring match would put every path containing "authoring" or
  # "author" at Tier 3 with no way to argue.
  #   Matches:         auth/ auth- authentication authorization authz authn oauth
  #   Does not match:  authoring author authors
  if printf '%s\n' "$files" | grep -Eqi '(^|/)(migrations?|liquibase|flyway|changesets?)(/|$)|db/changelog'; then
    _exloom_tier_reason "$files" '(^|/)(migrations?|liquibase|flyway|changesets?)(/|$)|db/changelog' 'data migration'
    printf '3'; return 0
  fi
  # A setting decides what the gate asks for, so changing one changes the
  # protection itself. That earns the tier with no escape hatch.
  if printf '%s\n' "$files" | grep -Eq '(^|/)\.claude/exloom-'; then
    _exloom_tier_reason "$files" '(^|/)\.claude/exloom-' 'changes the gate'"'"'s own settings'
    printf '3'; return 0
  fi
  # Matched on the path split at camelCase and lowercased, so OAuth2Config,
  # PasswordEncoder and SECRETS.py count. token, session and login are left out:
  # too common in code that is not a security surface.
  local sec_re='(^|[^a-z])auth([^a-z]|$|entic|oriz|z|n)|oauth|tenant|secret|crypto|jwt|api[-_]?key|(^|[^a-z])(security|password|credential|encrypt|cipher)|(^|[^a-z])(rbac|acl|sso|saml|oidc|iam)([^a-z]|$)'
  local sec_line sec_hit=""
  sec_line="$(printf '%s\n' "$files" | sed -e 's/\([a-z0-9]\)\([A-Z]\)/\1_\2/g' -e 's/\([A-Z]\)\([A-Z][a-z]\)/\1_\2/g' \
    | tr '[:upper:]' '[:lower:]' | grep -Enm1 "$sec_re" | cut -d: -f1)"
  [[ -n "$sec_line" ]] && sec_hit="$(printf '%s\n' "$files" | sed -n "${sec_line}p")"
  if [[ -n "$sec_hit" ]]; then
    _EXLOOM_TIER_REASONS="${_EXLOOM_TIER_REASONS}${sec_hit}	auth / tenancy / secrets / crypto	built-in"$'\n'
    printf '3'; return 0
  fi
  # Tier 3 is already the ceiling, so those two exits answer directly. Below it a
  # repository rule can still be the higher of the two, so every remaining exit
  # takes the maximum rather than returning its own answer.

  # Tier 2 — deployment surface, an API or route surface, or a five-file blast
  # radius. Deployment paths floor at 2 rather than 3 because /review-init's rule
  # is conditional on the change being flag- or prod-related, which a file list
  # cannot decide; the skill still says go to 3 when it is.
  if printf '%s\n' "$files" | grep -Eqi '(^|/)(deployment|deploy|k8s|kubernetes|helm|docker)(/|$)|docker-compose|Dockerfile'; then
    _exloom_tier_reason "$files" '(^|/)(deployment|deploy|k8s|kubernetes|helm|docker)(/|$)|docker-compose|Dockerfile' 'deployment surface'
    _exloom_max_tier 2; return 0
  fi
  if printf '%s\n' "$files" | grep -Eqi 'controller|(^|/)routes?[/.]|(^|/)api[/.]|endpoint|resolver'; then
    _exloom_tier_reason "$files" 'controller|(^|/)routes?[/.]|(^|/)api[/.]|endpoint|resolver' 'API or route surface'
    _exloom_max_tier 2; return 0
  fi
  # Documents and .gitignore widen no blast radius; agent files under .claude/ still do.
  n="$(printf '%s\n' "$files" | awk '$0 != ".gitignore" && !($0 ~ /\.md$/ && $0 !~ /^\.claude\//)' | grep -c . || true)"
  if [[ "${n:-0}" -ge 5 ]]; then
    _exloom_tier_reason "$files" '.' "${n} files changed"
    _exloom_max_tier 2; return 0
  fi

  _exloom_max_tier 1
}

# ---------- reviewer verdict receipts ----------
# A receipt is the one piece of review evidence the authoring session does not
# author: hooks/record-reviewer-verdict.sh writes it when a reviewer subagent
# actually completes, and hooks/protect-verdicts.sh denies writing one by hand.
# So requiring a receipt tests an EVENT, where every checkbox in the checklist
# only tests an assertion.
#
# Receipts are read from the ref being validated, which means they must be
# committed with the checklist — the same rule the checklist itself lives under.
exloom_verdict_dir() { printf '%s' "${1%.md}.verdicts"; }

exloom_receipt_mirror() { local g; g="$(git rev-parse --git-dir 2>/dev/null)" || return 1; printf '%s/exloom/.claude/reviews/%s.verdicts' "$g" "$1"; }
# Output files a new run overwrites; every other receipt only grows.
_exloom_rewritable_receipt() { case "$1" in smoke.out|full-suite.out|*/smoke.out|*/full-suite.out) return 0 ;; esac; return 1; }
_exloom_is_prefix() {   # <a> <b>: a is a prefix of b, line-end CRs ignored
  local x y n r; x="$(mktemp)" && y="$(mktemp)" || return 1
  awk '{sub(/\r$/,"")}1' < "$1" > "$x" 2>/dev/null; awk '{sub(/\r$/,"")}1' < "$2" > "$y" 2>/dev/null
  n="$(wc -c < "$x")"; [[ $n -le $(wc -c < "$y") ]] && cmp -s -n "$n" "$x" "$y"; r=$?
  rm -f "$x" "$y"; return $r
}
# Receipts stay uncommitted until the push step, so each is mirrored under .git/exloom, which no
# checkout, reset, stash or clean touches. A file cut back or deleted is restored; a newer one is copied.
exloom_sync_receipts() {   # exloom_sync_receipts <branch>, run from the repository's top
  local v s f w o
  v=".claude/reviews/$1.verdicts"
  s="$(exloom_receipt_mirror "$1")" || return 0
  [[ -d "$v" || -d "$s" ]] || return 0
  [[ -L .claude || -L .claude/reviews || -L "$v" || -L "$s" ]] && return 0
  mkdir -p "$v" "$s" 2>/dev/null || return 0
  case "$(cd "$v" && pwd -P)/" in "$(pwd -P)/.claude/reviews/"*) ;; *) return 0 ;; esac
  for f in $( { ls -A "$v"; ls -A "$s"; } 2>/dev/null | sort -u); do
    [[ "$f" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ && "$f" != *.pending ]] || continue
    w="$v/$f"; o="$s/$f"
    [[ -L "$w" || -L "$o" || ( -e "$w" && ! -f "$w" ) || ( -e "$o" && ! -f "$o" ) ]] && continue
    if [[ -f "$o" ]] && { [[ ! -f "$w" ]] || { _exloom_is_prefix "$w" "$o" && ! _exloom_is_prefix "$o" "$w"; }; }; then cp "$o" "$w"
    elif [[ -f "$w" ]] && { [[ ! -f "$o" ]] || _exloom_rewritable_receipt "$f" || _exloom_is_prefix "$o" "$w"; }; then awk '{sub(/\r$/,"")}1' < "$w" > "$o"; fi
  done
  return 0
}

# Echoes each exloom path that .gitignore would keep out of git. Every one of
# them is honoured only when committed, so an ignored one is silently dropped.
exloom_ignored_settings() {   # exloom_ignored_settings <branch>
  printf '%s\n' ".claude/reviews/${1}.md" ".claude/reviews/${1}.verdicts/l1-reviewer.json" \
    .claude/exloom-test-command .claude/exloom-max-rounds .claude/exloom-proof.disabled \
    .claude/exloom-lane .claude/exloom-mutation-command .claude/exloom-protected-branches \
    .claude/exloom-skip-branches .claude/exloom-test-patterns .claude/exloom-not-testable-patterns .claude/exloom-docs .claude/exloom-doc-patterns .claude/exloom-strict .claude/exloom-reviewer-model \
    .claude/exloom-ci .claude/exloom-fast-command .claude/exloom-test-select \
    | git check-ignore --no-index --stdin 2>/dev/null
}

# Reference docs: "<doc-dir>: <glob>..." per line. A committed .claude/exloom-docs
# replaces the defaults, which follow the Expeed docs template.
exloom_docs_map() {   # exloom_docs_map [commit] — the map as committed at <commit>, else as committed now
  local m=""
  if [[ -n "${1:-}" ]]; then
    m="$(MSYS_NO_PATHCONV=1 git show "${1}:.claude/exloom-docs" 2>/dev/null)"
  elif [[ -f .claude/exloom-docs ]] && git ls-files --error-unmatch .claude/exloom-docs >/dev/null 2>&1; then
    m="$(cat .claude/exloom-docs)"
  fi
  if [[ -n "$m" ]]; then
    printf '%s\n' "$m" | tr -d '\r' | sed -e 's/#.*//' | grep -E '^[^[:space:]]+:[[:space:]]*[^[:space:]]'
    return 0
  fi
  cat <<'MAP'
docs/db: *migrations/* *migration/* *Migrations/* *alembic/versions/* *changelog*.xml *changelog*.yaml *changelog*.yml *.sql
docs/api: *openapi*.yaml *openapi*.yml *openapi*.json *swagger*.yaml *swagger*.yml *swagger*.json *controllers/* *Controllers/* *controller/* *routes/* *Controller.java *Controller.kt *Controller.cs *Resource.java *.controller.ts
docs/data-model: *models/* *Models/* *model/* *entities/* *Entities/* *entity/* *Entity.java *Entity.kt *Entity.cs *.entity.ts *schema.prisma
MAP
}

# The reference-doc directories: a change under them alone does not need a re-review.
exloom_reference_doc_dirs() {   # exloom_reference_doc_dirs [commit]
  { exloom_docs_map "${1:-}" | sed 's/:.*//'; echo docs/architecture; } | sed 's:/*$::' \
    | grep -vE '^(\.?|/.*|.*\.\..*)$' | sort -u
}

# Is every path on stdin under a reference-doc dir as mapped at <commit>?
_exloom_only_reference_docs() {   # _exloom_only_reference_docs <commit>
  local f d dirs ok pats p isdoc
  dirs="$(exloom_reference_doc_dirs "$1")"
  pats="$(MSYS_NO_PATHCONV=1 git show "${1}:.claude/exloom-doc-patterns" 2>/dev/null | tr -d '\r' \
    | sed -e 's/#.*//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' | grep -v '^$')"
  while IFS= read -r f; do
    [[ -n "$f" ]] || continue
    isdoc=0
    case "${f,,}" in
      *.md|*.mmd|*.txt|*.adoc|*.rst|*.doc|*.docx|*.xls|*.xlsx|*.ppt|*.pptx|*.pdf|*.drawio|*.png|*.jpg|*.jpeg|*.svg) isdoc=1 ;;
    esac
    if [[ $isdoc -eq 0 && -n "$pats" ]]; then
      while IFS= read -r p; do
        # shellcheck disable=SC2254
        case "$f" in $p) isdoc=1; break ;; esac
      done <<< "$pats"
    fi
    [[ $isdoc -eq 1 ]] || return 1
    ok=0
    while IFS= read -r d; do [[ -n "$d" && "$f" == "$d/"* ]] && { ok=1; break; }; done <<< "$dirs"
    [[ $ok -eq 1 ]] || return 1
  done
  return 0
}

# Warns, one line per existing doc whose code changed on the branch without it.
# Never blocks: always returns 0.
exloom_doc_warnings() {   # exloom_doc_warnings <checklist> <tip>
  local cl="$1" tip="$2" fork changed line dir globs g f hit
  MSYS_NO_PATHCONV=1 git show "${tip}:${cl}" 2>/dev/null | tr -d '\r' \
    | grep -qE '^-?[[:space:]]*Doc impact:[[:space:]]*none[[:space:]]*(—|–|-)[[:space:]]*[^[:space:]]' && return 0
  fork="$(exloom_fork_point "$tip" 2>/dev/null)"; [[ -n "$fork" ]] || return 0
  changed="$(git diff --name-only "$fork" "$tip" -- . ':(exclude).claude' 2>/dev/null)"
  [[ -n "$changed" ]] || return 0
  while IFS= read -r line; do
    dir="${line%%:*}"; dir="${dir%/}"; globs="${line#*:}"
    [[ -n "$(git ls-tree -r --name-only "$tip" -- "$dir/" 2>/dev/null | head -1)" ]] || continue
    printf '%s\n' "$changed" | grep -qF -- "$dir/" && continue
    hit=""
    while IFS= read -r f; do
      [[ -n "$f" && "$f" != docs/* && "$f" != "$dir/"* ]] || continue
      set -f
      for g in $globs; do
        # shellcheck disable=SC2254
        case "$f" in $g) hit="$f"; break ;; esac
      done
      set +f
      [[ -n "$hit" ]] && break
    done <<< "$changed"
    [[ -n "$hit" ]] && echo "exloom: ${hit} changed but ${dir}/ did not. Update it (exloom:maintaining-reference-docs), or record '- Doc impact: none — <reason>' in ${cl}. A warning; it does not block."
  done < <(exloom_docs_map)
  return 0
}

# ---------- is the evidence pipeline alive? ----------
# exloom_evidence_blind <checklist> <tip>
#   prints the number of dispatches when receipts exist but NONE of them, for any
#   reviewer, carries a verdict. Prints nothing, and returns 1, otherwise.
#
# The model here is that receipts are evidence, and the failure that model does
# not survive is receipt CAPTURE degrading. When a reviewer's report never
# reaches the hook, every line records a launch and no conclusion — and every
# mechanism downstream then reads blank and renders blank as fine. The severity
# trend prints "(no findings recorded)", indistinguishable from a clean branch,
# and the reviewer status prints "satisfied".
#
# Hence a liveness check, stated wherever the evidence surfaces. A tool whose
# claim is evidence has to be able to say when it has none; the one thing it may
# never do is present an absence of evidence as evidence of absence.
exloom_evidence_blind() {   # exloom_evidence_blind <checklist> <tip>
  local checklist="$1" tip="$2" vdir agent content lines=0 verdicts=0
  vdir="$(exloom_verdict_dir "$checklist")"
  for agent in l1-reviewer adversarial-reviewer security-auditor; do
    content="$(MSYS_NO_PATHCONV=1 git show "${tip}:${vdir}/${agent}.json" 2>/dev/null || true)"
    [[ -n "$content" ]] || continue
    lines=$(( lines + $(printf '%s\n' "$content" | grep -c '"head"' || true) ))
    verdicts=$(( verdicts + $(printf '%s\n' "$content" | grep -c '"verdict"' || true) ))
  done
  [[ "$lines" -gt 0 && "$verdicts" -eq 0 ]] || return 1
  printf '%s' "$lines"
}

# The same fact as a printable block, for the places that show it to a person.
exloom_evidence_blind_note() {   # exloom_evidence_blind_note <checklist> <tip>
  local n
  n="$(exloom_evidence_blind "$1" "$2")" || return 1
  printf '%s' "EVIDENCE PIPELINE IS NOT RECORDING. ${n} reviewer dispatch(es) are on
file for this branch and NOT ONE carries a verdict, so exloom has never observed
what any reviewer concluded here. Everything below that looks clean — no
findings, reviewers satisfied — is an absence of data, not a result.

The usual cause is a reviewer dispatched with a NAME, which routes its report to
the mailbox instead of the tool result the hook reads. Re-dispatch one reviewer
without a name and check that a line carrying \"verdict\" appears in
$(exloom_verdict_dir "$1")/ before treating any of this as review evidence."
}

# ---------- the bypass leaves a trace ----------
# exloom_bypass_receipt <action>
#
# EXLOOM_REVIEW_SKIP=1 turns the gate off unconditionally, and that is the right
# behaviour: a gate with no exit gets removed rather than bypassed, and the one
# thing worse than a skipped review is a team that uninstalled the plugin.
#
# An announcement on stderr is not enough, though — it scrolls past, and
# afterwards nothing can answer which changes shipped around the gate, neither a
# person reading the repo nor anything running in CI. So the bypass writes a
# file, committed alongside the change like every other piece of evidence.
#
# It records what the hook can observe: the branch, the commit, the action let
# through, the git identity, the time. It does NOT record a reason, because
# nothing here can verify one, and a field that invites a sentence nobody checks
# is worse than an absent field. The reason belongs in the checklist's
# escape-hatch section, in the diff, where a reviewer reads it.
#
# NEVER blocks and never changes the exit code. A bypass that failed because its
# receipt could not be written would be a gate turning back on at the worst
# possible moment.
exloom_bypass_receipt() {
  local action="${1:-unknown}" root branch sha who when file
  root="$(git rev-parse --show-toplevel 2>/dev/null)" || return 0
  [[ -n "$root" ]] || return 0
  branch="$(git rev-parse --abbrev-ref HEAD 2>/dev/null || true)"
  [[ -n "$branch" && "$branch" != "HEAD" ]] || return 0
  exloom_gate_active "$branch" || return 0
  sha="$(git rev-parse HEAD 2>/dev/null || true)"
  who="$(git config user.name 2>/dev/null || true)"
  when="$(date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || true)"

  # Same sanitising rule as the verdict receipts: strip anything that could
  # close a JSON field, rather than escaping it. A value that cannot change the
  # line's shape cannot forge a neighbouring key however it is later parsed.
  action="$(printf '%s' "$action" | tr -cd 'A-Za-z0-9:._ -' | cut -c1-120)"
  who="$(printf '%s' "$who" | tr -cd 'A-Za-z0-9@:._ -' | cut -c1-200)"

  file="${root}/.claude/reviews/${branch}.bypass.json"
  mkdir -p "$(dirname "$file")" 2>/dev/null || return 0
  printf '{"bypass":"EXLOOM_REVIEW_SKIP","action":"%s","branch":"%s","head":"%s","by":"%s","at":"%s"}\n' \
    "$action" "$branch" "$sha" "$who" "$when" >> "$file" 2>/dev/null || return 0

  echo "exloom: bypass recorded in .claude/reviews/${branch}.bypass.json — commit it with the change, and write the reason in the checklist's 'Escape hatches used' section. Nothing verifies either; both exist so the next reader can see this happened." >&2
  return 0
}

# Does this diff touch a security surface that does NOT derive to Tier 3?
# Dependency and deserialization changes derive to Tier 1 or 2, so without this
# they would never require the security auditor the skill promises for them.
#
# Deliberately narrow: manifests and lockfiles by filename, deserialization entry
# points by diff content. Outbound-request and SSRF shapes are NOT matched,
# because any pattern broad enough to catch them also forces a security review on
# ordinary HTTP client code, and a check that fires on everything is one people
# route around.
exloom_security_surface() {   # exloom_security_surface <base> <tip>
  local base="$1" tip="$2" files
  files="$(git diff --name-only "$base" "$tip" -- . ':(exclude).claude/reviews' 2>/dev/null)"
  [[ -n "$files" ]] || return 1

  # Dependency manifests and lockfiles: a bumped or added dependency is the
  # single most common way an unreviewed vulnerability enters a codebase, and a
  # one-line manifest change otherwise derives to Tier 1.
  if printf '%s\n' "$files" | grep -Eq '(^|/)(package\.json|package-lock\.json|yarn\.lock|pnpm-lock\.yaml|pom\.xml|build\.gradle(\.kts)?|gradle/libs\.versions\.toml|requirements[^/]*\.txt|Pipfile(\.lock)?|poetry\.lock|pyproject\.toml|go\.mod|go\.sum|Cargo\.(toml|lock)|Gemfile(\.lock)?|composer\.(json|lock)|.*\.csproj|packages\.lock\.json|pubspec\.(yaml|lock)|Directory\.Packages\.props)$'; then
    return 0
  fi

  # Deserialization of untrusted input, by the API actually called.
  if git diff -U0 "$base" "$tip" -- . ':(exclude).claude/reviews' 2>/dev/null \
     | grep -Eq '^\+.*(ObjectInputStream|readObject\(|XMLDecoder|yaml\.load\(|pickle\.loads?\(|cPickle\.loads?\(|Marshal\.load|unserialize\(|JsonConvert\.DeserializeObject|BinaryFormatter|TypeNameHandling|SnakeYAML|readValue\(.*Object\.class)'; then
    return 0
  fi
  return 1
}

# Lanes scale CEREMONY; tiers scale review depth. sprint = no spec/plan, L1 only.
# standard = the full flow. certified = no escape hatches, signed commit.
# No lane weakens a safety check: proof, smoke, tier derivation and the security
# surface are identical in all three.
# The model to dispatch a reviewer on: `<agent>: <model>` lines in a COMMITTED
# .claude/exloom-reviewer-model, else opus.
exloom_reviewer_model() {   # exloom_reviewer_model <agent>
  local f=".claude/exloom-reviewer-model" m=""
  if [[ -f "$f" ]] && git ls-files --error-unmatch "$f" >/dev/null 2>&1; then
    m="$(tr -d '\r' < "$f" | sed -n "s/^[[:space:]]*${1}[[:space:]]*:[[:space:]]*\([A-Za-z0-9._-]*\).*/\1/p" | head -1)"
  fi
  printf '%s' "${m:-opus}"
}

# Strict mode: a committed .claude/exloom-strict puts every branch on the Certified lane.
exloom_is_strict() {
  [[ -f .claude/exloom-strict ]] && git ls-files --error-unmatch .claude/exloom-strict >/dev/null 2>&1
}

# Who owns the full suite. With CI it is branch protection, which exloom cannot
# see and does not claim to; with `none` there is nowhere else, so the gate asks
# for a recorded run before the push.
exloom_repo_ci() {
  local f=".claude/exloom-ci" v=""
  if [[ -f "$f" ]] && git ls-files --error-unmatch "$f" >/dev/null 2>&1; then
    v="$(head -1 "$f" 2>/dev/null | tr -cd 'a-z')"
  fi
  case "$v" in github|azure|none) printf '%s' "$v" ;; *) printf '' ;; esac
}

exloom_full_suite_required() {   # exloom_full_suite_required <ci-value>
  [[ "${1:-}" == none ]]
}

# A passing full-suite receipt, written by record-full-suite.sh and committed.
# A run at an earlier commit still covers the tip when nothing behavioural has
# changed since, so a docs or comment commit does not force the suite again.
# Documentation cannot change what the suite does. Dropped HERE ONLY: the same
# file edited under a review is still a reason to look again, so
# exloom_diff_is_behavioural and review staleness are left alone.
_exloom_drop_docs() {   # paths on stdin, non-document paths out
  local f p isdoc pats
  pats="$(MSYS_NO_PATHCONV=1 git show "HEAD:.claude/exloom-doc-patterns" 2>/dev/null | tr -d '\r' \
    | sed -e 's/#.*//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' | grep -v '^$')"
  while IFS= read -r f; do
    [[ -n "$f" ]] || continue
    isdoc=0
    case "${f,,}" in *.md|*.mmd) isdoc=1 ;; esac
    if [[ $isdoc -eq 0 && -n "$pats" ]]; then
      while IFS= read -r p; do
        # shellcheck disable=SC2254
        case "$f" in $p) isdoc=1; break ;; esac
      done <<< "$pats"
    fi
    [[ $isdoc -eq 1 ]] || printf '%s\n' "$f"
  done
}

exloom_full_suite_ok() {   # exloom_full_suite_ok <checklist> <tip> <reviewed-sha>
  local cl="$1" tip="$2" reviewed="$3" line sha own changed
  line="$(MSYS_NO_PATHCONV=1 git show "${tip}:$(exloom_verdict_dir "$cl")/full-suite.json" 2>/dev/null | tail -1)"
  sha="$(printf '%s' "$line" | sed -n 's/.*"head":"\([0-9a-f]\{40\}\)".*/\1/p')"
  [[ "$line" == *'"exit":0,'* && -n "$sha" ]] || return 1
  git cat-file -e "${sha}^{commit}" 2>/dev/null || return 1
  own="$(exloom_own_base "$sha" "$reviewed")" || return 1
  changed="$(git diff --name-only "$own" "$reviewed" -- . ':(exclude).claude' 2>/dev/null | _exloom_drop_docs)"
  [[ -z "$changed" ]] || ! exloom_diff_is_behavioural "$own" "$reviewed"
}

# The tier below which the gate does not apply. Capped at 2: Tier 3 is a
# migration or a security surface, and neither is ever skippable. Certified and
# strict ignore it outright — they are bought rigour, and a floor would sell it
# back.
exloom_min_tier() {
  local f=".claude/exloom-min-tier" v=""
  exloom_is_strict && { printf '0'; return 0; }
  [[ "$(exloom_repo_lane)" == certified ]] && { printf '0'; return 0; }
  if [[ -f "$f" ]] && git ls-files --error-unmatch "$f" >/dev/null 2>&1; then
    v="$(head -1 "$f" 2>/dev/null | tr -cd '0-9')"
  fi
  case "$v" in
    ''|*[!0-9]*) printf '0' ;;
    *) [[ "$v" -gt 2 ]] && printf '2' || printf '%s' "$v" ;;
  esac
}

# A committed waiver for the smoke test. The gate cannot prompt, so /exloom asks
# and writes the line; what reaches here must still name a person and a commit,
# because an anonymous waiver reads exactly like a forgotten step.
exloom_smoke_waived() {   # reads the checklist on stdin
  exloom_is_strict && return 1
  [[ "$(exloom_repo_lane)" == certified ]] && return 1
  grep -qE '^[[:space:]]*-[[:space:]]*Smoke test waived:[[:space:]]*[^—-]+—[[:space:]]*.+[[:space:]]+at[[:space:]]+[0-9a-f]{7,40}[[:space:]]*$'
}

# Who set the floor, and in which commit. A skip is only auditable if the branch
# carries the answer; the setting file alone says what, never who.
exloom_min_tier_provenance() {   # prints "<sha>\t<author>"
  local f=".claude/exloom-min-tier"
  git log -1 --format='%H	%an' -- "$f" 2>/dev/null
}

# A Windows checkout with core.autocrlf=true hands bash CRLF scripts, and bash
# on WSL or in a container stops at the `\r`. exloom cannot fix a checkout it
# does not own, so setup reports it and names the remedy.
# Counted in bytes rather than matched as a pattern: Git Bash's grep and awk
# both read in text mode, so a CR pattern finds nothing there even when the file
# plainly has CRs, and the check would pass on the one platform it is for.
exloom_hooks_are_crlf() {   # exloom_hooks_are_crlf [plugin-root]
  local root="${1:-}" f a b
  # With no argument, the installed copy is the one this library was read from.
  [[ -n "$root" ]] || root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." 2>/dev/null && pwd)"
  f="${root}/hooks/lib.sh"
  [[ -f "$f" ]] || return 1
  a="$(head -5 "$f" 2>/dev/null | wc -c)"
  b="$(head -5 "$f" 2>/dev/null | tr -d '\r' | wc -c)"
  [[ "$a" -ne "$b" ]]
}

# Folders a tool makes and nobody commits. Skipped only while UNTRACKED: once a
# path is tracked the repository has decided it matters, whatever it is named.
_EXLOOM_SCRATCH='\.playwright-mcp|\.superpowers|node_modules|\.pytest_cache|__pycache__|\.ruff_cache|\.venv|dist|build|\.gradle|bin|obj|\.dart_tool|\.angular|target|coverage'

# Untracked scratch paths in the way, one per line, so /exloom can name what it
# passed over rather than quietly ignoring it.
exloom_scratch_skipped() {
  git status --porcelain -- . ':(exclude).claude/reviews' 2>/dev/null \
    | sed -n 's/^?? //p' \
    | grep -E "^(${_EXLOOM_SCRATCH})/$"
}

# Is there uncommitted work that is actually work?
exloom_work_is_dirty() {
  local left
  left="$(git status --porcelain -- . ':(exclude).claude/reviews' 2>/dev/null \
    | grep -vE "^\?\? (${_EXLOOM_SCRATCH})/$")"
  [[ -n "$left" ]]
}

exloom_repo_lane() {
  local f=".claude/exloom-lane" v=""
  if [[ -f "$f" ]] && git ls-files --error-unmatch "$f" >/dev/null 2>&1; then
    v="$(head -1 "$f" 2>/dev/null | tr -cd 'a-z')"
  fi
  case "$v" in sprint|standard|certified) printf '%s' "$v" ;; *) printf 'standard' ;; esac
}

# The lane declared in the checklist, if any. Reads content on stdin. Empty when
# the branch declares none, which is not an error — the repo default applies.
exloom_declared_lane() {
  local v
  v="$(grep -E '^\*\*Lane:\*\*' | head -1 | sed -E 's/.*Lane:\*\*[[:space:]]*//' \
       | tr '[:upper:]' '[:lower:]' | tr -cd 'a-z')"
  case "$v" in sprint|standard|certified) printf '%s' "$v" ;; *) printf '' ;; esac
}

# The tier the ceremony runs at. Sprint caps it at 1; the recorded tier stays as
# it is, because other checks read it.
exloom_effective_tier() {   # exloom_effective_tier <tier> <lane>
  local tier="$1" lane="${2:-standard}"
  if [[ "$lane" == "sprint" && "$tier" -gt 1 ]] 2>/dev/null; then printf '1'; else printf '%s' "$tier"; fi
}

# Reviewers required at a given tier, plus any the surface demands regardless.
exloom_required_reviewers() {
  local tier="$1" extra="${2:-}" list=""
  case "$tier" in
    0|1) list='l1-reviewer' ;;
    2)   list='l1-reviewer adversarial-reviewer' ;;
    3)   list='l1-reviewer adversarial-reviewer security-auditor' ;;
  esac
  if [[ "$extra" == "security" && "$list" != *security-auditor* ]]; then
    list="$list security-auditor"
  fi
  # Reviewers the repository's own policy demands for the paths in this diff.
  # ADDITIVE, exactly like the tier: there is no key that removes a reviewer the
  # tier already requires, because a config able to subtract a reviewer is an
  # escape hatch on the check that decides whether anything was reviewed.
  local repo a
  repo="${3:-}"
  for a in $repo; do
    case " $list " in *" $a "*) ;; *) list="$list $a" ;; esac
  done
  printf '%s' "$list"
}

# The reviewers repository policy adds for the files in this diff.
exloom_policy_required_reviewers() {   # exloom_policy_required_reviewers <base> <tip>
  local files
  files="$(git diff --name-only "$1" "$2" -- . ':(exclude).claude/reviews' 2>/dev/null)"
  [[ -n "$files" ]] || return 0
  exloom_policy_reviewers "$files" 2>/dev/null || true
}

# How many review rounds has this branch had? Distinct commits appearing in the
# L1 receipt, which holds one JSON line per real dispatch. Deterministic — no
# model, no judgement.
#
# Counts BOTH the committed receipts and any sitting uncommitted in the working
# tree, then de-duplicates. Reading only the committed ref would answer 0
# whenever the receipts have not been committed yet, which is most of the time,
# since nothing commits them until /review-complete says so. A counter that
# reports "no rounds" when it cannot see the rounds is worse than one that
# errors: it fails open in the mechanism whose only job is to notice
# accumulation.
exloom_round_count() {   # exloom_round_count <checklist> <tip>
  local vdir committed working d
  vdir="$(exloom_verdict_dir "$1")"
  # With a dispatch log, a round is a whole-branch l1-reviewer dispatch, so
  # committing receipts never adds one.
  d="$( { MSYS_NO_PATHCONV=1 git show "${2}:${vdir}/dispatches.jsonl" 2>/dev/null; cat "${vdir}/dispatches.jsonl" 2>/dev/null; } \
    | grep -F '"agent":"l1-reviewer","key":"final"' | sort -u | awk 'END{print NR}')"
  if [[ "$d" -gt 0 ]]; then printf '%s\n' "$d"; return 0; fi
  committed="$(MSYS_NO_PATHCONV=1 git show "${2}:${vdir}/l1-reviewer.json" 2>/dev/null || true)"
  working="$(cat "${vdir}/l1-reviewer.json" 2>/dev/null || true)"
  # awk, not `grep -c . || printf 0`: on no match grep prints 0 AND exits 1, so
  # the fallback also fires and the answer becomes the two-line string "0\n0",
  # which every arithmetic test on it rejects with a syntax error.
  printf '%s\n%s\n' "$committed" "$working" \
    | sed -n 's/.*"head"[[:space:]]*:[[:space:]]*"\([0-9a-f]\{7,40\}\)".*/\1/p' \
    | sort -u | awk 'END{print NR}'
}

# The round cap. A repo may raise or lower it with a COMMITTED
# .claude/exloom-max-rounds holding a single number — committed because raising
# it weakens the gate, and that should be a reviewed change.
exloom_max_rounds() {
  local f=".claude/exloom-max-rounds" n=""
  if [[ -f "$f" ]] && git ls-files --error-unmatch "$f" >/dev/null 2>&1; then
    n="$(head -1 "$f" 2>/dev/null | tr -cd '0-9')"
  fi
  [[ -n "$n" && "$n" -ge 1 ]] 2>/dev/null && printf '%s' "$n" || printf '3'
}

# Has the user been asked, and decided to ship at the cap?
#
# The session records this in the checklist AFTER it puts the report in front of
# the user and takes an explicit answer. The control is the asking, not the file:
# the block message instructs the session to show the report in the conversation
# and offer named options.
#
# Mechanically, all this checks is that the escape-hatch section carries a line
# naming the cap with a reason after it. The reason is for the next reader, not
# for the gate. A protected file the person must edit from a shell would be
# worse — that is an obstacle, not a decision point.
exloom_cap_override() {   # exloom_cap_override <checklist> <tip>
  local content
  content="$(MSYS_NO_PATHCONV=1 git show "${2}:${1}" 2>/dev/null || true)"
  [[ -n "$content" ]] || return 1
  printf '%s\n' "$content" \
    | grep -qiE '^[[:space:]]*-[[:space:]]*(user approved at round cap|shipped at round cap)[[:space:]]*—[[:space:]]*\S' || return 1
  return 0
}

# Severity of findings per round, so the report can say whether the branch is
# settling or falling apart. Reads <agent>.findings.jsonl, which records a
# severity and a round for every finding and which nothing else consumes.
# Echoes e.g. "round 1: 3 HIGH 2 MED | round 2: 1 HIGH | round 3: 0"
exloom_severity_trend() {   # exloom_severity_trend <checklist> <tip>
  local vdir all r line out="" hi med lo
  vdir="$(exloom_verdict_dir "$1")"
  all="$(MSYS_NO_PATHCONV=1 git show "${2}:${vdir}" 2>/dev/null | grep 'findings.jsonl' || true)"
  local combined=""
  while IFS= read -r f; do
    [[ -n "$f" ]] || continue
    combined="${combined}$(MSYS_NO_PATHCONV=1 git show "${2}:${vdir}/${f}" 2>/dev/null || true)
"
  done <<< "$all"
  [[ -n "$(printf '%s' "$combined" | tr -d '[:space:]')" ]] || return 1
  for r in $(printf '%s\n' "$combined" | sed -n 's/.*"round":\([0-9]*\).*/\1/p' | sort -un); do
    line="$(printf '%s\n' "$combined" | grep "\"round\":${r},")"
    hi="$(printf '%s\n' "$line" | grep -c '"severity":"HIGH"' || true)"
    med="$(printf '%s\n' "$line" | grep -c '"severity":"MED"' || true)"
    lo="$(printf '%s\n' "$line" | grep -c '"severity":"LOW"' || true)"
    out="${out}round ${r}: ${hi} critical, ${med} important, ${lo} minor
"
  done
  printf '%s' "$out"
}

# The CRITICAL findings each reviewer's latest pass left open, one JSON line each.
# A latest pass that approved leaves nothing open, whatever an earlier pass found.
_exloom_open_critical_lines() {   # _exloom_open_critical_lines <checklist> <tip>
  local vdir all f agent last receipt head maxr pass addressed
  vdir="$(exloom_verdict_dir "$1")"
  all="$(MSYS_NO_PATHCONV=1 git show "${2}:${vdir}" 2>/dev/null | grep 'findings.jsonl' || true)"
  while IFS= read -r f; do
    [[ -n "$f" ]] || continue
    agent="${f%.findings.jsonl}"
    last="$(MSYS_NO_PATHCONV=1 git show "${2}:${vdir}/${f}" 2>/dev/null || true)"
    receipt="$(MSYS_NO_PATHCONV=1 git show "${2}:${vdir}/${agent}.json" 2>/dev/null | grep '"verdict"' | tail -1)"
    if [[ -n "$receipt" ]]; then
      printf '%s' "$receipt" | grep -q '"verdict":"APPROVED"' && continue
      head="$(printf '%s' "$receipt" | sed -n 's/.*"head":"\([0-9a-f]*\)".*/\1/p')"
      last="$(printf '%s\n' "$last" | grep -F "\"head\":\"${head}\"")"
    fi
    maxr="$(printf '%s\n' "$last" | sed -n 's/.*"round":\([0-9]*\).*/\1/p' | sort -un | tail -1)"
    [[ -n "$maxr" ]] || continue
    pass="$(printf '%s\n' "$last" | grep "\"round\":${maxr},")"
    addressed="$(printf '%s\n' "$pass" | grep -F '"scope":"ADDRESSED"' | sed -n 's/.*"cite":"\([^"]*\)".*/"cite":"\1"/p')"
    printf '%s\n' "$pass" | grep '"severity":"HIGH"' | grep -vF '"scope":"ADDRESSED"' \
      | { if [[ -n "$addressed" ]]; then grep -vF -e "$addressed"; else cat; fi; }
  done <<< "$all"
}

# How many unresolved CRITICAL findings are open? This decides the recommendation.
# Counted by fingerprint: one defect reported in three passes is one thing open.
exloom_open_criticals() {   # exloom_open_criticals <checklist> <tip>
  _exloom_open_critical_lines "$1" "$2" | sed -n 's/.*"fingerprint":"\([^"]*\)".*/\1/p' | sort -u | awk 'END{printf "%d", NR}'
}

# WHICH criticals are open: up to four `file:line` cites, so the user chooses on defects, not a score.
exloom_open_critical_cites() {   # exloom_open_critical_cites <checklist> <tip>
  _exloom_open_critical_lines "$1" "$2" | sed -n 's/.*"cite":"\([^"]*\)".*/\1/p' \
    | sort -u | head -4 | paste -sd', ' - 2>/dev/null
}

# Did the LAST review pass look at code anyone had changed?
#
# A review pass does not fix anything. Running a pass on a tip identical to the
# previous pass's is a guaranteed repeat of the previous pass's findings: it
# spends a round and moves nothing. The thing that has to happen between rounds
# is a FIX, so the report needs to be able to say when one did not.
#
# Returns 0 when the last pass reviewed unchanged code (a no-op pass), 1 when
# code moved between the last two passes or there are not yet two to compare.
exloom_last_pass_was_noop() {   # exloom_last_pass_was_noop <checklist> <tip>
  local vdir committed working heads prev cur
  vdir="$(exloom_verdict_dir "$1")"
  committed="$(MSYS_NO_PATHCONV=1 git show "${2}:${vdir}/l1-reviewer.json" 2>/dev/null || true)"
  working="$(cat "${vdir}/l1-reviewer.json" 2>/dev/null || true)"
  # Order of first appearance, not sort order: these are passes in sequence.
  heads="$(printf '%s\n%s\n' "$committed" "$working" \
    | sed -n 's/.*"head"[[:space:]]*:[[:space:]]*"\([0-9a-f]\{7,40\}\)".*/\1/p' \
    | awk '!seen[$0]++' | tail -2)"
  [[ "$(printf '%s\n' "$heads" | grep -c .)" -eq 2 ]] || return 1
  prev="$(printf '%s\n' "$heads" | head -1)"
  cur="$(printf '%s\n' "$heads" | tail -1)"
  git cat-file -e "${prev}^{commit}" 2>/dev/null || return 1
  git cat-file -e "${cur}^{commit}" 2>/dev/null || return 1
  exloom_diff_is_behavioural "$prev" "$cur" && return 1
  return 0
}

# Top-level `- ` items under `## Rulings` in the committed checklist. An
# indented line is an example, not a ruling.
exloom_rulings() {   # exloom_rulings <checklist> <tip>
  MSYS_NO_PATHCONV=1 git show "${2}:${1}" 2>/dev/null | tr -d '\r' \
    | awk '/^## Rulings[[:space:]]*$/{f=1; next} /^## /{f=0} f && /^- /'
}

_exloom_print_rulings() {   # _exloom_print_rulings <checklist> <tip>
  local r; r="$(exloom_rulings "$1" "$2")"
  [[ -n "$r" ]] || return 0
  echo "exloom: rulings recorded in $1:" >&2
  printf '%s\n' "$r" | sed 's/^/  /' >&2
}

# Does a ruling line name <cite> with a disposition? DEFERRED needs a ticket id
# with a digit in it; <need_quote> 1 also needs the user's words in quotes.
_exloom_ruled() {   # _exloom_ruled <rulings> <cite> <need_quote>
  local line pre rest
  while IFS= read -r line; do
    [[ "$line" == *"$2"* ]] || continue
    pre="${line%%"$2"*}"; rest="${line#*"$2"}"
    [[ "$pre" =~ [A-Za-z0-9_./-]$ || "$rest" =~ ^[0-9] ]] && continue
    printf '%s' "$rest" | grep -qE '^[`[:space:]]*(—|–|-|:)?[[:space:]]*(PARKED|DEFERRED[[:space:]]+#?[A-Za-z]*[A-Za-z0-9_-]*[0-9])' || continue
    if [[ "$3" == "1" ]]; then
      printf '%s' "$rest" | grep -qE '"[^"]{3,}"|“[^”]{3,}”' || continue
    fi
    return 0
  done <<< "$1"
  return 1
}

# Echoes the cites of the in-scope findings a REJECTED review recorded at <sha>
# that have no ruling. Returns 0 when all are ruled, 1 when some are not, and 2
# when the review recorded no findings at all. A verify review whose findings all
# fall outside its fix range has nothing in scope, so nothing to rule.
_exloom_unruled_findings() {   # <checklist> <tip> <agent> <sha> <need_quote>
  local all findings rulings fline cite sev reason nq out=""
  all="$(MSYS_NO_PATHCONV=1 git show "${2}:$(exloom_verdict_dir "$1")/${3}.findings.jsonl" 2>/dev/null \
    | grep -F "\"head\":\"${4}\"")"
  [[ -n "$all" ]] || return 2
  findings="$(printf '%s\n' "$all" | grep -vF -e '"scope":"PRE-EXISTING"' -e '"scope":"OUT-OF-SCOPE"' -e '"scope":"ADDRESSED"' -e '"severity":"LOW"')"
  if [[ -z "$findings" ]]; then
    # Only when the hook saw no blocking item it could not parse.
    MSYS_NO_PATHCONV=1 git show "${2}:$(exloom_verdict_dir "$1")/${3}.json" 2>/dev/null \
      | grep -F "\"head\":\"${4}\"" | grep -F '"verdict":"REJECTED"' | tail -1 \
      | grep -qF '"round_needed":"NO"' && return 0
    return 2
  fi
  rulings="$(exloom_rulings "$1" "$2")"
  while IFS= read -r fline; do
    cite="$(printf '%s' "$fline" | sed -n 's/.*"cite":"\([^"]*\)".*/\1/p')"
    sev="$(printf '%s' "$fline" | sed -n 's/.*"severity":"\([A-Z]*\)".*/\1/p')"
    reason="$(printf '%s' "$fline" | sed -n 's/.*"reason":"\([^"]*\)".*/\1/p')"
    [[ -n "$cite" ]] || continue
    nq=0; [[ "$5" == "1" && "$sev" == "HIGH" ]] && nq=1
    _exloom_ruled "$rulings" "$cite" "$nq" || out="${out}${cite} (${sev})${reason:+ — $reason}"$'\n'
  done <<< "$findings"
  [[ -z "$out" ]] && return 0
  printf '%s' "$out" | sort -u
  return 1
}

# exloom_check_verdicts <checklist> <tier> <tip> <reviewed-sha> <action>
#
# Only the L1 reviewer's approval must cover the shipped commit. The others must
# have RUN and APPROVED at some point on this branch.
#
# Requiring every reviewer to approve the SAME commit is what makes a review loop
# fail to converge: any fix creates a new commit, which cancels every approval —
# including from reviewers already satisfied — so N reviewers must simultaneously
# approve a target that moves each time one of them is answered, and the expected
# number of rounds grows as 1/p^N. Decoupling makes it 1/p. L1 covers what ships;
# the others cover that a hostile pass and a security pass happened and that
# their findings were addressed.
exloom_check_verdicts() {
  local checklist="$1" tier="$2" tip="$3" reviewed="$4" action="$5" lane="${6:-standard}"
  local vdir agent file content sha ok approved_at behind seen_verdict dispatch_only
  local last_kind last_sha last_mode rejected_shas unruled own ruling_notes="" ruled=0 need_quote=0
  local -a missing=() stale=() unapproved=() launched=()
  vdir="$(exloom_verdict_dir "$checklist")"
  [[ "$tier" -ge 3 || "$lane" == "certified" ]] 2>/dev/null && need_quote=1

  # Security review is triggered by SURFACE as well as by tier — see
  # exloom_security_surface. Computed once here rather than in the tier lookup,
  # because only this function knows which commits are being compared.
  local sec_base sec_extra=""
  # The same fork point the tier uses. Taking the first base that resolves would
  # compare the branch against a stale release branch, so a dependency bump
  # somebody else made months ago would read as this change's security surface.
  sec_base="$(exloom_fork_point "$reviewed" || true)"
  if [[ -n "$sec_base" ]] && exloom_security_surface "$sec_base" "$reviewed"; then
    sec_extra="security"
  fi

  for agent in $(exloom_required_reviewers "$tier" "$sec_extra"); do
    file="${vdir}/${agent}.json"
    # MSYS_NO_PATHCONV: Git Bash on Windows mangles the `ref:path` argument.
    content="$(MSYS_NO_PATHCONV=1 git show "${tip}:${file}" 2>/dev/null || true)"
    if [[ -z "$content" ]]; then missing+=( "$agent" ); continue; fi
    ok=0; rejected=0; approved_at=""; seen_verdict=0; dispatch_only=""; last_kind=""; last_sha=""; last_mode=""; rejected_shas=""

    # A receipt with no verdict is NOT accepted, whatever wrote it.
    #
    # Such a line says a reviewer was launched. It does not say what the reviewer
    # concluded, and "we do not know what it concluded" is not approval. The
    # asymmetry is not close: refusing one costs a single re-dispatch, accepting
    # one ships code nobody has been shown to have reviewed. The gate may not
    # guess in the permissive direction.
    #
    # Read whole receipt LINES, so that the commit and the verdict on one line
    # are evaluated together. Reading the two fields separately would let an
    # APPROVED verdict from an old commit vouch for a REJECTED review of the
    # current one.
    while IFS= read -r rline || [[ -n "$rline" ]]; do
      [[ -z "$rline" ]] && continue
      sha="$(printf '%s' "$rline" | sed -n 's/.*"head"[[:space:]]*:[[:space:]]*"\([0-9a-f]\{7,40\}\)".*/\1/p')"
      [[ -n "$sha" ]] || continue
      if [[ "$rline" == *'"subagent_type"'* && "$rline" != *'"subagent_type":"exloom:'"$agent"'"'* ]]; then continue; fi
      git rev-parse --verify "${sha}^{commit}" >/dev/null 2>&1 || continue
      # Only L1 must cover the SHIPPED commit. For the others, having run and
      # approved anywhere on this branch is enough — see the header. A
      # checklist-only or comment-only commit must not invalidate even L1.
      if [[ "$agent" == "l1-reviewer" ]]; then
        if [[ -n "$(git diff --name-only "$sha" "$reviewed" -- . ':(exclude).claude/reviews' 2>/dev/null)" ]]; then
          own="$(exloom_own_base "$sha" "$reviewed")"
          git diff --name-only "$own" "$reviewed" -- . ':(exclude).claude' 2>/dev/null \
            | _exloom_only_reference_docs "$sha" \
            || { exloom_diff_is_behavioural "$own" "$reviewed" && continue; }
        fi
      fi

      # A dispatch is not a review, and a reviewer that returned REJECTED must
      # not satisfy the gate it was dispatched to satisfy. A line either states a
      # verdict or it records a launch; only the first is evidence.
      # The latest verdict counts, but a re-run at a commit already REJECTED cannot approve it.
      case "$rline" in
        *'"verdict":"APPROVED"'*)
          seen_verdict=1
          if [[ " $rejected_shas " == *" $sha "* ]]; then last_kind=REJECTED; last_sha="$sha"
          else last_kind=APPROVED; approved_at="$sha"; fi ;;
        *'"verdict":"REJECTED"'*) seen_verdict=1; last_kind=REJECTED; last_sha="$sha"; rejected_shas+=" $sha"
          last_mode=full; [[ "$rline" == *'"mode":"verify"'* ]] && last_mode=verify ;;
        *'"verdict":"UNKNOWN"'*)  seen_verdict=1; last_kind=UNKNOWN ;;
        *) dispatch_only="$sha" ;;
      esac
    done < <(printf '%s\n' "$content")
    case "$last_kind" in
      APPROVED) ok=1 ;;
      REJECTED|UNKNOWN) rejected=1 ;;
    esac
    if [[ $ok -ne 1 && "$last_kind" == "REJECTED" ]]; then
      unruled="$(_exloom_unruled_findings "$checklist" "$tip" "$agent" "$last_sha" "$need_quote")"
      case $? in
        0) ok=1; ruled=1 ;;
        2) ruling_notes="${ruling_notes}  ${agent}: no findings were recorded for its REJECTED review, so none
    can be ruled on. Re-dispatch it.
" ;;
        *) if [[ "$last_mode" == "verify" ]]; then
             ruling_notes="${ruling_notes}  ${agent}: still open after a verify of the fix:
$(printf '%s\n' "$unruled" | sed 's/^/    /')
  Ask the user about each one, showing the reviewer's reason. Their options:
    \"Fix again\" — dispatch exloom:fixer with it, then ${agent} in verify mode
    \"Not a real problem, ignore (PARKED)\" — '- <cite> — PARKED: <why>' under '## Rulings'
    \"Fix later, with a ticket (DEFERRED)\" — '- <cite> — DEFERRED <ticket>: <why>' under '## Rulings'
"
           else
             ruling_notes="${ruling_notes}  ${agent}: findings to fix:
$(printf '%s\n' "$unruled" | sed 's/^/    /')
  Dispatch exloom:fixer with them, then ${agent} in verify mode.
"
           fi ;;
      esac
    fi
    if [[ $ok -ne 1 ]]; then
      if   [[ $rejected -eq 1 ]];        then unapproved+=( "$agent" )
      elif [[ -n "$dispatch_only" ]];    then launched+=( "$agent" )
      else                                    stale+=( "$agent" ); fi
    elif [[ "$agent" != "l1-reviewer" && -n "$approved_at" ]]; then
      # Decoupling means these reviewers approve code and then more code lands.
      # That gap is a real exposure: fixes made in response to round-1 findings
      # are exactly the commits most likely to touch an integration seam, and a
      # hostile pass is what catches those. It cannot be closed without either
      # re-running every reviewer per commit (the loop) or reviewing only the
      # delta (unsound), so it is DISCLOSED instead — a fact for whoever reads
      # the PR, never a block.
      behind="$(git rev-list --count "${approved_at}..${reviewed}" 2>/dev/null || echo 0)"
      if [[ "${behind:-0}" -gt 0 ]]; then
        echo "exloom: ${agent} approved ${approved_at:0:12} — ${behind} commit(s) have landed since; it did not see them." >&2
      fi
    fi
  done

  # ---------- the round cap ----------
  #
  # The cap is a property of the branch, not of the findings, so it is evaluated
  # whether or not anything is outstanding. Checking it only when a reviewer is
  # unsatisfied would let a branch reach round ten, satisfy everyone, and ship
  # without the count ever surfacing.
  #
  # A counter that only goes up is the point: it cannot be satisfied by more
  # work, only by a person deciding the branch is done taking rounds.
  local rounds max
  rounds="$(exloom_round_count "$checklist" "$tip")"
  max="$(exloom_max_rounds)"

  local outstanding=""
  [[ ${#unapproved[@]} -gt 0 ]] && outstanding="$(printf '  %s — reviewed this code and did NOT approve\n' "${unapproved[@]}")"
  [[ ${#stale[@]} -gt 0 ]]      && outstanding="${outstanding}$(printf '  %s — approved earlier code, not the current tip\n' "${stale[@]}")"
  [[ ${#launched[@]} -gt 0 ]]   && outstanding="${outstanding}$(printf '  %s — launched, but its report never reached exloom\n' "${launched[@]}")"
  [[ ${#missing[@]} -gt 0 ]]    && outstanding="${outstanding}$(printf '  %s — never dispatched\n' "${missing[@]}")"

  # The cap override answers a question about ROUNDS. It is not an answer about
  # whether anyone reviewed the code.
  #
  # Checked here rather than above the receipt evaluation, because returning
  # early would let a recorded "merge as-is" waive the requirement that reviewers
  # ran at all — and the report a person answers that question against is built
  # from those same receipts, so a broken pipeline makes the question itself
  # wrong. The override clears the cap and nothing else; outstanding reviewers
  # still block, and say so.
  if [[ "$rounds" -ge "$max" ]] && exloom_cap_override "$checklist" "$tip"; then
    if [[ -z "$outstanding" ]]; then
      echo "exloom: shipping at ${rounds} passes on a decision recorded in ${checklist}." >&2
      _exloom_print_rulings "$checklist" "$tip"
      return 0
    fi
    _exloom_block "$action" "A round-cap decision is recorded in ${checklist}, but it does not
cover this.

The cap answers 'have we reviewed enough times'. It does not answer 'did anyone
review this', and these reviewers have not:


${outstanding}
${ruling_notes}$(exloom_evidence_blind_note "$checklist" "$tip" || true)
Fix the reviewers listed above, or remove the cap decision if it was made on a
report that showed them as satisfied."
    return 2
  fi

  if [[ "$rounds" -ge "$max" ]]; then
    [[ -n "$outstanding" ]] || outstanding="  every required reviewer is satisfied at this commit
"
    local trend crit cites fix_opt rec noop="" blind=""
    trend="$(exloom_severity_trend "$checklist" "$tip" 2>/dev/null || true)"
    # "(no findings recorded)" reads as a clean branch. When the pipeline is
    # blind it instead means nothing was ever parsed, and rendering the two the
    # same way tells an author there is nothing to fix when the truth is that
    # nobody knows.
    if blind="$(exloom_evidence_blind_note "$checklist" "$tip")"; then
      trend="  (nothing was recorded — see the warning above)
"
      blind="${blind}

"
    elif [[ -z "$trend" ]]; then
      trend="  (no findings recorded)
"
    fi
    crit="$(exloom_open_criticals "$checklist" "$tip" 2>/dev/null || echo 0)"
    cites="$(exloom_open_critical_cites "$checklist" "$tip" 2>/dev/null || true)"

    # A pass is not a fix. If the last pass reviewed the same code as the one
    # before it, say so plainly — that round bought nothing, and repeating it
    # buys nothing either.
    if exloom_last_pass_was_noop "$checklist" "$tip" 2>/dev/null; then
      noop="
NOTE: the last review pass ran against the same code as the pass before it. No
fix landed between them, so it returned the same findings. Another pass with no
fix in front of it will do the same.
"
    fi

    if [[ "${crit:-0}" -gt 0 ]]; then
      if [[ -n "$cites" ]]; then
        fix_opt="Fix ${cites}, then re-review"
      else
        fix_opt="Fix the ${crit} open critical finding(s), then re-review"
      fi
      rec="FIX, THEN RE-REVIEW — ${crit} critical finding(s) are still open."
    else
      fix_opt="Fix something anyway, then re-review"
      rec="MERGE — no critical findings are open. The remaining items are important or minor."
    fi

    # NOT permissionDecision:"ask". That renders as approve/cancel on the push
    # itself, and cancel is a tool refusal rather than an answer: the push dies,
    # the session has nothing to act on, and the person has to retype their
    # intent. A cap is a decision point, so it must produce a DECISION.
    #
    # So this blocks, and hands the session the question to put to the user. The
    # push stays blocked either way — the gate is enforced here, in the hook.
    # What the session controls is only which of the named options is carried
    # out.
    _exloom_block "$action" "${blind}Review has run ${rounds} passes on this branch (cap ${max}).

Findings by pass:
${trend}
Reviewer status:
${outstanding}${noop}
RECOMMENDATION: ${rec}

STOP AND ASK THE USER. Use AskUserQuestion with exactly these options, the
recommended one first, and do NOT decide it yourself:

  - ${fix_opt}
  - Accept the open items with a ruling each (PARKED or DEFERRED)
  - Show me the findings first

Then carry out what they choose:
  fix     -> make the fix, commit it, re-dispatch l1-reviewer, come back here
  accept  -> record their answer in ${checklist} under 'Escape hatches used' as
             '- User approved at round cap — <their words>', add a ruling for
             each open finding under '## Rulings', commit it, push again
  show    -> print the findings from ${vdir}/*.findings.jsonl and ask again

Do not record that answer unless they actually gave it. Re-running the reviewers
without a fix in between does not clear this — it is the same code and it will
return here with the same findings."
    return 2
  fi

  if [[ ${#missing[@]} -eq 0 && ${#stale[@]} -eq 0 && ${#unapproved[@]} -eq 0 && ${#launched[@]} -eq 0 ]]; then
    _exloom_print_rulings "$checklist" "$tip"
    return 0
  fi

  local detail="Tier ${tier} requires a verdict receipt from each of: $(exloom_required_reviewers "$tier" "$sec_extra")."
  # Say which lane set that bar. A Sprint branch is asked for one reviewer where
  # the tier would have asked for three, and a reader of this message should not
  # have to work out why the demand looks light.
  [[ "$lane" == "sprint" ]] && detail="This branch is on the Sprint lane, so the reviewer set is capped at Tier 1.
${detail}"
  [[ -n "$sec_extra" ]] && detail="${detail}
security-auditor is required by the SURFACE this diff touches (a dependency
manifest or a deserialization entry point), not by the tier."
  [[ ${#missing[@]} -gt 0 ]] && detail="${detail}

Never dispatched (no receipt in ${vdir}/):
$(printf '  - %s\n' "${missing[@]}")"
  [[ ${#stale[@]} -gt 0 ]] && detail="${detail}

Dispatched, but only against code that has since changed (re-run them):
$(printf '  - %s\n' "${stale[@]}")
Only l1-reviewer has to cover the commit you ship; if it is listed here, re-run
just that one. The others need to have run and approved anywhere on this branch."
  [[ ${#launched[@]} -gt 0 ]] && detail="${detail}

Launched, but their report never reached exloom (re-dispatch them):
$(printf '  - %s\n' "${launched[@]}")
The receipt records the launch and nothing else, so what the reviewer concluded
is unknown — and an unknown conclusion is not an approval. The usual cause is a
subagent dispatched with a NAME, which routes its report to the mailbox instead
of the tool result exloom reads. Dispatch it again without a name."
  [[ ${#unapproved[@]} -gt 0 ]] && detail="${detail}

Reviewed the current code, but did NOT approve it:
$(printf '  - %s\n' "${unapproved[@]}")
UNKNOWN means the report carried no 'VERDICT: APPROVED' line; re-dispatch it.
A REJECTED review is fixed by exloom:fixer and verified. Findings the verify
marks ADDRESSED close on their own; the user rules on the rest in ${checklist}.
$( [[ $need_quote -eq 1 ]] && echo "At Tier 3 and on the Certified lane, a ruling on a Critical finding quotes the
user's words in double quotes.")
${ruling_notes}"

  _exloom_block "$action" "${detail}

Receipts are written by exloom when a reviewer subagent actually completes — they
cannot be written by hand. Run /exloom: it dispatches the reviewers and commits the
receipts with the checklist."
  return 2
}

# ---------- change classification ----------
# exloom_diff_is_behavioural <from> <to>
# Returns 0 when the diff could change behaviour, 1 when it provably cannot.
#
# Without this, a comment-only fix invalidates every receipt and mandates another
# round, so the loop has no terminating state.
#
# CONSERVATIVE BY DESIGN: non-behavioural only when every added and removed line
# is blank or starts with a comment marker. Being wrong here costs one extra
# review; being wrong the other way ships unreviewed code.
# Like exloom_diff_is_behavioural, but only ADDED lines count: a pure deletion adds nothing.
exloom_diff_adds_behaviour() {   # exloom_diff_adds_behaviour <from> <to>
  _EXLOOM_ADDED_ONLY=1 exloom_diff_is_behavioural "$1" "$2"
}
exloom_diff_is_behavioural() {
  local from="$1" to="$2" files f ext body line stripped marker rest

  # ---------- binary and metadata changes are ALWAYS behavioural ----------
  # For a binary change `git diff` emits only "Binary files a/x and b/x differ",
  # with no +/- lines at all, so a purely line-based classifier would call it
  # non-behavioural — and swapping a vendored .jar, a .dll, a model weight, a
  # keystore or a wasm blob would keep a stale review valid. A pure rename and a
  # file-mode change have the same shape.
  #
  # --numstat reports "-\t-\tpath" for binary content, which is unambiguous.
  if git diff --numstat "$from" "$to" -- . ':(exclude).claude/reviews' 2>/dev/null \
     | grep -qE '^-[[:space:]]+-[[:space:]]'; then
    return 0
  fi
  local meta_re='^(old mode|new mode|rename from|rename to|deleted file|new file) '
  [[ -n "${_EXLOOM_ADDED_ONLY:-}" ]] && meta_re='^(old mode|new mode|rename from|rename to|new file) '
  if git diff --no-color "$from" "$to" -- . ':(exclude).claude/reviews' 2>/dev/null \
     | grep -qE "$meta_re"; then
    return 0
  fi

  # ---------- comment markers are per-language, never universal ----------
  # Treating `#` as a comment everywhere classifies real code as inert:
  #   #define TIMEOUT 300 / #include <stdlib.h>   (C/C++/ObjC/C#)
  #   #[derive(...)] / #![allow]                  (Rust attributes)
  #   #login { display: none }                    (CSS id selector)
  #   //go:build linux / //go:generate            (Go directives)
  #   #!/bin/sh                                   (shebang)
  # Any one of those is enough to flip a whole diff to non-behavioural.
  #
  # So the marker set is chosen per file, and a file whose language is unknown is
  # treated as having NO comment markers — every changed line counts.
  #
  # core.quotepath=false: git otherwise quotes paths containing non-ASCII or
  # special characters, and the quoted form matches no file on disk.
  files="$(git -c core.quotepath=false diff --name-only "$from" "$to" -- . ':(exclude).claude/reviews' 2>/dev/null)"
  [[ -n "$files" ]] || return 1

  while IFS= read -r f; do
    [[ -n "$f" ]] || continue
    ext="${f##*.}"
    case "$ext" in
      py|rb|yaml|yml|toml|ini|cfg|conf|tf|Dockerfile|dockerfile|gitignore|env)
        marker='#' ;;
      sh|bash|zsh)
        # No marker: a `#` line may be a heredoc body, and there is no way to tell
        # from a diff line. Every changed line counts.
        marker='' ;;
      java|kt|kts|scala|groovy|js|jsx|ts|tsx|mjs|cjs|go|swift|dart|php|c|h|cc|cpp|hpp|cs|rs|proto)
        # `//` only. NOT `#` (C preprocessor, C# directives, Rust attributes) and
        # NOT `--` (a wrapped CLI flag). `//go:` is a directive, excluded below.
        marker='//' ;;
      sql|hs|lua|elm)      marker='--' ;;
      md|markdown|html|htm|xml|svg|vue) marker='<!--' ;;
      *)                   marker='' ;;   # unknown language: nothing is a comment
    esac

    # `-w` ignores whitespace-only changes. That is right for a brace language,
    # where reindenting a block changes nothing, and WRONG wherever indentation
    # is syntax: in Python, de-indenting a line moves it out of an `if` branch;
    # in YAML it re-parents a key. Both are behavioural and both are invisible to
    # `-w`, which would score the change inert and leave a stale receipt valid.
    local wsflag='-w'
    case "$ext" in
      py|pyi|pyx|yaml|yml|sass|styl|pug|jade|haml|slim|coffee|nim|cr) wsflag='' ;;
    esac
    if [[ -n "$wsflag" ]]; then
      body="$(git diff -w --no-color "$from" "$to" -- "$f" 2>/dev/null)" || return 0
    else
      body="$(git diff --no-color "$from" "$to" -- "$f" 2>/dev/null)" || return 0
    fi
    while IFS= read -r line; do
      # Real diff headers have a space then a path; `+++i;` and `---force` do not.
      case "$line" in
        '+++ '*|'--- '*|'@@'*|'diff --git '*|'index '*) continue ;;
        '+'*) ;;
        '-'*) [[ -n "${_EXLOOM_ADDED_ONLY:-}" ]] && continue ;;
        *) continue ;;
      esac
      stripped="${line:1}"
      stripped="${stripped#"${stripped%%[![:space:]]*}"}"
      [[ -z "$stripped" ]] && continue

      case "$marker" in
        '#')  case "$stripped" in '#!'*) return 0 ;; '#'*) continue ;; esac ;;
        '//') case "$stripped" in
                '//go:'*) return 0 ;;            # build/generate directive: code
                '//'*) continue ;;
                '/*'*|'*/'*|'*'|'* '*)           # `*` alone or `* ` is a javadoc line
                  # Code after a closing `*/` is code.
                  if [[ "$stripped" == *'*/'* ]]; then
                    rest="${stripped##*'*/'}"
                    [[ -z "${rest//[[:space:]]/}" ]] && continue
                    return 0
                  fi
                  continue ;;
                '*'*) return 0 ;;                # `*p = x` is a dereference, not a comment
              esac ;;
        '--') case "$stripped" in '--'*) continue ;; esac ;;
        '<!--') case "$stripped" in '<!--'*|'-->'*) continue ;; esac ;;
      esac
      return 0
    done <<< "$body"
  done <<< "$files"
  return 1
}

# ---------- re-finds: the instance-not-the-rule detector ----------
# exloom_check_refinds <checklist> <tip> <action>
# Blocks when the same finding was reported in more than one review round and the
# checklist records no disposition for it.
#
# The same fingerprint two rounds apart is mechanical evidence that a fix
# addressed the instance rather than the rule. It forces a decision, not a fix:
# quantify the guard over the whole class, or say why this is a separate defect.
exloom_check_refinds() {
  local CHECKLIST_CONTENT="${CHECKLIST_CONTENT:-}"
  local checklist="$1" tip="$2" action="$3"
  local vdir content fp rounds refinds=""

  vdir="$(exloom_verdict_dir "$checklist")"
  # Findings files are per-agent, read from the working tree: they are written by
  # a hook and protected from hand-editing, same as every other receipt.
  content="$(cat "${vdir}"/*.findings.jsonl 2>/dev/null || true)"
  [[ -n "$content" ]] || return 0

  while IFS= read -r fp; do
    [[ -n "$fp" ]] || continue
    rounds="$(printf '%s\n' "$content" | grep -F "\"fingerprint\":\"${fp}\"" \
              | sed -n 's/.*"round":\([0-9]*\).*/\1/p' | sort -un | tr '\n' ',' | sed 's/,$//')"
    [[ "$rounds" == *,* ]] || continue
    local cite
    cite="$(printf '%s\n' "$content" | grep -F "\"fingerprint\":\"${fp}\"" \
            | sed -n 's/.*"cite":"\([^"]*\)".*/\1/p' | head -1)"
    # Disposed when the checklist names the cite in its Re-finds section.
    # Disposition rules, in order of strictness:
    #
    #   1. A `## Re-finds` section exists -> the cite must appear inside it, with a
    #      disposition keyword on that line or within the two lines after it (the
    #      template's entry is two lines: cite, then `FIXED THE CLASS:` beneath).
    #
    #   2. No `## Re-finds` section -> a checklist from an older template; fall
    #      back to the cite appearing anywhere, so a branch already in flight is
    #      not stranded with no way past the gate.
    if [[ -n "$cite" ]]; then
      local refind_section
      refind_section="$(printf '%s\n' "$CHECKLIST_CONTENT" \
        | awk '/^## Re-finds/{f=1;next} /^## /{f=0} f')"
      if [[ -n "$refind_section" ]]; then
        if printf '%s\n' "$refind_section" \
           | grep -A2 -F -- "$cite" \
           | grep -qE 'FIXED THE CLASS|GENUINELY SEPARATE|FIXED THE INSTANCE|DEFERRED'; then continue; fi
      else
        if printf '%s' "$CHECKLIST_CONTENT" | grep -qF -- "$cite"; then
          echo "exloom: '$cite' disposed by a checklist with no '## Re-finds' section (legacy format, audit)" >&2
          continue
        fi
      fi
    fi
    refinds="${refinds}  - ${cite:-<uncited>}  (reported in rounds ${rounds})"$'\n'
  done < <(printf '%s\n' "$content" | sed -n 's/.*"fingerprint":"\([^"]*\)".*/\1/p' | sort -u)

  [[ -n "$refinds" ]] || return 0

  _exloom_block "$action" "The same finding was reported in more than one review round, and the checklist
records no disposition for it:

${refinds}
A re-find often means the previous fix addressed the instance rather than the rule
behind it. That is worth a decision — it is NOT an instruction to close the class
here. Fixing the instance and tracking the class is a legitimate answer, and
usually the right one.

Record a disposition under '## Re-finds' in ${checklist}, naming the cite, and
pick whichever is true:

  1. FIXED THE INSTANCE — and where the class is tracked.
     \"src/Guard.java:88 FIXED THE INSTANCE — class tracked in PROJ-421\"
  2. DEFERRED — not fixed here, with the ticket.
  3. FIXED THE CLASS — you closed the whole set in this branch. Name the test.
  4. GENUINELY SEPARATE — why this defect is unrelated to the earlier one.

Option 1 matters. Without it the only way past this gate is to close the class in
the current branch, which turns a one-line change into a refactor — and every
line that refactor adds is unreviewed code for the next round to find defects in.

The findings are recorded per reviewer under the verdicts directory, one JSON
line each, in <agent>.findings.jsonl."
  return 2
}

# ---------- remedy choices the author may not make alone ----------
# exloom_check_choices <checklist> <tip> <action>
#
# A reviewer that offers two remedies and leaves the choice open has handed over
# a design decision, not a defect. Blocks until the checklist records an answer
# for each open cite, under "## Remedy choices" as:
#
#     - path/to/file.ext:12 - CHOSE: <the option, in the user's words>
#
# The options put to the person come from the receipt, which the session cannot
# write by hand, so the question cannot be narrowed to the answer the author
# already prefers.
exloom_check_choices() {   # exloom_check_choices <checklist> <tip> <action>
  local checklist="$1" tip="$2" action="$3"
  local vdir listing f content line cite opts open="" answers

  vdir="$(exloom_verdict_dir "$checklist")"
  listing="$(MSYS_NO_PATHCONV=1 git show "${tip}:${vdir}" 2>/dev/null | grep 'choices.jsonl' || true)"
  [[ -n "$listing" ]] || return 0

  answers="$(MSYS_NO_PATHCONV=1 git show "${tip}:${checklist}" 2>/dev/null              | awk '/^## Remedy choices/{f=1;next} /^## /{f=0} f' || true)"

  while IFS= read -r f; do
    [[ -n "$f" ]] || continue
    content="$(MSYS_NO_PATHCONV=1 git show "${tip}:${vdir}/${f}" 2>/dev/null || true)"
    while IFS= read -r line || [[ -n "$line" ]]; do
      [[ -n "$line" ]] || continue
      cite="$(printf '%s' "$line" | sed -n 's/.*"cite"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')"
      [[ -n "$cite" ]] || continue
      printf '%s' "$answers" | grep -qF -- "$cite" && continue
      opts="$(printf '%s' "$line" | sed -n 's/.*"options"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')"
      open="${open}  ${cite}
${opts}
"
    done <<< "$content"
  done <<< "$listing"

  [[ -n "$open" ]] || return 0

  _exloom_block "$action" "A reviewer left the remedy open, and the choice is not yours to make.

${open}
These are the reviewer's own words, read from its receipt.

STOP AND ASK THE USER. Use AskUserQuestion, one question per cite, and state for
each option what it COSTS - which acceptance criterion it gives up, or which
caller stops working. An option that gives up a criterion is a change to what was
agreed, not a fix: say so and let them decide.

Record the answer in ${checklist} under '## Remedy choices' as

  - <cite> - CHOSE: <their words>

then apply it."
  return 2
}

# A spec's criteria in ref form, F-<nnn>/R-<n>/AC-<n>, F taken from its file name.
exloom_spec_criteria() {   # exloom_spec_criteria <spec.md>
  local fnum
  fnum="$(basename "$1" | sed -n 's/^F-\{0,1\}\([0-9][0-9]*\).*/\1/p')"
  [[ -n "$fnum" ]] || fnum="$(tr -d '\r' < "$1" 2>/dev/null | sed -n 's/^ref:[[:space:]]*F-\([0-9][0-9]*\).*/\1/p' | head -1)"
  [[ -n "$fnum" ]] || return 1
  tr -d '\r' < "$1" | awk -v f="$fnum" '
    /^R-[0-9]+/ { r=$0; sub(/^R-/, "", r); sub(/[^0-9].*/, "", r) }
    /^[[:space:]]*AC-[0-9]+/ && r!="" { a=$0; sub(/^[[:space:]]*AC-/, "", a); sub(/[^0-9].*/, "", a); print "F-" f "/R-" r "/AC-" a }'
}

# Criteria marked `· existing`: behaviour the code already has, kept so the change cannot break it.
exloom_spec_existing() {   # exloom_spec_existing <spec.md>
  local refs
  refs="$(exloom_spec_criteria "$1")" || return 1
  tr -d '\r' < "$1" | awk '
    /^R-[0-9]+/ { r=$0; sub(/^R-/, "", r); sub(/[^0-9].*/, "", r) }
    /^[[:space:]]*AC-[0-9]+/ && r!="" && /·[[:space:]]*existing([[:space:]]|$)/ { a=$0; sub(/^[[:space:]]*AC-/, "", a); sub(/[^0-9].*/, "", a); print "/R-" r "/AC-" a }' \
    | while IFS= read -r t; do printf '%s\n' "$refs" | grep -E "^F-[0-9]+${t}\$"; done
}

# The criterion -> test -> fails without -> passes with table, from the latest
# PROVED receipt. With a spec, a criterion no test proved is listed as open.
exloom_criteria_matrix() {   # exloom_criteria_matrix <checklist> <tip> [spec.md]
  _exloom_matrix_table "$(MSYS_NO_PATHCONV=1 git show "${2}:$(exloom_verdict_dir "$1")/proof.json" 2>/dev/null \
    | grep -F '"result":"PROVED"' | tail -1 | sed -n 's/.*"matrix":"\([^"]*\)".*/\1/p')" "${3:-}"
}
_exloom_matrix_table() {   # _exloom_matrix_table <matrix> [spec.md]
  local m="$1" c
  printf '| Criterion | Test | Fails without the change | Passes with it |\n|---|---|---|---|\n'
  printf '%s' "$m" | tr ';' '\n' | awk -F'=' 'NF==3 { printf "| %s | %s | %s | yes |\n", $1, $2, $3 }'
  [[ -n "${2:-}" && -f "${2:-}" ]] || return 0
  while IFS= read -r c; do
    [[ -n "$c" ]] || continue
    case ";${m}" in *";${c}="*) ;; *) printf '| %s | — | open | — |\n' "$c" ;; esac
  done < <(exloom_spec_criteria "$2")
}

# A spec's fingerprint: its raw bytes with CR removed, nothing else changed. Reads <file>, else stdin.
exloom_spec_fingerprint() {   # exloom_spec_fingerprint [file]
  local f="${1:-}" tmp="" h=""
  if [[ -z "$f" ]]; then tmp="$(mktemp)" || return 1; cat > "$tmp"; f="$tmp"; fi
  # The first status line of closed front matter is left out, so marking a spec approved does not undo its approval.
  [[ "$(tr -d '[:space:]' < "$f" 2>/dev/null | head -c 1 | wc -c)" -gt 0 ]] && h="$(tr -d '\r' < "$f" \
    | awk '{l[NR]=$0} END {e=0; if (l[1] ~ /^---[ \t]*$/) for (i=2; i<=NR; i++) if (l[i] ~ /^---[ \t]*$/) {e=i; break}
           s=0; for (i=2; i<e; i++) if (l[i] ~ /^status:/) {
             if (l[i] ~ /^status:[ \t]*(draft|approved|superseded|built)[ \t]*(#[ \t]*draft \| approved \| superseded \| built[ \t]*)?$/) s=i; break}
           for (i=1; i<=NR; i++) if (i!=s) print l[i]}' \
    | git hash-object --stdin 2>/dev/null)"
  [[ -n "$tmp" ]] && rm -f "$tmp"
  [[ -n "$h" ]] && printf '%s\n' "$h"
}
# A person's last recorded answer to one of exloom's questions (record-person-input.sh).
# A branch's identity: its first commit after the fork point, on its own first-parent line. A branch recreated under the same name,
# even from the same base, gets a new one. Empty before the first commit or with no fork point.
exloom_branch_identity() {   # <tip>
  local fk; fk="$(exloom_fork_point "$1" 2>/dev/null)"; [[ -n "$fk" ]] || return 1
  git rev-list --first-parent --topo-order --reverse "$fk..$1" 2>/dev/null | head -1
}
# Recorded answers given on this branch as it now stands: lines stamped with its identity.
_exloom_person_log() {   # <checklist> <tip> <worktree 0|1>
  local v id; v="$(exloom_verdict_dir "$1")"; id="$(exloom_branch_identity "$2")"; [[ -n "$id" ]] || return 0
  { if [[ "$3" == 1 ]]; then cat "$v/person-input.jsonl"; else MSYS_NO_PATHCONV=1 git show "$2:$v/person-input.jsonl"; fi; } 2>/dev/null \
    | tr -d '\r' | grep -F "\"branch\":\"$id\""
}
# A person's last recorded answer to one of exloom's questions (record-person-input.sh).
_exloom_person_choice() {   # <checklist> <work-type|quick-fix> <tip> <worktree 0|1>
  _exloom_person_log "$1" "$3" "$4" | sed -n "s/.*\"check\":\"person-choice\",\"key\":\"$2\",\"answer\":\"\([^\"]*\)\".*/\1/p" | tail -1
}
# The work type a person chose; unanswered counts as the strictest, a new feature.
exloom_work_type() {   # <checklist> <tip> <worktree 0|1>
  local a; a="$(_exloom_person_choice "$1" work-type "$2" "$3" | tr '[:upper:]' '[:lower:]')"
  printf '%s' "${a:-new feature}"
}
# Certified or strict at any of these commits; the branch's own edits cannot lower that floor.
_exloom_certified_at() {   # <commit>...
  local c
  for c in "$@"; do
    [[ -n "$c" ]] || continue
    git cat-file -e "$c:.claude/exloom-strict" 2>/dev/null && return 0
    [[ "$(MSYS_NO_PATHCONV=1 git show "$c:.claude/exloom-lane" 2>/dev/null | head -1 | tr -cd 'a-z')" == certified ]] && return 0
  done
  return 1
}
# The lane: certified when the repo, the checklist or strict mode says so; sprint only on a person's
# "Yes" to the quick-fix question; otherwise standard.
exloom_branch_lane() {   # <checklist> <tip> <worktree 0|1> <checklist content>
  local d fk; d="$(printf '%s\n' "$4" | exloom_declared_lane)"; fk="$(exloom_fork_point "$2" 2>/dev/null)"
  if exloom_is_strict || [[ "$d" == certified || "$(exloom_repo_lane)" == certified ]] || _exloom_certified_at "$fk" \
     $(git for-each-ref --format='%(refname)' refs/remotes/origin/HEAD refs/remotes/origin/main refs/remotes/origin/master 2>/dev/null); then printf 'certified'
  elif [[ "$(_exloom_person_choice "$1" quick-fix "$2" "$3")" == Yes ]]; then printf 'sprint'
  else printf 'standard'; fi
}
# EXLOOM_HEADLESS_APPROVE "1" in Claude Code's managed settings, which only an administrator can write, lets a
# run with no one present stand in for the person's answers outside Certified and strict; each use is recorded.
_exloom_managed_settings_path() {   # no environment variable or outside command decides this path
  local r=/proc/registry/HKEY_LOCAL_MACHINE/SOFTWARE/Microsoft/Windows/CurrentVersion/ProgramFilesDir pf=""
  if [[ -d /proc/registry/HKEY_LOCAL_MACHINE ]]; then
    IFS= read -r -d '' pf < "$r" 2>/dev/null
    [[ "$pf" =~ ^[A-Za-z]:\\ ]] || return 1
    printf '%s' "${pf//\\//}/ClaudeCode/managed-settings.json"
  elif [[ -d "/Library/Application Support" ]]; then printf '%s' "/Library/Application Support/ClaudeCode/managed-settings.json"
  else printf '%s' "/etc/claude-code/managed-settings.json"; fi
}
_exloom_headless_ok() {   # <lane>: read in bash alone, so no program found on PATH can answer for it
  [[ "$1" != certified ]] || return 1
  local f c; f="$(_exloom_managed_settings_path)" && [[ -f "$f" ]] || return 1
  c="$(<"$f")" || return 1
  [[ "$c" =~ \"EXLOOM_HEADLESS_APPROVE\"[[:space:]]*:[[:space:]]*\"1\" ]]
}
_exloom_headless_record() {   # <checklist> <tip> <what> <fingerprint>: 0 once the record is in <tip>
  local v line; v="$(exloom_verdict_dir "$1")"
  line="{\"check\":\"headless-approval\",\"what\":\"$3\",\"fingerprint\":\"$4\""
  MSYS_NO_PATHCONV=1 git show "$2:$v/headless.jsonl" 2>/dev/null | grep -qF "$line" && return 0
  mkdir -p "$v" 2>/dev/null; grep -qF "$line" "$v/headless.jsonl" 2>/dev/null \
    || printf '%s,"branch":"%s","at":"%s"}\n' "$line" "$(exloom_branch_identity "$2")" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$v/headless.jsonl"
  return 1
}
# The last smoke run and its output, as the person was shown them: from <tip>, or from disk.
exloom_smoke_fingerprint() {   # <verdict dir> [tip]
  if [[ -n "${2:-}" ]]; then
    MSYS_NO_PATHCONV=1 git cat-file -e "$2:$1/smoke.json" 2>/dev/null || return 1
    { MSYS_NO_PATHCONV=1 git show "$2:$1/smoke.json" | tail -1; MSYS_NO_PATHCONV=1 git show "$2:$1/smoke.out" 2>/dev/null; } \
      | awk '{sub(/\r$/,"")}1' | exloom_spec_fingerprint
  else
    [[ -f "$1/smoke.json" ]] || return 1
    { tail -1 "$1/smoke.json"; cat "$1/smoke.out" 2>/dev/null; } | awk '{sub(/\r$/,"")}1' | exloom_spec_fingerprint
  fi
}
_exloom_needs_spec_approval() {   # <lane> <work type>
  [[ "$1" != "sprint" && "$2" != "bug fix" && "$2" != "change to existing code" ]]
}
_exloom_spec_approved_on_disk() {   # <checklist> <spec>: a person approved the spec as it is in the working tree
  local want
  want="$(exloom_spec_fingerprint "$2")" || return 1
  _exloom_person_log "$1" HEAD 1 | sed -n 's/.*"spec":"\([0-9a-f]\{40,64\}\)".*/\1/p' | grep -qxF "$want"
}
# True when a person approved the spec, changed on this branch, exactly as it is at <tip>.
_exloom_person_spoke_after() {   # _exloom_person_spoke_after <checklist> <tip> <worktree 0|1> <spec>
  local v fork want seen
  v="$(exloom_verdict_dir "$1")"
  fork="$(exloom_fork_point "$2" 2>/dev/null)" || return 1
  [[ -n "$fork" && -n "$(git log -1 --format=%H "$fork..$2" -- "$4" 2>/dev/null)" ]] || return 1
  MSYS_NO_PATHCONV=1 git cat-file -e "$2:$4" 2>/dev/null || return 1
  want="$(MSYS_NO_PATHCONV=1 git show "$2:$4" 2>/dev/null | exloom_spec_fingerprint)"
  seen="$(_exloom_person_log "$1" "$2" "$3" | sed -n 's/.*"spec":"\([0-9a-f]\{40,64\}\)".*/\1/p')"
  [[ -n "$want" && -n "$seen" ]] && printf '%s\n' "$seen" | grep -qxF "$want"
}

# Writes .claude/reviews/<branch>.md: the human part (Base branch, Lane, Rulings)
# is created once and kept; the block between the report markers is rebuilt
# from receipts on every call, from the working tree so it can be committed.
# Who approved what, from the recorded answers, so a reader of the pull request sees it.
_exloom_approvals_lines() {   # <checklist> <spec> <tip> <worktree 0|1>: read as the gate reads them
  local log v fp at lane
  log="$(_exloom_person_log "$1" "$3" "$4")"; v="$(exloom_verdict_dir "$1")"
  lane="$(exloom_branch_lane "$1" "$3" "$4" "$(MSYS_NO_PATHCONV=1 git show "$3:$1" 2>/dev/null | tr -d '\r')")"
  _exloom_ap_show() { if [[ "$4" == 1 ]]; then cat "$1" 2>/dev/null; else MSYS_NO_PATHCONV=1 git show "$3:$1" 2>/dev/null; fi; }
  _exloom_ap_at() { sed -n 's/.*"at":"\([^"]*\)".*/\1/p' | tail -1; }
  if [[ -n "$2" && "$2" != none && "$2" != *'`'* ]] && [[ -n "$(_exloom_ap_show "$2" "" "$3" "$4")" ]]; then
    fp="$(_exloom_ap_show "$2" "" "$3" "$4" | exloom_spec_fingerprint)"
    at="$(printf '%s\n' "$log" | grep -F "\"spec\":\"$fp\"" | _exloom_ap_at)"
    if [[ -n "$at" ]]; then printf -- '- Spec `%s`: approved by a person at %s\n' "$2" "$at"
    elif _exloom_headless_ok "$lane" && _exloom_ap_show "$v/headless.jsonl" "" "$3" "$4" | grep -qF "\"what\":\"spec\",\"fingerprint\":\"$fp\""; then
      printf -- '- Spec `%s`: headless stand-in (managed settings), not a person\n' "$2"
    else printf -- '- Spec `%s`: not approved as it is now\n' "$2"; fi
  fi
  fp="$(_exloom_ap_show .claude/exloom-test-command "" "$3" "$4" | exloom_spec_fingerprint)"
  if [[ -n "$fp" ]]; then
    at="$(printf '%s\n' "$log" | grep -F "\"key\":\"test-command\",\"answer\":\"$fp\"" | _exloom_ap_at)"
    [[ -n "$at" ]] && printf -- '- Test command: confirmed by a person at %s\n' "$at"
  fi
  if [[ "$4" == 1 ]]; then fp="$(exloom_smoke_fingerprint "$v" 2>/dev/null)"; else fp="$(exloom_smoke_fingerprint "$v" "$3" 2>/dev/null)"; fi
  if [[ -n "$fp" ]]; then
    at="$(printf '%s\n' "$log" | grep -F "\"key\":\"smoke\",\"answer\":\"$fp\"" | _exloom_ap_at)"
    [[ -n "$at" ]] && printf -- '- Smoke result: confirmed by a person at %s\n' "$at"
  fi
  return 0
}
exloom_render_report() {   # exloom_render_report <branch>
  local branch="$1" file human tier drc reasons tip fork vdir spec a line v h m mode models=""
  file=".claude/reviews/${branch}.md"; vdir="$(exloom_verdict_dir "$file")"
  mkdir -p "$(dirname "$file")" || return 1
  if [[ -f "$file" ]]; then
    human="$(tr -d '\r' < "$file" | awk '/^<!-- exloom:report/{skip=1} !skip{print} /^<!-- \/exloom:report -->/{skip=0}')"
  else
    human="$(cat "$EXLOOM_LIB_DIR/../templates/review-checklist.md")"
    human="${human//<branch-name>/$branch}"
  fi
  tip="$(git rev-parse HEAD)" || return 1
  tier="$(exloom_derive_tier "$tip" 2>/dev/null)"; drc=$?
  [[ $drc -eq 2 ]] && tier=0
  reasons="$(exloom_tier_reasons | awk -F'\t' 'NF>=2{printf "- `%s` → %s → %s\n", $1, $2, $3}')"
  fork="$(exloom_fork_point "$tip" 2>/dev/null || true)"
  spec="$(printf '%s\n' "$human" | sed -n 's/^\*\*Spec:\*\*[[:space:]]*//p' | head -1 | tr -d '[:space:]')"
  {
    printf '%s\n' "$human" | sed -e :a -e '/^\n*$/{$d;N;ba' -e '}'
    printf '\n<!-- exloom:report — generated by /exloom from the receipts; edits here are replaced -->\n## Evidence\n\n'
    if [[ $drc -eq 1 ]]; then printf '**Derived tier:** unknown — no base branch; set **Base branch:** above\n'
    else printf '**Derived tier:** %s\n' "$tier"; fi
    [[ -n "$reasons" ]] && printf '%s\n' "$reasons"
    printf 'Reviewed code commit: %s\n\n### Approvals\n\n' "$tip"
    _exloom_approvals_lines "$file" "$spec" HEAD 1
    printf '\n### Criteria\n\n' 
    _exloom_matrix_table "$(grep -F '"result":"PROVED"' "${vdir}/proof.json" 2>/dev/null | tail -1 \
      | sed -n 's/.*"matrix":"\([^"]*\)".*/\1/p')" "$spec"
    printf '\n### Reviewers\n\n| Reviewer | Verdict | Commit | Mode | Model |\n|---|---|---|---|---|\n'
    for a in $(exloom_required_reviewers "${tier:-1}"); do
      line="$(grep -F '"verdict":' "${vdir}/${a}.json" 2>/dev/null | tail -1)"
      if [[ -z "$line" ]]; then printf '| %s | not run | — | — | — |\n' "$a"; continue; fi
      v="$(printf '%s' "$line" | sed -n 's/.*"verdict":"\([A-Z]*\)".*/\1/p')"
      h="$(printf '%s' "$line" | sed -n 's/.*"head":"\([0-9a-f]*\)".*/\1/p')"
      mode="$(printf '%s' "$line" | sed -n 's/.*"mode":"\([a-z]*\)".*/\1/p')"
      m="$(printf '%s' "$line" | sed -n 's/.*"model":"\([^"]*\)".*/\1/p')"
      printf '| %s | %s | %s | %s | %s |\n' "$a" "$v" "${h:0:12}" "${mode:-full}" "${m:-—}"
      [[ -n "$m" && " $models " != *" $m "* ]] && models="${models:+$models }$m"
    done
    printf '\n### Smoke test\n\n'
    line="$(tail -1 "${vdir}/smoke.json" 2>/dev/null)"
    if printf '%s\n' "$human" | grep -q '^## Smoke test'; then printf 'pasted under ## Smoke test\n'
    elif [[ -n "$line" ]]; then
      printf '%s: `%s`, exit %s, at %s (output in smoke.out)\n' \
        "$(printf '%s' "$line" | sed -n 's/.*"method":"\([a-z0-9-]*\)".*/\1/p')" \
        "$(printf '%s' "$line" | sed -n 's/.*"cmd":"\([^"]*\)".*/\1/p')" \
        "$(printf '%s' "$line" | sed -n 's/.*"exit":\([0-9]*\).*/\1/p')" \
        "$(printf '%s' "$line" | sed -n 's/.*"head":"\([0-9a-f]\{12\}\).*/\1/p')"
    else printf 'none recorded\n'; fi
    printf '\n### Findings\n\n'
    for a in l1-reviewer adversarial-reviewer security-auditor; do
      [[ -f "${vdir}/${a}.findings.jsonl" ]] || continue
      printf -- '- %s: %s blocking, %s in the ledger\n' "$a" \
        "$(grep -F '"scope":"IN-SCOPE"' "${vdir}/${a}.findings.jsonl" | grep -vcF '"severity":"LOW"')" \
        "$(grep -cF -e '"severity":"LOW"' -e '"scope":"OUT-OF-SCOPE"' -e '"scope":"PRE-EXISTING"' "${vdir}/${a}.findings.jsonl")"
    done
    printf '\n### Summary\n\n%s\n' "$(exloom_branch_summary "$branch")"
    printf '\n## Provenance\n- AI-assisted: yes\n- Model(s): %s\n- Directed by: %s\n- Base commit: %s\n- Policy fingerprint: %s\n<!-- /exloom:report -->\n' \
      "${models:-not recorded}" "$(git config user.name 2>/dev/null || echo unknown)" "${fork:-unknown}" \
      "$(exloom_policy_fingerprint 2>/dev/null || echo none)"
  } > "${file}.tmp" && mv "${file}.tmp" "$file"
}

# HEAD plus the working copy of .claude/reviews, as an unreferenced commit, so the
# steps can be checked without committing review evidence after each one.
exloom_review_tip() {
  local idx tree tip
  [[ -z "$(git status --porcelain -- ':/.claude/reviews' 2>/dev/null)" ]] && { git rev-parse HEAD; return 0; }
  idx="$(mktemp)" || { git rev-parse HEAD; return 0; }
  # The commit is never referenced, so a missing user identity must not fail it.
  if GIT_INDEX_FILE="$idx" git read-tree HEAD 2>/dev/null \
     && GIT_INDEX_FILE="$idx" git add -A -- ':/.claude/reviews' 2>/dev/null \
     && tree="$(GIT_INDEX_FILE="$idx" git write-tree 2>/dev/null)" \
     && tip="$(GIT_AUTHOR_NAME=exloom GIT_AUTHOR_EMAIL=exloom@localhost GIT_COMMITTER_NAME=exloom GIT_COMMITTER_EMAIL=exloom@localhost \
               git -c commit.gpgsign=false commit-tree "$tree" -p HEAD -m "exloom: uncommitted review evidence" 2>/dev/null)"; then
    printf '%s\n' "$tip"
  else
    echo "exloom: could not read the uncommitted review evidence; commit .claude/reviews to continue" >&2
    git rev-parse HEAD
  fi
  rm -f "$idx"
}

# Setup files, the spec, the plan and a removed document they replaced are not the
# work, so a branch holding only them has not started.
_exloom_no_code_yet() {   # _exloom_no_code_yet <spec> <plan>
  local fork
  fork="$(exloom_fork_point HEAD 2>/dev/null || true)"
  [[ -z "$fork" || -z "$(git diff --name-status "$fork" HEAD -- . ':(exclude).claude' ':(exclude).gitignore' \
       ":(exclude)$1" ${2:+":(exclude)$2"} 2>/dev/null | awk -F'\t' '!($1 == "D" && $2 ~ /\.md$/)')" ]]
}

# The one next step for /exloom: setup, branch, init, commit, report, review,
# fix, rulings, proof, push, or blocked (read the full message).
exloom_next_step() {   # exloom_next_step <branch>
  local branch="$1" cl=".claude/reviews/$1.md" out lane spec plan fork progress
  exloom_is_protected_branch "$branch" && { echo branch; return 0; }
  exloom_sync_receipts "$branch"
  [[ -f "$cl" ]] || { echo init; return 0; }
  git cat-file -e "HEAD:$cl" 2>/dev/null || { echo commit; return 0; }
  exloom_work_is_dirty && { echo commit-work; return 0; }
  lane="$(exloom_branch_lane "$cl" HEAD 1 "$(tr -d '\r' < "$cl")")"
  spec="$(sed -n 's/^\*\*Spec:\*\*[[:space:]]*//p' "$cl" | head -1 | tr -d '\r[:space:]')"
  plan="$(sed -n 's/^\*\*Plan:\*\*[[:space:]]*//p' "$cl" | head -1 | tr -d '\r[:space:]')"
  # A bug fix has no spec to write: the behaviour was already agreed, and the
  # only artefact that proves anything is the failing test. A change to existing
  # code states itself in a change note standing where the spec would, and may
  # record `Plan: none` in place of a plan.
  local wtype
  wtype="$(exloom_work_type "$cl" HEAD 1)"
  if [[ "$lane" != "sprint" && "$wtype" != "bug fix" ]]; then
    [[ -n "$spec" && "$spec" != "none" && -f "$spec" ]] || { echo spec; return 0; }
    # A spec brought from elsewhere gets the same read as one written here.
    if ! tr -d '\r' < "$cl" | grep -qE '^## Spec review[[:space:]]*$' && _exloom_no_code_yet "$spec" "$plan"; then
      echo spec-review; return 0
    fi
    # A person approves what gets built; an agent with no one to ask stops here.
    if _exloom_needs_spec_approval "$lane" "$wtype" && ! _exloom_spec_approved_on_disk "$cl" "$spec" && ! _exloom_headless_ok "$lane"; then
      echo spec-approval; return 0
    fi
    exloom_test_command_unconfirmed "$cl" HEAD 1 disk && ! _exloom_headless_ok "$lane" && { echo spec-approval; return 0; }
    if [[ "$wtype" != "change to existing code" || "$plan" != "none" ]]; then
      [[ -n "$plan" && "$plan" != "none" && -f "$plan" ]] || { echo plan; return 0; }
    fi
  fi
  exloom_test_command_unconfirmed "$cl" HEAD 1 disk && ! _exloom_headless_ok "$lane" && { echo spec-approval; return 0; }
  progress="$(exloom_task_progress "$branch")"
  [[ -n "$progress" && "${progress%/*}" != "${progress#*/}" ]] && { echo build; return 0; }
  fork="$(exloom_fork_point HEAD 2>/dev/null || true)"
  [[ -n "$fork" && -z "$(git diff --name-only "$fork" HEAD -- . ':(exclude).claude/reviews' \
       ${spec:+":(exclude)$spec"} ${plan:+":(exclude)$plan"} 2>/dev/null)" ]] && { echo build; return 0; }
  out="$(EXLOOM_VERBOSE=1 exloom_validate_checklist "$cl" "$(exloom_review_tip)" 0 check 2>&1 >/dev/null)" && { echo push; return 0; }
  case "$out" in
    *"review is stale"*|*"records no valid 'Reviewed code commit:'"*) echo report ;;
    *"Review has run"*|*"Remedy choices"*|*"Re-find"*|*"still open after a verify"*|*"needs the user's ruling"*) echo rulings ;;
    *"did NOT approve"*) echo fix ;;
    *"Never dispatched"*|*"has since changed"*|*"never reached exloom"*) echo review ;;
    *"Signed provenance is required"*) echo push ;;
    *"smoke test"*) echo smoke ;;
    *"proof"*|*"Proof"*) echo proof ;;
    *) echo blocked ;;
  esac
}

# Plan tasks whose latest task review approved, out of the plan's `### Task <n>`
# headings; the plan is named by `**Plan:**` in the checklist. Empty without one.
exloom_task_progress() {   # exloom_task_progress <branch>
  local cl=".claude/reviews/$1.md" plan total done
  plan="$(sed -n 's/^\*\*Plan:\*\*[[:space:]]*//p' "$cl" 2>/dev/null | head -1 | tr -d '\r[:space:]')"
  [[ -n "$plan" && -f "$plan" ]] || return 0
  total="$(grep -cE '^### Task [0-9]' "$plan")"
  done="$(grep -F '"verdict":' "$(exloom_verdict_dir "$cl").tasks.json" 2>/dev/null; \
          grep -F '"verdict":' "$(exloom_verdict_dir "$cl")/l1-reviewer.tasks.json" 2>/dev/null)"
  done="$(printf '%s\n' "$done" | awk -F'"task":"' 'NF>1{split($2,a,"\""); v=($0 ~ /"verdict":"APPROVED"/); last[a[1]]=v} END{n=0; for(t in last) n+=last[t]; print n}')"
  printf '%s/%s' "$done" "$total"
}

# One line for the end of a branch: review time, rounds, criteria proved, rulings.
exloom_branch_summary() {   # exloom_branch_summary <branch> [end-time]
  local cl=".claude/reviews/$1.md" vdir start end secs=0 m w wait dur rounds proved total crit rulings spec refs existing matrix kept
  vdir="$(exloom_verdict_dir "$cl")"
  start="$( { git log --diff-filter=A --format=%cI -- "$cl" 2>/dev/null | tail -1
             cat "$vdir"/dispatches.jsonl "$vdir"/*.json 2>/dev/null | sed -n 's/.*"at":"\([0-9T:Z-]*\)".*/\1/p'; } \
           | while IFS= read -r t; do [[ -n "$t" ]] && date -u -d "$t" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null; done | sort | head -1)"
  end="${2:-$(date -u +%Y-%m-%dT%H:%M:%SZ)}"
  dur="time not recorded"
  if [[ -n "$start" ]] && secs=$(( $(date -u -d "$end" +%s 2>/dev/null) - $(date -u -d "$start" +%s 2>/dev/null) )) 2>/dev/null && [[ $secs -ge 0 ]]; then
    m=$(( secs / 60 ))
    if [[ $m -lt 60 ]]; then dur="${m} min"; else dur="$(( m / 60 )) h $(( m % 60 )) min"; fi
  fi
  wait="$(sed -n 's/.*"asked":"\([0-9T:Z-]*\)".*"at":"\([0-9T:Z-]*\)".*/\1 \2/p' "$vdir/person-input.jsonl" 2>/dev/null \
    | while read -r a z; do echo $(( $(date -u -d "$z" +%s 2>/dev/null || echo 0) - $(date -u -d "$a" +%s 2>/dev/null || echo 0) )); done \
    | awk '$1>0 {s+=$1} END {print s+0}')"
  if [[ "$dur" != "time not recorded" && "$wait" -gt 0 && "$wait" -le "$secs" ]]; then
    m=$(( (secs - wait) / 60 )); w=$(( wait / 60 ))
    dur="$dur ($(if [[ $m -lt 60 ]]; then echo "${m} min"; else echo "$(( m / 60 )) h $(( m % 60 )) min"; fi) working, $(if [[ $w -lt 60 ]]; then echo "${w} min"; else echo "$(( w / 60 )) h $(( w % 60 )) min"; fi) waiting for a person)"
  fi
  rounds="$(exloom_round_count "$cl" HEAD)"
  spec="$(sed -n 's/^\*\*Spec:\*\*[[:space:]]*//p' "$cl" 2>/dev/null | head -1 | tr -d '\r[:space:]')"
  crit="no spec"
  if [[ -n "$spec" && "$spec" != "none" && ! -f "$spec" ]]; then
    crit="spec ${spec} not found"
  elif [[ -n "$spec" && "$spec" != "none" ]]; then
    existing="$(exloom_spec_existing "$spec")"
    refs="$(exloom_spec_criteria "$spec" | grep -vxF -f <(printf '%s\n' "${existing:-//none//}"))"
    total="$(printf '%s' "$refs" | grep -c .)"
    matrix="$(grep -F '"result":"PROVED"' "$vdir/proof.json" 2>/dev/null | tail -1 | sed -n 's/.*"matrix":"\([^"]*\)".*/\1/p' | tr ';' '\n')"
    proved="$(printf '%s\n' "$matrix" | grep '=yes$' | cut -d= -f1 | sort -u | grep -cxF -f <(printf '%s\n' "${refs:-//none//}"))"
    if [[ "$total" -gt 0 ]]; then crit="${proved}/${total} criteria proved"
    elif [[ -z "$existing" ]]; then crit="no countable criteria (needs an F-nnn spec with R-n/AC-n lines)"
    else crit="no new criteria"; fi
    if [[ -n "$existing" ]]; then
      kept="$(printf '%s\n' "$matrix" | cut -d= -f1 | sort -u | grep -cxF -f <(printf '%s\n' "$existing"))"
      crit="${crit} · ${kept}/$(printf '%s\n' "$existing" | grep -c .) existing kept"
    fi
  fi
  rulings="$(tr -d '\r' 2>/dev/null < "$cl" | awk '/^## Rulings[[:space:]]*$/{f=1; next} /^## /{f=0} f && /^- /' | grep -c .)"
  printf '%s · %s review round%s · %s · %s ruling%s\n' "$dur" "$rounds" "$([[ $rounds -eq 1 ]] || echo s)" \
    "$crit" "$rulings" "$([[ $rulings -eq 1 ]] || echo s)"
}

# One line: Tier · task · round · proof · rulings · next step.
exloom_status_line() {   # exloom_status_line <branch>
  local branch="$1" cl=".claude/reviews/$1.md" tier proof="✗" rulings next tasks rtip
  tier="$(exloom_derive_tier HEAD 2>/dev/null)"
  case $? in 1) tier="?" ;; 2) tier=0 ;; esac
  rtip="$(exloom_review_tip 2>/dev/null)"
  exloom_check_proof "$cl" "$rtip" "$(git rev-parse HEAD)" status "${tier//\?/1}" >/dev/null 2>&1 && proof="✓"
  rulings="$(exloom_rulings "$cl" "$rtip" | grep -c .)"
  next="$(exloom_next_step "$branch")"
  tasks="$(exloom_task_progress "$branch")"
  printf 'Tier %s%s · round %s/%s · proof %s · %s rulings · next: %s\n' \
    "$tier" "${tasks:+ · task $tasks}" "$(exloom_round_count "$cl" HEAD)" "$(exloom_max_rounds)" "$proof" "$rulings" "$next"
}

# Smoke evidence for a generated report. A CLI or API change at Tier 1-2 may use
# an agent-run receipt from record-smoke.sh. A UI change below Tier 3 needs an
# e2e or browser receipt, or a result pasted under '## Smoke test'. Tier 3 needs
# it pasted, except that an e2e or browser receipt still covers a UI change.
exloom_check_smoke() {   # exloom_check_smoke <checklist> <tip> <reviewed-sha> <action> <tier>
  local cl="$1" tip="$2" reviewed="$3" action="$4" tier="$5" content pasted fork ui=0 line sha
  [[ "$tier" -ge 1 ]] 2>/dev/null || return 0
  content="$(MSYS_NO_PATHCONV=1 git show "${tip}:${cl}" 2>/dev/null | tr -d '\r' \
    | awk '/^<!-- exloom:report/{skip=1} !skip{print} /^<!-- \/exloom:report -->/{skip=0}')"
  pasted="$(printf '%s\n' "$content" | awk '/^## Smoke test/{f=1; next} /^## /{f=0} f' \
    | grep -vE '^[[:space:]]*$|^[[:space:]]*none[[:space:].]*$|<[^>]+>')"
  fork="$(exloom_fork_point "$reviewed" 2>/dev/null || true)"
  [[ -n "$fork" ]] && git diff --name-only "$fork" "$reviewed" -- . ':(exclude).claude' 2>/dev/null \
    | grep -Eq '\.(html?|css|scss|sass|less|tsx|jsx|vue|svelte)$|\.component\.ts$|(^|/)(templates|views|pages|components)/' && ui=1
  [[ -n "$pasted" ]] && return 0
  if printf '%s\n' "$content" | exloom_smoke_waived; then
    echo "exloom: smoke test waived on this branch (audit):" >&2
    printf '%s\n' "$content" | grep -E '^[[:space:]]*-[[:space:]]*Smoke test waived:' | sed 's/^[[:space:]]*/  /' >&2
    return 0
  fi
  line="$(MSYS_NO_PATHCONV=1 git show "${tip}:$(exloom_verdict_dir "$cl")/smoke.json" 2>/dev/null | tail -1)"
  sha="$(printf '%s' "$line" | sed -n 's/.*"head":"\([0-9a-f]\{40\}\)".*/\1/p')"
  local own covered=0
  if [[ "$line" == *'"exit":0,'* && -n "$sha" ]] && git cat-file -e "${sha}^{commit}" 2>/dev/null \
     && own="$(exloom_own_base "$sha" "$reviewed")" \
     && { [[ -z "$(git diff --name-only "$own" "$reviewed" -- . ':(exclude).claude' 2>/dev/null)" ]] \
          || ! exloom_diff_is_behavioural "$own" "$reviewed"; }; then
    covered=1
  fi
  if [[ "$tier" -ge 3 ]]; then
    [[ $ui -eq 1 && $covered -eq 1 && "$line" =~ \"method\":\"(e2e|browser)\" ]] && return 0
    local sfp; sfp="$(exloom_smoke_fingerprint "$(exloom_verdict_dir "$cl")" "$tip")"
    if [[ $covered -eq 1 && -n "$sfp" ]]; then
      _exloom_person_log "$cl" "$tip" 0 | grep -qF "\"key\":\"smoke\",\"answer\":\"$sfp\"" && return 0
      _exloom_headless_ok "$(exloom_branch_lane "$cl" "$tip" 0 "$content")" \
        && _exloom_headless_record "$cl" "$tip" smoke "$sfp" && return 0
    fi
    _exloom_block "$action" "This Tier 3 change needs a person to confirm its smoke test.
Run /exloom: its smoke step runs the check with record-smoke.sh, shows you the command and its output, and asks
\"Smoke result for branch <branch> shows the expected result?\". A pasted result under '## Smoke test' in ${cl},
or for a UI change a passing end-to-end or browser check, also covers it."
    return 2
  fi
  if [[ $ui -eq 1 ]]; then
    [[ $covered -eq 1 && "$line" =~ \"method\":\"(e2e|browser)\" ]] && return 0
    _exloom_block "$action" "This change changes UI, so its smoke test is an end-to-end test or a pasted result.
Run /exloom: its smoke step runs the project's end-to-end test of the user action with record-smoke.sh --method e2e,
performs the action in a browser tool and records what it saw, or asks you to paste what you saw under
'## Smoke test' in ${cl}. A plain agent-run receipt does not cover it."
    return 2
  fi
  [[ $covered -eq 1 ]] && return 0
  _exloom_block "$action" "No passing smoke test covers this commit.
Run /exloom: for a CLI or API change its smoke step runs the check with record-smoke.sh;
otherwise paste what you saw under '## Smoke test' in ${cl}."
  return 2
}

# ---------- proof-of-testedness receipt ----------
# exloom_check_proof <checklist> <tip> <reviewed-sha> <action>
# Returns 0 when a PROVED receipt covers the reviewed commit; prints a BLOCK
# message and returns 2 otherwise. Fails OPEN only on genuine git errors, never
# on a missing or failing proof — a gate that waves through "the check did not
# run" is the failure this whole mechanism exists to prevent.
exloom_check_proof() {
  local checklist="$1" tip="$2" reviewed="$3" action="$4" tier="${5:-1}"
  local vdir file content sha ok=0 seen_notproved=0 seen_cmdswap=0 seen_notapplicable=0 seen_nnb_blocked=0 seen_refactor_blocked=0 seen_other=""

  # On whenever the gate is on. A repo whose suite needs untracked local state
  # opts out with a COMMITTED .claude/exloom-proof.disabled.
  if [[ -f ".claude/exloom-proof.disabled" ]] \
     && git ls-files --error-unmatch ".claude/exloom-proof.disabled" >/dev/null 2>&1; then
    return 0
  fi

  vdir="$(exloom_verdict_dir "$checklist")"
  file="${vdir}/proof.json"
  content="$(MSYS_NO_PATHCONV=1 git show "${tip}:${file}" 2>/dev/null || true)"

  if [[ -n "$content" ]]; then
    while IFS= read -r line || [[ -n "$line" ]]; do
      [[ -z "$line" ]] && continue
      sha="$(printf '%s' "$line" | sed -n 's/.*"head"[[:space:]]*:[[:space:]]*"\([0-9a-f]\{7,40\}\)".*/\1/p')"
      [[ -n "$sha" ]] || continue
      git rev-parse --verify "${sha}^{commit}" >/dev/null 2>&1 || continue
      # Same coverage rule as a reviewer receipt: it counts when no code differs
      # between the proved commit and the one being shipped.
      local own
      own="$(exloom_own_base "$sha" "$reviewed")"
      if [[ -n "$(git diff --name-only "$own" "$reviewed" -- . ':(exclude).claude/reviews' 2>/dev/null)" ]]; then
        exloom_diff_is_behavioural "$own" "$reviewed" && continue
      fi
      # The receipt records the hash of the pinned test command, and comparing it
      # here is what binds the proof to the command that was actually run.
      # Without this comparison a repo could prove with a real suite, then change
      # .claude/exloom-test-command to `true`, and the receipt would stay valid.
      local rec_hash cur_hash="none"
      rec_hash="$(printf '%s' "$line" | sed -n 's/.*"cmd_hash"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')"
      if [[ -n "$rec_hash" && "$rec_hash" != "none" ]]; then
        cur_hash="$(MSYS_NO_PATHCONV=1 git rev-parse "${reviewed}:.claude/exloom-test-command" 2>/dev/null || echo none)"
        if [[ "$cur_hash" != "$rec_hash" ]]; then
          seen_cmdswap=1
          continue
        fi
      fi
      case "$line" in
        *'"result":"PROVED"'*)     ok=1; break ;;
        # An additive change cannot satisfy the three-run proof: its tests do not
        # compile at base. Mutation asks the same question without needing the
        # code to be absent.
        *'"result":"PROVED_BY_MUTATION"'*) ok=1; break ;;
        # The tests could not compile without the change, so the question could
        # not be asked. That is a property of additive code, not a weak test, and
        # it must not read as the same failure. Accepted and reported, because
        # the alternative was a bypass - which lets the same push through while
        # recording less about why.
        *'"result":"NO_NEW_BEHAVIOUR"'*)
          if [[ "$tier" -le 1 ]] || MSYS_NO_PATHCONV=1 git show "${tip}:${checklist}" 2>/dev/null \
               | grep -qE '^-?[[:space:]]*Proof:[^—]*—[[:space:]]*[^[:space:]]'; then ok=1; break
          else seen_nnb_blocked=1; fi ;;
        *'"result":"NOT_APPLICABLE"'*) ok=1; seen_notapplicable=1 ;;
        *'"result":"NOT_TESTABLE"'*) ok=1; seen_other="NOT_TESTABLE - every changed file is a style, asset, lockfile, manifest or config file" ;;
        *'"result":"TESTS_ONLY"'*) ok=1; seen_other="TESTS_ONLY - only tests changed" ;;
        *'"result":"NO_TEST_CHANGED"'*)
          if MSYS_NO_PATHCONV=1 git show "${tip}:${checklist}" 2>/dev/null | tr -d '\r'                | grep -qE '^-?[[:space:]]*Proof:[[:space:]]*refactor[[:space:]]*(—|–|-)[[:space:]]*[^[:space:]]'; then
            ok=1; seen_other="NO_TEST_CHANGED - passed as a refactor on the user's ruling"
          else seen_refactor_blocked=1; fi ;;
        *'"result":"NOT_PROVED"'*) seen_notproved=1 ;;
      esac
    done < <(printf '%s\n' "$content")
  fi

  if [[ $ok -eq 1 ]]; then
    # Stated every time, because the whole value of accepting this result is that
    # the reader knows which of the three they got. A silent pass would make the
    # weakest evidence look like the strongest.
    if [[ $seen_notapplicable -eq 1 ]]; then
      echo "exloom: proof recorded NOT_APPLICABLE - the tests do not compile without the change, so it could not be run. The receipt says so; it is the weakest of the three results." >&2
    fi
    [[ -n "$seen_other" ]] && echo "exloom: proof recorded ${seen_other}." >&2
    return 0
  fi

  local detail
  if [[ $seen_refactor_blocked -eq 1 ]]; then
    detail="The proof recorded NO_TEST_CHANGED: no test changed, and the suite passes at
the tip. That passes as a refactor, which needs the user's ruling. Ask them
whether this is a refactor; if it is, record their reason under '## Rulings' in
${checklist}:
  - Proof: refactor — <their reason>
If it is not, add a test that fails without the change and re-run the proof."
  elif [[ ${seen_nnb_blocked:-0} -eq 1 ]]; then
    detail="The proof recorded NO_NEW_BEHAVIOUR: no test changed and the diff only removes
code. At Tier ${tier} that also needs the user's ruling in ${checklist}, e.g.
  - Proof: deletion only — <their reason>
Ask them; do not write it for them."
  elif [[ $seen_cmdswap -eq 1 ]]; then
    detail="A proof receipt covers this commit, but .claude/exloom-test-command has changed
since it was written, so the receipt proves a command that is no longer the one
this repo runs. Re-run the proof against the current command:

    bash \"$EXLOOM_LIB_DIR/../scripts/prove-change-is-tested.sh\""
  elif [[ $seen_notproved -eq 1 ]]; then
    detail="The proof ran on this code and came back NOT_PROVED: with your source change
removed and your tests kept, the tests still PASS. They do not notice the change.

What clears it:
  1. strengthen the assertions until a test fails without the change;
  2. make the runner actually run them (not cached, UP-TO-DATE or filtered);
  3. for purely additive code, commit a mutation command in
     .claude/exloom-mutation-command and re-run the proof."
  else
    detail="No proof receipt covers this commit (${vdir}/proof.json).

Run it; /exloom commits the receipt at the push step:

    bash \"$EXLOOM_LIB_DIR/../scripts/prove-change-is-tested.sh\"

It removes your source change in a throwaway worktree, keeps your tests, and runs
them. Your working tree is never touched. The receipt is written by that script
alone and cannot be written by hand."
  fi

  _exloom_block "$action" "${detail}

This check exists because these defects are otherwise found by a human, a round
or two later: an assertion satisfied by any string, a write-path test with no
read-path test, a build that reported success without running the suite."
  return 2
}

# ---------- shared checklist validator ----------
# exloom_validate_checklist <checklist-path> <tip-ref> <worktree:0|1> <action>
#   checklist-path : .claude/reviews/<branch>.md (relative to repo root)
#   tip-ref        : the commit representing the code being shipped (HEAD for the
#                    current branch; refs/heads/<b> when validating another branch)
#   worktree       : 1 = read the checklist from the working tree and additionally
#                    verify it is committed & clean; 0 = read it from tip-ref (its
#                    committed state is implied)
#   action         : human phrase for messages ("push / open a PR", "claim done")
# Prints a BLOCK message to stderr and returns 2 on any failure; returns 0 when
# the checklist is complete and bound to tip-ref. Logs any recorded escape hatches.
# Receipts only grow: each committed version of a .json/.jsonl receipt on the branch is a prefix of the tip's.
_exloom_receipts_rewound() {   # <checklist> <tip>; prints the first receipt cut back or removed
  local v fk f c tipf; v="$(exloom_verdict_dir "$1")"; fk="$(exloom_fork_point "$2" 2>/dev/null)"
  tipf="$(mktemp)" || return 1
  [[ -n "$fk" ]] && for f in $(git log -m --full-history --format= --name-only "$fk..$2" -- "$v" 2>/dev/null | sort -u); do
    _exloom_rewritable_receipt "$f" && continue
    MSYS_NO_PATHCONV=1 git show "$2:$f" > "$tipf" 2>/dev/null || { rm -f "$tipf"; printf '%s' "$f"; return 0; }
    for c in "$fk" $(git rev-list --full-history "$fk..$2" -- "$f"); do
      MSYS_NO_PATHCONV=1 git show "$c:$f" > "$tipf.c" 2>/dev/null || : > "$tipf.c"
      _exloom_is_prefix "$tipf.c" "$tipf" || { rm -f "$tipf" "$tipf.c"; printf '%s' "$f"; return 0; }
    done
    rm -f "$tipf.c"
  done
  # History can be rewritten, the mirror cannot: every mirrored receipt must still be in the tip's.
  local s b; b="${v#.claude/reviews/}"; s="$(exloom_receipt_mirror "${b%.verdicts}")"
  if [[ -d "$s" && ! -L "$s" ]]; then
    for f in $(ls -A "$s" 2>/dev/null); do
      _exloom_rewritable_receipt "$f" && continue
      [[ -f "$s/$f" && ! -L "$s/$f" ]] || continue
      MSYS_NO_PATHCONV=1 git show "$2:$v/$f" > "$tipf" 2>/dev/null || : > "$tipf"
      _exloom_is_prefix "$s/$f" "$tipf" || { rm -f "$tipf"; printf '%s' "$v/$f"; return 0; }
    done
  fi
  rm -f "$tipf"; return 1
}

exloom_validate_checklist() {
  local checklist="$1" tip="$2" worktree="$3" action="$4"
  local content

  # FAIL CLOSED on a policy that cannot be read. Falling back to the built-in
  # rules is the worst available outcome: an author writes a Tier 3 rule for
  # their identity module, a typo means it never loads, the built-ins score the
  # change Tier 1, and everyone believes a rule is in force that never ran.
  # Three outcomes only — valid: enforce; absent: built-ins; invalid: stop.
  if ! exloom_policy_load 2>/dev/null; then
    _exloom_block "$action" "$(exloom_policy_error)"
    return 2
  fi

  if [[ "$worktree" == "1" ]]; then
    [[ -f "$checklist" ]] || { _exloom_block "$action" "Branch has no review checklist at $checklist.
The review gate has not run. Run /exloom, then retry."; return 2; }
    content="$(cat "$checklist" 2>/dev/null)"
  else
    # MSYS_NO_PATHCONV: Git Bash on Windows otherwise mangles the `ref:path`
    # argument (colon -> ';', '/' -> '\'), breaking the read. Harmless elsewhere.
    content="$(MSYS_NO_PATHCONV=1 git show "$tip:$checklist" 2>/dev/null || true)"
    [[ -n "$content" ]] || { _exloom_block "$action" "The branch you are pushing has no committed review checklist ($checklist).
Check out that branch and run /exloom."; return 2; }
  fi

  # A generated report declares no tier; the diff's derived tier is the tier.
  local tier is_report=0
  printf '%s\n' "$content" | grep -q '^<!-- exloom:report' && is_report=1
  tier="$(printf '%s\n' "$content" | grep -E '^\*\*Tier:\*\*' | head -1 | sed -E 's/.*Tier:\*\*[[:space:]]*([0-9]).*/\1/')"
  if [[ $is_report -eq 1 && -z "$tier" ]]; then
    tier="$(exloom_derive_tier "$tip" 2>/dev/null)"
    case $? in
      1) _exloom_block "$action" "exloom cannot find the branch this one forked from, so it cannot derive the tier.
Add the base to ${checklist}, e.g. '**Base branch:** origin/production', and commit it."
         return 2 ;;
      2) tier=0 ;;
    esac
  fi
  if [[ ! "$tier" =~ ^[0-3]$ ]] || printf '%s\n' "$content" | grep -qE '^\*\*Tier:\*\*.*\|'; then
    # An unsubstituted template tier ([0 | 1 | 2 | 3]) or a missing tier.
    if printf '%s\n' "$content" | grep -qE '^\*\*Tier:\*\*.*\|'; then
      _exloom_block "$action" "$checklist does not declare a tier — the template placeholder is unfilled. Set Tier: 0/1/2/3."
      return 2
    fi
    if [[ ! "$tier" =~ ^[0-3]$ ]]; then
      _exloom_block "$action" "$checklist does not declare a valid tier (Tier: 0, 1, 2, or 3). Run /exloom."
      return 2
    fi
  fi

  # Which lane is this branch on? The checklist decides; the repo file is only a
  # default, because the lane is a property of the WORK, not of the repository.
  local lane eff_tier
  lane="$(exloom_branch_lane "$checklist" "$tip" "$worktree" "$content")"

  # Sprint is not available at Tier 3. Migrations, auth, tenancy, secrets and
  # crypto are exactly the stakes that earn rigour, and the tier is derived from
  # the diff rather than declared — so this cannot be talked around by calling a
  # migration a weekend spike. "Rigour earned by stakes" has to cut both ways or
  # it is just a bypass with a nicer name.
  if [[ "$lane" == "sprint" && "$tier" -ge 3 ]]; then
    _exloom_block "$action" "$checklist declares the Sprint lane at Tier ${tier}.

Sprint exists so a small change does not need a spec, a plan and three reviewers.
Tier 3 means this diff touches migrations, auth, tenancy, secrets or crypto —
the stakes that earn the full flow. There is no Sprint lane at Tier 3.

Set **Lane:** standard (or certified) and run the gates the tier requires."
    return 2
  fi

  # Sprint caps the CEREMONY at Tier 1 while the recorded tier stays honest for
  # the record: L1 and the smoke test, not adversarial or cross-layer. The
  # security surface is passed separately and still applies — a bumped dependency
  # gets a security auditor in every lane.
  eff_tier="$(exloom_effective_tier "$tier" "$lane")"

  # Certified has no escape hatches. Checked before the signing check so a fixable
  # content problem is reported ahead of an environment one. A recorded round-cap
  # answer is exempt — it is a decision, not a skipped step.
  if [[ "$lane" == "certified" ]]; then
    local c_eh c_used
    c_eh="$(printf '%s\n' "$content" | awk '/^## Escape hatches used/{f=1;next} /^## /{f=0} f')"
    if ! printf '%s\n' "$c_eh" | grep -q '^\- \[x\] None'; then
      c_used="$(printf '%s\n' "$c_eh" | grep -E '^[[:space:]]*-[[:space:]]' \
        | grep -vi 'None (default)' | grep -vi 'Skipped steps with written justification' \
        | grep -v '<step name>' \
        | grep -viE 'user approved at round cap|shipped at round cap' || true)"
      if [[ -n "$(printf '%s' "$c_used" | tr -d '[:space:]')" ]]; then
        _exloom_block "$action" "This branch is on the Certified lane, which has no escape hatches. Recorded:
$(printf '%s\n' "$c_used" | sed 's/^[[:space:]]*/  /')

Either do the step, or move the branch to the Standard lane (**Lane:** standard)
and ship with the skip on the record. Certified means a reader never has to take
a skip on trust, so it cannot also be the lane that permits them."
        return 2
      fi
    fi
  fi

  # What gets built is a person's call: a new feature's spec needs their Approve, recorded by record-person-input.sh.
  local sa_wtype sa_spec
  if [[ -z "$(exloom_fork_point "$tip" 2>/dev/null)" ]]; then
    _exloom_block "$action" "exloom cannot find the branch this one forked from, so it cannot tell which recorded answers belong to it.
Add the base to ${checklist}, e.g. '**Base branch:** origin/production', and commit it."
    return 2
  fi
  sa_wtype="$(exloom_work_type "$checklist" "$tip" "$worktree")"
  local rw; rw="$(_exloom_receipts_rewound "$checklist" "$tip")" && {
    _exloom_block "$action" "Review evidence is missing from the commit: ${rw}.
Either it is not committed yet (run /exloom, which commits it), or a commit cut it back or removed it.
Receipts and recorded answers only grow."
    return 2; }
  sa_spec="$(printf '%s\n' "$content" | sed -n 's/^\*\*Spec:\*\*[[:space:]]*//p' | head -1 | tr -d '[:space:]')"
  if _exloom_needs_spec_approval "$lane" "$sa_wtype"; then
    if [[ -z "$sa_spec" || "$sa_spec" == "none" ]]; then
      _exloom_block "$action" "Work type '${sa_wtype}' needs a spec a person approved, and **Spec:** names none.
A person sets the work type by answering /exloom's \"Work type for branch <branch>?\"; unanswered counts as a new feature."
      return 2
    elif ! _exloom_person_spoke_after "$checklist" "$tip" "$worktree" "$sa_spec" \
      && ! { _exloom_headless_ok "$lane" && _exloom_headless_record "$checklist" "$tip" spec \
             "$(MSYS_NO_PATHCONV=1 git show "$tip:$sa_spec" 2>/dev/null | exloom_spec_fingerprint)"; }; then
      _exloom_block "$action" "No person approved ${sa_spec} as it is now.
Run /exloom in an interactive session: it asks \"Approve spec ${sa_spec}?\" and the person's Approve is recorded.
A headless or SDK session cannot approve a spec. With EXLOOM_HEADLESS_APPROVE "1" in managed settings,
commit $(exloom_verdict_dir "$checklist")/headless.jsonl, which records the stand-in, and push again."
      return 2
    fi
  fi
  if [[ $is_report -eq 1 ]] && { [[ "$(printf '%s\n' "$content" | grep -c '^### Approvals')" != 1 ]] \
       || [[ "$(printf '%s\n' "$content" | awk '/^### Approvals/{f=1; next} /^### Criteria$/{f=0} f && NF')" \
             != "$(_exloom_approvals_lines "$checklist" "$sa_spec" "$tip" 0)" ]]; }; then
    _exloom_block "$action" "The Approvals section of ${checklist} does not match the recorded answers.
It is generated: run exloom_render_report and commit the checklist; never edit that section."
    return 2
  fi
  if exloom_test_command_unconfirmed "$checklist" "$tip" "$worktree" \
     && ! { _exloom_headless_ok "$lane" && _exloom_headless_record "$checklist" "$tip" test-command \
            "$(MSYS_NO_PATHCONV=1 git show "$tip:.claude/exloom-test-command" | exloom_spec_fingerprint)"; }; then
    _exloom_block "$action" "No person confirmed .claude/exloom-test-command, first pinned on this branch, as it is now.
Run /exloom in an interactive session: it asks \"Pin test command \`<command>\` for branch <branch>?\" and the person's Yes is recorded."
    return 2
  fi

  # Final verdict signed. A generated report has no ticks: its receipts are checked below.
  if [[ $is_report -eq 0 ]] && { ! printf '%s\n' "$content" | grep -q '^\- \[x\] All required gates passed for' \
     || ! printf '%s\n' "$content" | grep -q '^\- \[x\] Checklist committed' \
     || ! printf '%s\n' "$content" | grep -q '^\- \[x\] Ready to ship'; }; then
    _exloom_block "$action" "$checklist is not marked complete (Final verdict has unticked boxes).
Run /exloom — it names each tier-required section still missing."
    return 2
  fi

  # Placeholder scan, scoped to the sections that apply to the tier.
  local placeholder_re drop scan
  placeholder_re='<(paste output / screenshot link|exact command|exact steps|expected-result|Claude-session-or-human-reviewer|who-attests|path to committed runbook\.md|test id or path[^>]*|paste|list[^>]*|file:line — problem[^>]*|category \+ file:line[^>]*|N files changed[^>]*|Critical / Important / Minor[^>]*|reviewed-sha|ai-assisted|model-id|directed-by|base-sha|attested-date|severity \+ category \+ file:line[^>]*|fixed / deferred with reason per finding|one sentence why|secrets / dep-audit / static[^>]*|which hostile question[^>]*|step name|exact command, or "detected"|PROVED / NOT_PROVED|what is missing[^>]*|rows rewritten[^>]*|the mechanism, e\.g\.[^>]*|one line per rule[^>]*|policy-fingerprint)>'
  drop=''
  if   [[ "$eff_tier" -lt 1 ]]; then drop='^## (Smoke test|Cross-layer|Adversarial|Security review|Runbook|What a revert will not undo)'
  elif [[ "$eff_tier" -lt 2 ]]; then drop='^## (Cross-layer|Adversarial|Security review|Runbook|What a revert will not undo)'
  elif [[ "$eff_tier" -lt 3 ]]; then drop='^## (Security review|Runbook|What a revert will not undo)'
  fi
  # HTML comments are guidance, not evidence. The template uses them to show what
  # a filled-in line looks like, which necessarily quotes the placeholder tokens,
  # so scanning them would let the template's own instructions block the push.
  scan="$(printf '%s\n' "$content" \
    | awk '/<!--/{inc=1} !inc{print} /-->/{inc=0}' \
    | awk -v drop="$drop" '/^## /{skip=(drop!="" && $0 ~ drop)?1:0} !skip{print}')"
  if [[ $is_report -eq 0 ]] && { printf '%s' "$scan" | grep -Eq "$placeholder_re" || printf '%s' "$scan" | grep -qE '^Date:[[:space:]]*YYYY-MM-DD[[:space:]]*$'; }; then
    # NAME THE LINES. "A required section is unfilled" would leave the author
    # reading a regex out of this file to work out which one. Each line is
    # reported with the heading it sits under, since a bare line is not always
    # enough to place it.
    local unfilled
    unfilled="$(printf '%s\n' "$scan" \
      | EXLOOM_PH_RE="$placeholder_re" awk '
          BEGIN{ re = ENVIRON["EXLOOM_PH_RE"] }
          /^## /{sec=$0}
          $0 ~ re || /^Date:[[:space:]]*YYYY-MM-DD[[:space:]]*$/ {
            printf "  %s\n      %s\n", (sec==""?"(header)":sec), $0
          }' | head -20)"
    _exloom_block "$action" "$checklist still contains template placeholder text:

${unfilled}
Fill in the real evidence for the tier, or revert the final-verdict ticks."
    return 2
  fi

  # The "Checklist committed" box is self-attested — verify it against git.
  # Only meaningful for the working-tree case; the ref-read case is committed by
  # construction. Fail open on genuine git errors.
  if [[ "$worktree" == "1" ]] && git rev-parse --verify HEAD >/dev/null 2>&1; then
    if ! git ls-files --error-unmatch "$checklist" >/dev/null 2>&1 \
       || ! git diff --quiet HEAD -- "$checklist" 2>/dev/null; then
      _exloom_block "$action" "The checklist is marked \"Checklist committed\", but $checklist is untracked or has uncommitted changes.
The review evidence must ship with the code it reviews. Commit it, then retry."
      return 2
    fi
  fi

  # Staleness + provenance are only enforced when the tip ref resolves.
  if git rev-parse --verify "$tip" >/dev/null 2>&1; then
    local reviewed_sha stale
    reviewed_sha="$(printf '%s\n' "$content" | grep -E '^Reviewed code commit:' | head -1 | sed -E 's/^Reviewed code commit:[[:space:]]*//' | tr -d '[:space:]')"
    if [[ -z "$reviewed_sha" ]] || ! [[ "$reviewed_sha" =~ ^[0-9a-f]{7,40}$ ]] || ! git rev-parse --verify "${reviewed_sha}^{commit}" >/dev/null 2>&1; then
      _exloom_block "$action" "$checklist is marked complete but records no valid 'Reviewed code commit:', so the review cannot be bound to the code.
Run /exloom to record the reviewed tip."
      return 2
    fi
    stale="$(git diff --name-only "$reviewed_sha" "$tip" -- . ':(exclude).claude/reviews' 2>/dev/null)"
    # Comment-only / doc-only commits do not invalidate a behavioural review.
    if [[ -n "$stale" ]] && ! exloom_diff_is_behavioural "$reviewed_sha" "$tip"; then
      echo "exloom: $(printf '%s
' "$stale" | grep -c .) file(s) changed since review, but no behavioural lines — review still valid (audit)" >&2
      stale=""
    fi
    if [[ -n "$stale" ]]; then
      _exloom_block "$action" "The review is stale. These files changed after the reviewed commit ($reviewed_sha) and are not covered:
${stale}

Run /exloom to review the current tip."
      return 2
    fi

    # A recorded tier must not be below the tier the diff itself derives to.
    local derived drc
    derived="$(exloom_derive_tier "$tip")"; drc=$?
    if [[ $drc -eq 1 ]]; then
      _exloom_block "$action" "exloom cannot find the branch this one forked from, so it cannot derive the tier.
None of origin/main, origin/master, origin/dev, origin/develop, origin/development,
origin/trunk or their local names exists here.

Add the base to ${checklist}, e.g.
  **Base branch:** origin/production
and commit it."
      return 2
    fi
    if [[ $drc -eq 0 && "$derived" =~ ^[0-3]$ ]]; then
      if [[ "$tier" -lt "$derived" ]]; then
        _exloom_block "$action" "$checklist declares Tier ${tier}, but this diff derives to Tier ${derived}.

The tier decides which gates apply, so a tier chosen after the diff is finished
reopens every gate it skips. Raise the tier to ${derived} (or higher) and run the
gates it requires. There is deliberately no escape hatch for this — if the
derivation is wrong for your repo, that is a rule to fix, not a review to skip."
        return 2
      fi
    fi

    # Reviewer verdict receipts — the one check that tests an event rather than
    # an assertion. Uses the effective tier; the recorded tier is already known
    # to be at least the derived one from the check above.
    exloom_check_verdicts "$checklist" "$eff_tier" "$tip" "$reviewed_sha" "$action" "$lane"
    case "$?" in 0) ;; 3) return 3 ;; *) return 2 ;; esac

    # Author-side proof that the change is actually tested. Keyed on the DECLARED
    # tier, never the effective one: the proof is a safety check, not ceremony,
    # and it is the cheapest evidence exloom produces. Sprint keeps it.
    if [[ "$tier" -ge 1 ]]; then
      exloom_check_proof "$checklist" "$tip" "$reviewed_sha" "$action" "$tier" || return 2
    fi
    if [[ $is_report -eq 1 ]]; then
      exloom_check_smoke "$checklist" "$tip" "$reviewed_sha" "$action" "$tier" || return 2
    fi

    # A remedy the reviewer left open is a decision, not a defect, and it is
    # checked before the re-find rule so the person is asked once rather than
    # after another round has been spent on it.
    exloom_check_choices "$checklist" "$tip" "$action" || return 2

    # Re-finds: the same defect reported across rounds means the fix was
    # instance-level. Needs a recorded disposition, not another patch.
    CHECKLIST_CONTENT="$content" exloom_check_refinds "$checklist" "$tip" "$action" || return 2

    # Provenance attestation.
    if ! printf '%s\n' "$content" | grep -q '^- AI-assisted:' \
       || ! printf '%s\n' "$content" | grep -q '^- Model(s):' \
       || ! printf '%s\n' "$content" | grep -q '^- Directed by:' \
       || ! printf '%s\n' "$content" | grep -q '^- Base commit:'; then
      _exloom_block "$action" "Provenance is missing from $checklist (AI-assisted / Model / Directed by / Base commit).
Run /exloom to record who and what produced this change."
      return 2
    fi

    # v2 (opt-in): the commit that recorded the checklist must be a verified
    # signed commit. The Certified lane requires it whether the marker exists or
    # not — an unsigned attestation is the one thing a regulated reader cannot
    # accept, and a lane that asked for it only when a file happened to be
    # present would not be worth declaring.
    if [[ -f ".claude/exloom-provenance-signed.enabled" || "$lane" == "certified" ]]; then
      local p_commit ref="$tip"
      [[ "$worktree" == "1" ]] && ref="HEAD"
      p_commit="$(git log -1 --format=%H "$ref" -- "$checklist" 2>/dev/null)"
      if [[ -z "$p_commit" ]] || ! git verify-commit "$p_commit" >/dev/null 2>&1; then
        # Name the reason that actually applies. Naming the marker when the LANE
        # is what demanded signing would send the reader looking for a file that
        # is not there, and tell them to remove it.
        local why="the repo has .claude/exloom-provenance-signed.enabled" out="remove that marker"
        if [[ "$lane" == "certified" ]]; then
          why="this branch is on the Certified lane"
          out="move the branch to the Standard lane (**Lane:** standard)"
        fi
        _exloom_block "$action" "Signed provenance is required — ${why} — but the commit that recorded $checklist is not a verified signed commit.
Configure git commit signing (GPG or SSH) and run /exloom, which commits with -S. Otherwise ${out}."
        return 2
      fi
    fi
  fi

  # No CI means the suite runs here or nowhere. A CI run reference is not
  # accepted in its place: CI runs after the push this gate is deciding on.
  if [[ $is_report -eq 0 ]] && exloom_full_suite_required "$(exloom_repo_ci)" \
     && ! exloom_full_suite_ok "$checklist" "$tip" "${reviewed_sha:-$tip}"; then
    _exloom_block "$action" "No passing full-suite receipt covers this commit, and committed .claude/exloom-ci says 'none'.
With no CI there is nowhere else for the suite to run. Run it once with:
  bash \${CLAUDE_PLUGIN_ROOT}/scripts/record-full-suite.sh
and /exloom commits .claude/reviews/<branch>.verdicts/full-suite.json at the push step.
A link to a CI run is not evidence here — CI runs after this push."
    return 2
  fi

  # Surface recorded escape hatches so a skipped step is visible, not silent.
  # (An escape hatch is an accepted, documented skip — but a lazy or hallucinated
  # one should never pass unnoticed. This is audit output, not a block.)
  local eh used
  eh="$(printf '%s\n' "$content" | awk '/^## Escape hatches used/{f=1;next} /^## /{f=0} f')"
  if ! printf '%s\n' "$eh" | grep -q '^\- \[x\] None'; then
    used="$(printf '%s\n' "$eh" | grep -E '^[[:space:]]*-[[:space:]]' \
      | grep -vi 'None (default)' | grep -vi 'Skipped steps with written justification' \
      | grep -v '<step name>')"
    if [[ -n "$used" ]]; then
      echo "exloom: escape hatch(es) recorded on this review (audit):" >&2
      printf '%s\n' "$used" | sed 's/^[[:space:]]*/  /' >&2
    fi
  fi

  return 0
}

# Internal: print a uniform BLOCK message. Args: <action> <detail>
#
# Every refusal in this file goes through here, including the round cap. A hook
# has exactly one user-facing primitive — block with a message — and the
# alternative, a PreToolUse permission decision of "ask", renders as
# approve/cancel on the push itself. Cancel is not an answer: it refuses the
# tool, the push dies, the session has nothing to act on, and the person has to
# retype what they wanted. Two of the cap's three real answers, "fix these" and
# "show me the findings", cannot be expressed as approve or cancel at all.
#
# Named options need AskUserQuestion, which is a session tool rather than a hook
# capability. So a block carries the question in its text: the hook refuses, and
# the message tells the session what to ask and what to do with each answer. The
# push stays blocked either way; the session only chooses which option runs.
_exloom_block() {
  local action="$1" detail="$2" first
  # One line by default; /exloom re-runs the check with EXLOOM_VERBOSE=1 for the rest.
  if [[ "${EXLOOM_VERBOSE:-0}" != "1" && "${CLAUDE_PLUGIN_OPTION_VERBOSE:-false}" != "true" ]]; then
    first="$(printf '%s\n' "$detail" | sed -n '/[^[:space:]]/{s/^[[:space:]]*//;p;q;}')"
    printf 'exloom: blocked — %s → run /exloom\n' "$first" >&2
    return 0
  fi
  cat >&2 <<EOF
exloom review gate: BLOCKED — cannot ${action}.

${detail}

Do not change any setting to get past this gate, and never set the bypass yourself.
Only the user can choose the emergency bypass: tell them they can set
EXLOOM_REVIEW_SKIP=1 under "env" in their own Claude Code settings.json. An inline
"EXLOOM_REVIEW_SKIP=1 <cmd>" will NOT work — the hook reads its own environment.

It records itself in .claude/reviews/<branch>.bypass.json. Commit that with the
change and write the reason in the checklist's "Escape hatches used" section.
Nothing verifies either; they exist so the next reader can see this happened.
EOF
}
