# Plan: exloom does what its documents say

## Metadata

- **Spec:** `.claude/reviews/fix/docs-match-code.change-note.md` (F-001)
- **Branch:** `fix/docs-match-code`
- **Written against:** commit `8b6f44c`. Line numbers below are at that commit; find each edit by its quoted text, since earlier tasks move lines.
- **Release compared with:** tag `v7.3.2`
- **Paths:** relative to the repository root. `XL` stands for `plugins/exloom`.
- **Checked while planning:** the route expression (Task 6), `_only_reads` (Task 4), the report `sed` (Task 3) and the JSON check (Task 5) were tried on sample input; every "Replace" text for a skill or agent occurs exactly once. No test suite was run and no other code here has been executed.

## Goal

Make exloom's hooks keep every guarantee its documents promise, and make every other statement in its documents match the code, without the code or the instructions growing.

## Acceptance Criteria

The text of each is in the spec. `E` marks one that already holds and must keep holding.

| Criterion | In short | Task |
|---|---|---|
| F-001/R-1/AC-1 | `Prove it`, normal change, no proof yet: next step is `proof` | 2 |
| F-001/R-1/AC-2 | `Prove it`, normal change, `NOT_PROVED`: `accept-unproved` | 2 |
| F-001/R-1/AC-3 | `Prove it`, at review: the step says a proof is owed | 2 |
| F-001/R-1/AC-4 (E) | no answer or `Skip it`, normal change: no proof needed | 2 |
| F-001/R-2/AC-1 | `Skip it`, risky change: next step is `proof` | 2 |
| F-001/R-2/AC-2 | `Skip it`, risky, `NOT_PROVED`: only the Ship answer accepts it | 2 |
| F-001/R-2/AC-3 | the `Skip it` option says a risky change is proved anyway | 2 |
| F-001/R-3/AC-1 | managed settings do nothing where a person can be asked | 3 |
| F-001/R-3/AC-2 (E) | they stand in where nobody can be asked | 3 |
| F-001/R-4/AC-1 | an answer is accepted with `jq` alone | 5 |
| F-001/R-4/AC-2 | an answer is accepted with `python` alone | 5 |
| F-001/R-4/AC-3 (E) | invalid JSON is refused | 5 |
| F-001/R-5/AC-1 | Markdown outside `docs/` ends the review and the test result | 1 |
| F-001/R-5/AC-2 | a non-Markdown file under `docs/` ends them | 1 |
| F-001/R-5/AC-3 | Markdown under `docs/` plus a comment keeps them | 1 |
| F-001/R-5/AC-4 (E) | merging the base alone keeps them | 1 |
| F-001/R-6/AC-1 | a new route is risky and needs the adversarial reviewer | 6 |
| F-001/R-6/AC-2 | a folder named `api` or `routes` is not risky | 6 |
| F-001/R-6/AC-3 | more than five files is not risky | 6 |
| F-001/R-6/AC-4 | a route only in a test is not risky | 6 |
| F-001/R-6/AC-5 | a map or client call with a plain string is not risky | 6 |
| F-001/R-7/AC-1 | the four risk tables equal the reasons in the code | 6 |
| F-001/R-8/AC-1 | a second-run pass is in the record and the summary | 7 |
| F-001/R-8/AC-2 | a first-run pass mentions no second run | 7 |
| F-001/R-9/AC-1 | each ignored key is named once | 8 |
| F-001/R-9/AC-2 | a clean file names none | 8 |
| F-001/R-10/AC-1 | chained reads may name a recorder | 4 |
| F-001/R-10/AC-2 | anything that runs or writes is refused | 4 |
| F-001/R-10/AC-3 | the refusal names `run-step.sh` and `/exloom` | 4 |
| F-001/R-11/AC-1 | the report names `headless_approval in .exloom.yml` | 3 |
| F-001/R-11/AC-2 | the report names managed settings | 3 |
| F-001/R-11/AC-3 | an old record names no cause | 3 |
| F-001/R-12/AC-1 | a bug fix's builder follows `exloom:fixing-bugs` | 9 |
| F-001/R-12/AC-2 | a feature's builder is not told to | 9 |
| F-001/R-13/AC-1 | the start questions agree in number and list | 10 |
| F-001/R-13/AC-2 | the `/exloom-setup` pointer names the pinning step | 10 |
| F-001/R-14/AC-1 | the documents describe the review as it runs | 11 |
| F-001/R-15/AC-1 | the README describes the tests guarantee and the proof as they run | 12 |
| F-001/R-15/AC-2 | five documents describe the smoke test as it runs | 12 |
| F-001/R-16/AC-1 | the bypass names its two hooks | 13 |
| F-001/R-16/AC-2 | only those two hooks honour it | 13 |
| F-001/R-17/AC-1 (E) | ceilings and lists hold, unedited | 13 |
| F-001/R-17/AC-2 (E) | this repository's `.exloom.yml` has no ignored key | 8 |
| F-001/R-18/AC-1 | every listed route form is recognised | 6 |

## Files to Touch

| File | Change | Tasks |
|---|---|---|
| `XL/hooks/lib.sh` | same-code rule, proof owed, headless, routes, second-run text | 1, 2, 3, 6, 7 |
| `XL/hooks/run-step.sh` | proof owed at review, JSON check, work type in the step | 2, 5, 9 |
| `XL/hooks/protect-verdicts.sh` | `_only_reads`, refusal text | 4 |
| `XL/hooks/policy.sh` | collect ignored keys | 8 |
| `XL/scripts/config.sh` | `show` prints ignored keys | 8 |
| `XL/scripts/record-tests.sh` | `retried` in the record | 7 |
| `XL/scripts/prove-change-is-tested.sh` | record a docs-only result; one message | 2 |
| `XL/workflows/run.js` | bug-fix prompt | 9 |
| `XL/README.md`, `XL/HOW-IT-WORKS.md` | see each task | 1-3, 5-8, 10-13 |
| `XL/skills/exloom/SKILL.md` | option text, status, setup step | 2, 8, 10 |
| `XL/skills/exloom-setup/SKILL.md` | ignored keys | 8 |
| `XL/skills/review-gate/SKILL.md`, `rationale.md` | proof, risk table, smoke test | 2, 6, 8, 11, 12 |
| `XL/skills/review-complete/SKILL.md` | risk table, review order | 6, 11 |
| `XL/skills/using-exloom/SKILL.md`, `worked-example.md` | questions, review, smoke test | 2, 10, 11, 12 |
| `XL/skills/smoke-test/SKILL.md`, `XL/skills/harden/SKILL.md` | smoke test; spec reviewer | 11, 12 |
| `XL/agents/adversarial-reviewer.md` | when it runs | 11 |
| `scripts/test-exloom-runs.sh`, `scripts/test-exloom-gate.sh`, `scripts/test-exloom-policy.sh` | tests | all |

Nothing is created or deleted. Not touched: `XL/PRINCIPLES.md`, `.exloom.yml` (already holds only keys this version reads), `XL/.claude-plugin/plugin.json` (`verbose` is read by `_exloom_block` in `lib.sh`, and there is no release), the ceilings in `scripts/test-exloom-gate.sh`, and everything under `.claude/reviews`.

## Existing Patterns to Follow

- **Tests:** `ok "<name>" "<got>" "<want>"` in every suite; the criterion ref opens the name. In `scripts/test-exloom-runs.sh`, `repo <name>` makes a gated branch and `choose`, `code`, `tests`, `verdict`, `proof`, `ask`, `next`, `g G3`, `pv` and `step` drive the real hooks (lines 24-59, 380, 524).
- **Gate suite sections run alone:** `test-all.sh` runs each `section "..."` of `scripts/test-exloom-gate.sh` in its own process with only the lines before the first section. A section therefore sets every variable it uses. "exloom does not grow" stays last.
- **Line and word ceilings:** code is 4319 lines with a ceiling of 4319, instructions are 30936 words with a ceiling of 30948. **Every commit** stays under both. README and HOW-IT-WORKS count in neither. Follow the dense style of `lib.sh`: extend a line that is there before adding one. Measure before each commit:

  ```bash
  git ls-files -co --exclude-standard | grep -E '^plugins/exloom/(hooks/[^/]*\.sh|scripts/[^/]*\.(sh|gradle)|workflows/[^/]*\.js)$' | xargs cat | wc -l   # at most 4319
  git ls-files -co --exclude-standard | grep -E '^plugins/exloom/(skills/.*|agents/[^/]*|shared/[^/]*)\.md$' | xargs cat | wc -w                       # at most 30948
  ```

- **Order matters:** Tasks 1 to 4 free the lines that Tasks 5 to 9 spend, and Task 2 frees the words that Task 6 spends. Build them in order.
- **Comments:** at most one line, only for what the code cannot show.

## Edge Cases

| Case | Decision |
|---|---|
| A stand-in recorded headless, then a push from a normal session | Handled: the guarantee is not met there and the person is asked (Task 3) |
| `Prove it` on a change that holds only tests, or only styles | Handled: `TESTS_ONLY` and `NOT_TESTABLE` meet it (Task 2) |
| `Prove it` on a change that holds only documents | Handled: the proof records `NOT_TESTABLE`. Today it exits with no record, which would repeat the proof step until the run is stuck (Task 2) |
| `python3` present but only the Windows store stub | Handled: the next tool is tried (Task 5) |
| `jq` present but broken | Handled for the answer check: any one tool that parses it is enough |
| Empty answer | Refused, as today |
| A commented-out route, a proxy config key such as `"/api": {`, a Retrofit-style `@GET` | Counts as a route. Costs one extra review; accepted |
| A path changed alone on a line below a multi-line annotation | Not recognised; out of scope |
| A route written through a project's own wrapper | Not recognised; the README says so |
| A read of a recorder split over several lines, or joined with `\|\|` or `&` | Refused, as the spec's Q5 decides |
| A branch in flight whose review was kept across Markdown outside `docs/` | Asked for again; correct |
| Many ignored keys, or one key twice | Each named once |
| Two sessions on one branch | No change: records are append-only |

## Non-Goals

- No new setting, question, stop for a person, or way a guarantee is met; no edit to the PRINCIPLES lists or the ceilings.
- No version change and no release.
- No change to how migrations, dependencies, `.gitattributes`, exloom's settings or the security words are detected.
- `verbose` stays in `plugin.json`.
- The gate suite's "every question is listed" check reads variables that are unset when its section runs alone, so it cannot fail. It is not fixed here; do not rely on it to catch an added question.

## Executor FAQ

**How do I run tests?** `bash scripts/test-all.sh --only runs` for `test-exloom-runs.sh`; `bash scripts/test-all.sh --only '<regex>'` for gate sections whose title matches; `bash scripts/test-exloom-policy.sh` for the policy suite; `bash scripts/test-all.sh` for everything. There are no dependencies to install. It uses Docker when that is running, else this machine. Expected output everywhere: no `FAIL` line and exit 0.

**A read of a recorder script is refused. Why?** The exloom installed on the machine is 7.3.2, which refuses a chained command that names `record-verdict`. Use the Read tool or one plain `cat`. Task 4 fixes this for the next version. Never set `EXLOOM_REVIEW_SKIP`.

**The code count is over after my task. What now?** Join lines in the function you edited, or remove a line the change made pointless. Never raise a ceiling and never drop a test. Test files are not counted.

**Why is this branch risky?** The tests hold sample routes and sign-in words and count as code, and this plan's folder matches the rule for exloom's own settings. All three reviewers and the proof are expected.

**Why is this plan in `.claude/exloom-plans/`?** `docs/` is kept out of this public repository by `.git/info/exclude`, and `.gitignore` admits `.claude/exloom-*`. It names no option file of exloom 6, so exloom does not ask for setup.

**What may the commit message hold?** The message given in the task. No session link, no `Co-Authored-By`.

## Tasks

### Task 1: A review and a test result survive only Markdown under docs/ and comments

**Criteria:** F-001/R-5/AC-1, F-001/R-5/AC-2, F-001/R-5/AC-3, F-001/R-5/AC-4

**Files:** `plugins/exloom/hooks/lib.sh`, `plugins/exloom/README.md`, `scripts/test-exloom-runs.sh`, `scripts/test-exloom-gate.sh`

1. Write the failing tests. In `scripts/test-exloom-runs.sh`, before `section "a rejection at a commit is not overturned by a second run there"`:

   ```bash
   section "what a later commit may change and keep the review and the tests"
   kept() { printf '%s|%s' "$(g G2)" "$(g G3)"; }
   repo samecode; choose quick-fix Yes; mkdir -p docs; printf '# d\n' > docs/a.md; printf '// one\nint x;\n' > src/A.java; commit work
   tests; verdict l1-reviewer APPROVED; commit records; KEEP="$(git rev-parse HEAD)"
   ok "reviewed and tested to begin with" "$(kept)" "met|met"
   printf '# d2\n' > docs/a.md; printf '# new\n' > docs/b.md; printf '// two\nint x;\n' > src/A.java; commit both
   ok "F-001/R-5/AC-3 Markdown under docs/ and a comment together keep both" "$(kept)" "met|met"
   git reset -q --hard "$KEEP"; printf 'more\n' > NOTES.md; commit notes
   ok "F-001/R-5/AC-1 Markdown outside docs/ ends both" "$(kept)" "not met|not met"
   git reset -q --hard "$KEEP"; printf 'graph\n' > docs/a.mmd; commit diagram
   ok "F-001/R-5/AC-2 a file under docs/ that is not Markdown ends both" "$(kept)" "not met|not met"
   ```

   In the section "an approval covers the code it saw" of the same file, `printf 'note\n' > NOTES.md; commit docs` becomes `mkdir -p docs; printf 'note\n' > docs/notes.md; commit docs`, and its assertion is named "Markdown under docs/ alone keeps the approval".

   In `scripts/test-exloom-gate.sh`, section "a document-only commit after the review keeps the approval", the loop over `docs/db/schema.mmd docs/db/Guide.DOCX docs/data-model/fields.xlsx docs/architecture/overview.pdf` now expects `"2"`, named `"F-001/R-5/AC-2 a document that is not Markdown needs review again: $rdf"`. F-001/R-5/AC-4 is covered by the merge tests already in "merging main into a reviewed branch"; add the ref to the name of the assertion there that a merge of main alone keeps the approval.

2. In `lib.sh` delete `_exloom_only_reference_docs` whole (line 314). It has no other caller.

3. In `exloom_diff_is_behavioural` (line 455), add `"${@:3}"` directly after `':(exclude).claude/reviews'` in its three whole-tree `git diff` calls (`--numstat`, `--no-color`, `--name-only`). Its other caller passes two arguments and is unaffected.

4. Replace the body of `_exloom_same_code` (line 710) and the comment line above `_exloom_same_tree`:

   ```bash
   # Same code: since <reviewed> only Markdown under docs/ or comments changed. Merging the base in is not a change.
   ```

   ```bash
   _exloom_same_code() {   # <reviewed sha> <tip>
     git cat-file -e "$1^{commit}" 2>/dev/null || return 1
     ! exloom_diff_is_behavioural "$(exloom_own_base "$1" "$2")" "$2" ':(top,exclude,glob,icase)docs/**/*.md'
   }
   ```

5. In `README.md`, section "When the review will not converge", replace the sentence that starts "A commit touching only document files under `docs/`" with:

   > A later commit keeps the review and the test result only when it changes nothing but Markdown files under `docs/`, comments, or both. Any other change, a README or a diagram included, is reviewed and tested again. A comment counts only when it is the whole line, and never in a shell script.

   Two bullets above it, "A merge of the base branch alone keeps the L1 approval and the test result" stays.

**Validate:** `bash scripts/test-all.sh --only runs`, then `bash scripts/test-all.sh --only 'document-only|merging main|staleness|classifier|its own document types'`. Expected: no `FAIL`, exit 0. Two older tests may still encode the removed rule; change an expectation only where it says a non-Markdown document, or Markdown outside `docs/`, keeps an approval.

**Commit:** `plan:docs-match-code task-1: only Markdown under docs/ and comments keep a review and a test result`

### Task 2: A proof is owed on `Prove it` or a risky change, and `Skip it` waives neither

**Criteria:** F-001/R-1/AC-1, F-001/R-1/AC-2, F-001/R-1/AC-3, F-001/R-1/AC-4, F-001/R-2/AC-1, F-001/R-2/AC-2, F-001/R-2/AC-3

**Files:** `plugins/exloom/hooks/lib.sh`, `plugins/exloom/hooks/run-step.sh`, `plugins/exloom/scripts/prove-change-is-tested.sh`, `plugins/exloom/README.md`, `plugins/exloom/HOW-IT-WORKS.md`, `plugins/exloom/skills/exloom/SKILL.md`, `plugins/exloom/skills/review-gate/SKILL.md`, `plugins/exloom/skills/using-exloom/worked-example.md`, `scripts/test-exloom-runs.sh`, `scripts/test-exloom-gate.sh`

1. Write the failing tests in `scripts/test-exloom-runs.sh`.

   In "risk decides the reviewers", `repo noproof` gains `choose prove "Skip it";` after `choose quick-fix Yes;`, and its assertion becomes `ok "F-001/R-2/AC-1 a risky change needs the proof, Skip it or not" "$(g G3) $(next)" "not met proof"`.

   In "a risky change nobody proved needs a person's yes", replace the assertion "a person who chose to skip the proof at the start is not asked again" (keep the `ask "Prove a test ..."` line above it) with:

   ```bash
   ok "F-001/R-2/AC-2 Skip it at the start does not waive the result" "$(g G3) $(next)" "not met accept-unproved"
   ask "Ship branch $B with no test proved to catch the change?" Yes
   ok "F-001/R-2/AC-2 ...only the Ship answer does" "$(g G3) $(next)" "accepted push"
   ```

   After `repo normalproof` and its assertion:

   ```bash
   choose prove "Skip it"
   ok "F-001/R-1/AC-4 ...nor with Skip it" "$(g G3) $(next)" "met push"
   repo wantproof; choose quick-fix Yes; choose prove "Prove it"; code src/a.txt; tests; verdict l1-reviewer APPROVED
   ok "F-001/R-1/AC-1 Prove it makes a normal change owe the proof" "$(g G3) $(next)" "not met proof"
   proof NOT_PROVED
   ok "F-001/R-1/AC-2 ...and an unproved result waits for a person" "$(g G3) $(next)" "not met accept-unproved"
   proof TESTS_ONLY
   ok "F-001/R-1/AC-2 ...while a result that has nothing to prove meets it" "$(g G3) $(next)" "met push"
   ok "F-001/R-2/AC-3 both texts of the prove question say a risky change is proved anyway" "$(grep -c 'a risky change is proved anyway' "$X/skills/exloom/SKILL.md")" "2"
   ```

   In "the run script's steps are filled in by a hook", after "...and no proof for a normal change":

   ```bash
   choose prove "Prove it"
   ok "F-001/R-1/AC-3 ...unless the person answered Prove it" "$(step exloom:step-next '{"step":"pending"}' | f step) $(step exloom:step-next '{"step":"pending"}' | f proof)" "review true"
   choose prove "Skip it"
   ```

   In `scripts/test-exloom-gate.sh`, after `ok "docs-only change -> nothing to prove" ...`: `ok "F-001/R-1/AC-2 ...and that is recorded, so an owed proof is met" "$(proofres)" "NOT_TESTABLE"`.

2. In `lib.sh`, directly above `_exloom_g3`:

   ```bash
   _exloom_proof_owed() { [[ "$(exloom_risk "$2" 2>/dev/null)" == risky* || "$(_exloom_person_choice "$1" prove "$2" 0)" == "Prove it" ]]; }   # <checklist> <tip>
   ```

3. In `_exloom_g3` (line 990) replace the three lines from `if [[ "$(exloom_risk ... == "Skip it" ]]; then` to the `elif` with `if _exloom_proof_owed "$1" "$2"; then`. In the two reasons below, change `but this risky change has no proof run on this code` to `but this change has no proof run on this code`, and `no test is proved to catch this risky change` to `no test is proved to catch this change`. Keep the words "no proof run": `workflows/run.js` matches them.

4. In `exloom_pr_note` (line 1349) credit only the Ship answer: remove `; _exloom_by "$log" '"key":"prove","answer":"Skip it"'`, the `{ }` around the pair and `| head -1`.

5. In `run-step.sh` (line 80) the condition becomes:

   ```bash
   proof=false; if [[ "$step" == review ]] && _exloom_proof_owed "$CL" "$tip"; then   # owed proof runs alongside the review
   ```

6. In `prove-change-is-tested.sh` (line 336) record the docs-only case, and in the message near line 770 replace "On a risky change a person is asked whether to ship it." with "Where a proof is owed a person is asked whether to ship it."

   ```bash
   [[ -n "$SRC" ]] || { _receipt_early NOT_TESTABLE docs-only; echo "no source changes to prove (docs only)" >&2; exit 2; }
   ```

7. Skills. Net words: -11.

   In `plugins/exloom/skills/exloom/SKILL.md` replace

   ````text
   `Skip it`, `Prove it` (slower; recommend for sign-in, permissions, secrets, money or data loss)
   ````

   with

   ````text
   `Skip it` (a risky change is proved anyway), `Prove it` (slower; recommend for sign-in, permissions, secrets, money or data loss)
   ````

   In `plugins/exloom/skills/exloom/SKILL.md` replace

   ````text
   `Prove it` (adds minutes), `Skip it`, recommending
   ````

   with

   ````text
   `Prove it` (adds minutes), `Skip it` (a risky change is proved anyway), recommending
   ````

   In `plugins/exloom/skills/review-gate/SKILL.md` replace

   ````text
   only "no test is proved to catch this risky change", by click
   ````

   with

   ````text
   only "no test is proved to catch the change", by click
   ````

   In `plugins/exloom/skills/review-gate/SKILL.md` replace

   ````text
   It blocks only a risky change with nothing proved, until a person accepts that.
   ````

   with

   ````text
   With nothing proved the push waits until a person accepts that.
   ````

   In `plugins/exloom/skills/review-gate/SKILL.md` replace

   ````text
   Both run on every branch. The smoke test is skipped only when the person chose `Skip it` at the start, and the record says so.
   ````

   with

   ````text
   The proof runs on a risky change, or when the person chose `Prove it`. The smoke test is skipped only when the person chose `Skip it`.
   ````

   In `plugins/exloom/skills/using-exloom/worked-example.md` replace

   ````text
   The proof and the smoke test are reports. Nothing is committed for them, so they cannot reopen a review. If run 2 had **passed**, the test does not test the change; the report would say `0 of 1 proved` and you would see that before the push, not a green tick.
   ````

   with

   ````text
   You had answered `Prove it` and `Run it`. If run 2 had **passed**, the test does not test the change, and you would be asked whether to ship without that proof.
   ````

8. `README.md`:
   - Step 4 of "What it does": "A risky change also gets the proof" becomes "A risky change, and any change where the person answered `Prove it`, also gets the proof".
   - Row G3: `only "no test is proved to catch this risky change", by click` becomes `only "no test is proved to catch the change", by click`.
   - The proof bullet: "It blocks only a risky change with nothing proved, until a person accepts that by click." becomes "It is owed on every risky change, whatever was answered at the start, and on any change where the person answered `Prove it`. Where it is owed and nothing is proved, the push waits until a person says to ship it."
   - "Everything else is fixed": "the proof runs on every risky change" becomes "the proof runs on every risky change and wherever the person answered `Prove it`".
   - `NOT_TESTABLE`: "every changed file is a style, asset, lockfile, dependency manifest, config file or document."
   - "On a risky change, anything but" becomes "Where the proof is owed, anything but".
   - Last paragraph of the bypass part: "or an unproved risky change" becomes "or an unproved change".

9. `HOW-IT-WORKS.md`: the `proof` row reads "a risky change, or one where the person answered `Prove it`, has no proof run on this code"; the `accept-unproved` row reads "a proof is owed and no test is proved to catch the change"; "It runs on every risky change." becomes "It runs on every risky change, whatever was answered at the start, and on any change where the person answered `Prove it`."; "It holds a push only for a risky change with nothing proved" becomes "It holds a push only where it is owed and nothing is proved".

**Validate:** `bash scripts/test-all.sh --only runs`, then `bash scripts/test-all.sh --only 'prove-change-is-tested|not code needs no proof|does not list'`. Expected: no `FAIL`, exit 0. Both ceilings hold.

**Commit:** `plan:docs-match-code task-2: Prove it makes the proof required, and Skip it no longer waives a risky change`

### Task 3: The headless stand-in works only where nobody can be asked, and the report says what allowed it

**Criteria:** F-001/R-3/AC-1, F-001/R-3/AC-2, F-001/R-11/AC-1, F-001/R-11/AC-2, F-001/R-11/AC-3

**Files:** `plugins/exloom/hooks/lib.sh`, `plugins/exloom/README.md`, `scripts/test-exloom-runs.sh`

1. Write the failing tests in `scripts/test-exloom-runs.sh`, section "the headless stand-in covers the spec and the test command, never a finding". Directly after the line that writes `managed-settings.json`:

   ```bash
   ok "F-001/R-3/AC-1 managed settings do nothing where a person can be asked" "$(CLAUDE_CODE_ENTRYPOINT=cli next)|$(CLAUDE_CODE_ENTRYPOINT=cli g G1)|$([[ -f "$V/headless.jsonl" ]] && echo recorded || echo none)" "spec-approval|not met|none"
   export CLAUDE_CODE_ENTRYPOINT=sdk-cli
   ```

   The three assertions that follow stay; the first is renamed `"F-001/R-3/AC-2 with nobody there the run carries on"`. After the assertion "an open finding still waits for a person", before `rm -f "$REG/managed-settings.json"`:

   ```bash
   commit rec; exloom_render_report $B >/dev/null 2>&1
   ok "F-001/R-11/AC-2 the report names managed settings" "$(grep -c '^- spec: headless stand-in (managed settings) at [^ ]*, not a person$' "$CL")" "1"
   unset CLAUDE_CODE_ENTRYPOINT
   ```

   Before `hrepo hbranch branch`:

   ```bash
   exloom_render_report $B >/dev/null 2>&1
   ok "F-001/R-11/AC-1 the report names the repository's switch, not managed settings" "$(grep -c '^- spec: headless stand-in (headless_approval in .exloom.yml) at [^ ]*, not a person$' "$CL")$(grep -c 'stand-in (managed settings)' "$CL")" "10"
   hrepo hold main
   printf '{"check":"headless-approval","what":"spec","fingerprint":"%s","branch":"x","at":"2026-01-01T00:00:00Z"}\n' "$(exloom_spec_fingerprint docs/F-003-z.md)" > "$V/headless.jsonl"; commit rec
   exloom_render_report $B >/dev/null 2>&1
   ok "F-001/R-11/AC-3 a record with no cause names none" "$(grep -c '^- spec: headless stand-in at 2026-01-01T00:00:00Z, not a person$' "$CL")" "1"
   ```

2. In `lib.sh`:

   ```bash
   exloom_unattended() { _exloom_headless_ok; }
   ```

   In `_exloom_headless_ok` the first line becomes `local f c; exloom_no_person || return 1; _EXLOOM_HEADLESS_BY="managed settings"`, and the last becomes `[[ "$(exloom_opt headless_approval base HEAD 2>/dev/null)" == true ]]`.

   In `_exloom_headless_record` the `printf` becomes (the prefix `$line`, which older records are matched on, is unchanged):

   ```bash
   || printf '%s,"by":"%s","branch":"%s","at":"%s"}\n' "$line" "$_EXLOOM_HEADLESS_BY" "$(exloom_branch_identity "$2")" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$v/headless.jsonl"
   ```

   In `exloom_render_report` (line 1458) the `sed` becomes:

   ```bash
   _exloom_show "$tip" "$v/headless.jsonl" | sed -nE '/"what":"/{ s/.*"what":"([a-z-]*)","fingerprint":"[^"]*"(,"by":"([^"]*)")?.*"at":"([^"]*)".*/- \1: headless stand-in (\3) at \4, not a person/; s/ \(\) at / at /; p; }'
   ```

   The wording of the G1 reason stays: PRINCIPLES.md lists it.

3. `README.md`, "Runs with no one present": "An administrator can allow the same for every repository on a machine" becomes "An administrator can allow the same, for such runs only, for every repository on a machine", and "the report shows the guarantee as accepted, not met" becomes "the report shows the guarantee as accepted, not met, and names which of the two allowed it".

**Validate:** `bash scripts/test-all.sh --only runs`. Expected: no `FAIL`, exit 0. The code count does not rise.

**Commit:** `plan:docs-match-code task-3: the headless stand-in needs a session with nobody there, and the report names its cause`

### Task 4: Chained reads may name a recorder, and the refusal says how to get a record

**Criteria:** F-001/R-10/AC-1, F-001/R-10/AC-2, F-001/R-10/AC-3

**Files:** `plugins/exloom/hooks/protect-verdicts.sh`, `scripts/test-exloom-runs.sh`, `scripts/test-exloom-gate.sh`

1. Write the failing tests. In `scripts/test-exloom-runs.sh`, section "what the authoring session cannot give itself", replace the assertion "...but not through git diff, which can run a configured program" with:

   ```bash
   ok "F-001/R-10/AC-1 a chain of plain reads may name a recorder" "$(pv 'cd /repo && cat scripts/record-verdict.sh')$(pv 'git log --oneline -- scripts/record-verdict.sh')$(pv 'cd /repo; git show HEAD:scripts/record-verdict.sh | head -20')$(pv 'git diff -- scripts/record-verdict.sh')" "0000"
   ok "F-001/R-10/AC-2 a chain that also runs, writes or substitutes is refused" "$(pv 'cat scripts/record-verdict.sh && bash scripts/record-verdict.sh')$(pv 'cat scripts/record-verdict.sh > /tmp/x')$(pv 'cat scripts/record-verdict.sh | bash')$(pv 'cat $(echo scripts/record-verdict.sh)')$(pv 'git log --output=/tmp/x -- scripts/record-verdict.sh')$(pv "git log --out''put=/tmp/x -- scripts/record-verdict.sh")$(pv 'cat scripts/record-verdict.sh & bash x')" "2222222"
   ```

   In `scripts/test-exloom-gate.sh`, section "a block tells the user about the bypass...", after the `for` loop:

   ```bash
   ok "F-001/R-10/AC-3 the refusal names the hook that writes records and the way to get one" "$(grep -c 'run-step.sh' <<< "$VERMSG")$(grep -c '/exloom:' <<< "$VERMSG")" "11"
   ok "F-001/R-10/AC-3 ...and does not say to dispatch a reviewer" "$(grep -ciE 'dispatch|exloom:l1-reviewer' <<< "$VERMSG")" "0"
   ```

2. In `protect-verdicts.sh` replace `_only_reads` with:

   ```bash
   _only_reads() {   # every part, split at && ; and |, is a cd or a plain read; staging or committing only on its own
     local s
     [[ "$1" != *[$'\n\r']* ]] || return 1
     printf '%s' "$1" | grep -qE '^[[:space:]]*git[[:space:]]+(add|commit)([[:space:]][^;&|`$<>]*)?$' && return 0
     while IFS= read -r s; do
       printf '%s\n' "$s" | grep -qE '^[[:space:]]*((cd|cat|head|tail|wc|ls|grep|git[[:space:]]+(status|log|show|diff))([[:space:]][^&`$<>]*)?|sed[[:space:]]+-n[[:space:]]+[0-9]+(,[0-9]+)?p([[:space:]]+[A-Za-z0-9_./][A-Za-z0-9_./-]*)+[[:space:]]*)$' || return 1
       [[ "$s" =~ ^[[:space:]]*git[[:space:]] ]] && printf '%s' "$s" | tr -d "'\"\\\\" | grep -Eq -- '--ou|\{' && return 1
     done < <(printf '%s\n' "$1" | awk '{gsub(/&&|;|\|/,"\n"); print}')
     return 0
   }
   ```

3. Delete `_runs_record_verdict` and the whole `if [[ "$TOOL" == "Bash" ]] && _runs_record_verdict ...; then ... fi` block. In the `Bash)` case the first test becomes:

   ```bash
   if { [[ "$RAW_CMD" == *record-verdict* ]] || printf '%s' "$SCAN_CMD" | grep -Eq 'record-person-input|person[.]py'; } && ! _only_reads "$RAW_CMD"; then
     TARGET="$CMD"
   ```

   The refusal then comes from the end of the file, under the same gate check.

4. The final `printf` becomes:

   ```bash
   printf '%s\n' \
     'exloom review gate: DENIED — a review record is not written by hand.' '' \
     "Target: ${TARGET}" '' \
     "The hook run-step.sh writes the records for the run's agents. To get one, run" \
     '/exloom: it starts that run and commits what it records.' '' \
     'Do not change any setting to get past this gate, and never set the bypass yourself.' \
     'Only the user can choose the emergency bypass: tell them they can set' \
     'EXLOOM_REVIEW_SKIP=1 under "env" in their own Claude Code settings.json. It records' \
     'itself in .claude/reviews/<branch>.bypass.json — commit that with the change.' >&2
   exit 2
   ```

Docs affected: none. The README says only that writing a record by hand is refused and reading one is not, which stays true.

**Validate:** `bash scripts/test-all.sh --only runs`, then `bash scripts/test-all.sh --only 'protect-verdicts|protection:|round-3|reading a receipt|hand-written receipts|bypass|early exit'`. Expected: no `FAIL`, exit 0. If an assertion compared the old refusal text, change it to the new text and nothing else.

**Commit:** `plan:docs-match-code task-4: a read that names a recorder is allowed, and the refusal points to /exloom`

### Task 5: A step's answer is checked with python3, python or jq

**Criteria:** F-001/R-4/AC-1, F-001/R-4/AC-2, F-001/R-4/AC-3

**Files:** `plugins/exloom/hooks/run-step.sh`, `plugins/exloom/README.md`, `scripts/test-exloom-runs.sh`

1. Write the failing tests in `scripts/test-exloom-runs.sh`, section "the run script's steps are filled in by a hook", directly after the assertion "the next step after the code is the review, with the full suite alongside":

   ```bash
   PY3="$(command -v python3)"; mkdir -p "$REG/nopy" "$REG/onlypy"
   for p in nopy/python3 nopy/python onlypy/python3 onlypy/jq; do printf '#!/bin/sh\nexit 9\n' > "$REG/$p"; done
   printf '#!/bin/sh\nexec "%s" "$@"\n' "$PY3" > "$REG/onlypy/python"; chmod +x "$REG"/nopy/* "$REG"/onlypy/*
   command -v jq >/dev/null 2>&1 && ok "F-001/R-4/AC-1 with jq alone the answer is accepted" "$(PATH="$REG/nopy:$PATH" step exloom:step-next '{"step":"pending"}' | f step)" "review"
   ok "F-001/R-4/AC-2 with python alone the answer is accepted" "$(PATH="$REG/onlypy:$PATH" step exloom:step-next '{"step":"pending"}' | f step)" "review"
   ok "F-001/R-4/AC-3 an answer that is not JSON is refused" "$(eval "$(sed -n '/^_js()/p; /^_deny()/p; /^_fill()/,/exit 0; }$/p' "$X/hooks/run-step.sh")"; _fill '{"a":' | grep -c '"permissionDecision":"deny"')" "1"
   ```

   If `PATH=... step` does not reach the hook because `step` is a function, wrap it: `(PATH="$REG/nopy:$PATH"; step ...)`.

2. `_fill` becomes:

   ```bash
   _fill() {   # an answer that is not valid JSON is refused, never left for the agent's own to stand
     local j=(-I -c 'import json,sys; json.load(sys.stdin)')
     { printf '%s' "$1" | python3 "${j[@]}" || printf '%s' "$1" | python "${j[@]}" || printf '%s' "$1" | jq -e .; } >/dev/null 2>&1 || _deny "exloom could not build this step's answer"
     printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"allow","updatedInput":%s}}\n' "$1"; exit 0; }
   ```

3. `README.md`, Requirements, the `jq` or `python3` bullet becomes:

   > - **`jq` or `python3`**, for the full gate and for the run. Either one is enough; a `python` with neither beside it is not. Without `python3` the proof cannot count criteria or read test reports. Without either, the push block still works but falls back to coarse text matching, which can occasionally over-block a benign command that mentions `git push`. Git Bash bundles neither: install one.

**Validate:** `bash scripts/test-all.sh --only runs`. Expected: no `FAIL`, exit 0; the three new names show `PASS`.

**Commit:** `plan:docs-match-code task-5: a step's answer is checked with whichever JSON tool works`

### Task 6: A route or endpoint definition is risky, and the four risk tables say what the code checks

**Criteria:** F-001/R-6/AC-1, F-001/R-6/AC-2, F-001/R-6/AC-3, F-001/R-6/AC-4, F-001/R-6/AC-5, F-001/R-7/AC-1, F-001/R-18/AC-1

**Files:** `plugins/exloom/hooks/lib.sh`, `plugins/exloom/README.md`, `plugins/exloom/HOW-IT-WORKS.md`, `plugins/exloom/skills/review-complete/SKILL.md`, `plugins/exloom/skills/review-gate/SKILL.md`, `plugins/exloom/skills/review-gate/rationale.md`, `scripts/test-exloom-runs.sh`, `scripts/test-exloom-gate.sh`

1. Write the failing tests. In `scripts/test-exloom-runs.sh`, after the section "documents are not code, and code is not a document because of its name" (it defines `doc`; the columns below are separated by tabs):

   ```bash
   section "a route is risky from the changed line, never from a name or a count"
   repo routes
   while IFS=$'\t' read -r form file line; do
     ok "F-001/R-18/AC-1 $form" "$(doc "$file" "$line")" "risky"
   done <<'ROUTES'
   Spring	src/OrderController.java	    @GetMapping("/orders/{id}")
   Spring method	src/OrderController.java	  @RequestMapping(value = "/x", method = RequestMethod.GET)
   Micronaut	src/OrderController.java	  @Get("/{id}")
   Micronaut controller	src/OrderController.java	@Controller("/orders")
   JAX-RS	src/OrderResource.java	  @Path("/orders")
   JAX-RS verb	src/OrderResource.java	  @GET
   ASP.NET attribute	src/OrdersController.cs	    [HttpGet("{id}")]
   ASP.NET route	src/OrdersController.cs	    [Route("api/[controller]")]
   ASP.NET minimal	src/Program.cs	app.MapGet("/todos", () => 1);
   Express	src/users.js	router.get('/users', list)
   Express mount	src/app.js	app.use("/api", apiRouter);
   gin	src/main.go	  r.GET("/ping", h)
   chi	src/main.go	  r.Get("/ping", h)
   net/http	src/main.go	  http.HandleFunc("/ping", h)
   Flask	src/app.py	@app.route("/users")
   FastAPI	src/app.py	@router.get("/items/{id}")
   Django	src/urls.py	    path("users/", views.users),
   Rails	config/routes.rb	  get '/users', to: 'users#index'
   Rails resources	config/routes.rb	  resources :users
   OpenAPI yaml	api/openapi.yaml	  /users/{id}:
   OpenAPI json	api/openapi.json	    "/users": {
   ROUTES
   doc src/users.js "router.get('/users', list)" >/dev/null
   ok "F-001/R-6/AC-1 a route asks for the adversarial reviewer" "$(exloom_required_reviewers HEAD)" "l1-reviewer adversarial-reviewer"
   sed -i 's#/users#/people#' src/users.js; commit renamed
   ok "F-001/R-6/AC-1 changing one is risky" "$(exloom_risk HEAD "$(git rev-parse HEAD~1)")" "risky"
   printf 'x\n' > src/users.js; commit removed
   ok "F-001/R-6/AC-1 so is removing one" "$(exloom_risk HEAD "$(git rev-parse HEAD~1)")" "risky"
   ok "F-001/R-6/AC-2 a folder named api or routes is not a route" "$(doc src/api/routes/limits.java 'int max = 5;')" "normal"
   git checkout -q -B d/many main; for i in 1 2 3 4 5 6; do printf 'int x%s;\n' $i > src/F$i.java; done; commit many
   ok "F-001/R-6/AC-3 nor are six files" "$(exloom_risk HEAD)" "normal"
   ok "F-001/R-6/AC-4 a route in a test is not one the app serves" "$(doc src/test/java/OrderControllerTest.java '@GetMapping("/orders")')" "normal"
   ok "F-001/R-6/AC-5 a map or a client called with a plain string is not a route" "$(doc src/Prices.java 'prices.get("gold");')$(doc src/load.js 'client.get("users")')" "normalnormal"
   git checkout -q $B
   ```

   Remove the three-space indent this plan adds, so the heredoc end and the sample lines start as shown relative to it.

   In `scripts/test-exloom-gate.sh`, a new section directly after "the docs describe the plugin that actually ships" ends; Tasks 10 to 13 add to it:

   ```bash
   section "the documents say what the code does"

   XR="$HOOKS_ABS/.."; RDM="$XR/README.md"; HIW="$XR/HOW-IT-WORKS.md"
   RSN="$(grep -oE '_(sec|risky) "[^"]+"' "$LIB_ABS" | sed -E 's/^[^"]*"//; s/"$//' | sort -u)"
   for d in "$RDM" "$HIW" "$XR/skills/review-complete/SKILL.md" "$XR/skills/review-gate/SKILL.md"; do
     ok "F-001/R-7/AC-1 the risk table of ${d#"$XR"/} lists the reasons exloom_risk gives, and no other" \
        "$(grep -E '^\| *risky( security)?: ' "$d" | sed -E 's/^\| *risky( security)?: *//; s/ *\|.*//' | awk '{gsub(/; /,"\n"); print}' | sort -u)" "$RSN"
     ok "F-001/R-7/AC-1 ...and mentions no deployment surface or number of files" "$(grep -ciE 'deployment surface|five or more' "$d")" "0"
   done
   ```

2. In `lib.sh`, directly after `_EXLOOM_SEC_RE=...` (type it exactly; it was tried on 36 lines that must match and 21 that must not):

   ```bash
   _EXLOOM_ROUTE_RE="^[+-](.*[^A-Za-z0-9_])?(@(Get|Post|Put|Patch|Delete|Request)Mapping([^A-Za-z0-9_]|\$)|@(GET|POST|PUT|PATCH|DELETE|HEAD|OPTIONS)([^A-Za-z0-9_]|\$)|@(Get|Post|Put|Patch|Delete|Head|Options|Trace)[[:space:]]*(\\(|\$)|@(Path|Controller)\\([^)]*[\"'\`/]"
   _EXLOOM_ROUTE_RE+="|\\[([^]]*,[[:space:]]*)?(Http(Get|Post|Put|Patch|Delete|Head|Options)([^A-Za-z0-9_]|\$)|Route\\()|[A-Za-z0-9_]*\\.Map(Get|Post|Put|Patch|Delete|Methods|Group|ControllerRoute)\\("
   _EXLOOM_ROUTE_RE+="|([A-Za-z0-9_]*([Aa]pp|[Rr]outer|[Rr]outes?|[Ss]erver|[Mm]ux|fastify)|r|e|g|v[0-9]+)\\.(get|post|put|patch|delete|all|use|head|options|route|Get|Post|Put|Patch|Delete|Head|Options|Route|Mount)\\([[:space:]]*[\"'\`]/"
   _EXLOOM_ROUTE_RE+="|[A-Za-z0-9_]*\\.(GET|POST|PUT|PATCH|DELETE|HEAD|OPTIONS|Any|Handle|HandleFunc)\\([[:space:]]*[\"\`]([A-Z]+ )?/|@[A-Za-z_][A-Za-z0-9_.]*\\.(route|get|post|put|patch|delete|head|options|api_route|websocket)\\()"
   _EXLOOM_ROUTE_RE+="|^[+-]([^#]*[[,])?[[:space:]]*(path|re_path|url)\\([[:space:]]*r?[\"'][^\"']*[\"'][[:space:]]*,"
   _EXLOOM_ROUTE_RE+="|^[+-][[:space:]]*((get|post|put|patch|delete|match)[[:space:]]+[\"':][^,=]*(=>|,[[:space:]]*:?(to|on|via)[: ])|(resources?|namespace)[[:space:]]+:[a-z]|root[[:space:]]+(to:|[\"'][a-z_/]+#))"
   _EXLOOM_ROUTE_RE+="|^[+-][[:space:]]*[\"']?/[^\"'[:space:]]*[\"']?:[[:space:]]*\\{?[[:space:]]*\$"
   ```

3. The end of `exloom_risk` (line 798) becomes:

   ```bash
     t="$(printf '%s\n' "$code" | while IFS= read -r f; do git diff --text --no-ext-diff --no-textconv -U0 "$base" "$tip" -- "$f" 2>/dev/null; done | LC_ALL=C tr -d '\000\r' | LC_ALL=C awk '/^diff --git /{h=0} /^@@/{h=1} h && /^(@@|[+-])/')"
     printf '%s\n' "$t" | LC_ALL=C grep -Eq "$_EXLOOM_ROUTE_RE" && _risky "changes an HTTP route or API endpoint"
     printf '%s\n' "$t" | LC_ALL=C sed -e 's/\([a-z0-9]\)\([A-Z]\)/\1_\2/g' | LC_ALL=C tr '[:upper:]' '[:lower:]' | LC_ALL=C grep -Eq "$_EXLOOM_SEC_RE" && _sec "the changed code touches auth, secrets or crypto"
   ```

   Extend the existing comment above `exloom_risk` rather than adding one.

4. Skills. Net words: +5, paid for by Task 2.

   In `plugins/exloom/skills/review-complete/SKILL.md` replace

   ````text
   risky: an API, route or deployment surface, or five or more files
   ````

   with

   ````text
   risky: changes an HTTP route or API endpoint; the task guards against a harmful outcome
   ````

   In `plugins/exloom/skills/review-complete/SKILL.md` replace

   ````text
   risky security: auth, tenancy, secrets, crypto, a migration, a dependency, exloom's own settings
   ````

   with

   ````text
   risky security: a dependency manifest or a deserialization entry point; data migration; changes exloom's own settings; changes how git shows files; the task is about auth, secrets, permissions or crypto; the changed code touches auth, secrets or crypto
   ````

   In `plugins/exloom/skills/review-gate/SKILL.md` replace

   ````text
   risky: an API, route or deployment surface, or five or more files
   ````

   with

   ````text
   risky: changes an HTTP route or API endpoint; the task guards against a harmful outcome
   ````

   In `plugins/exloom/skills/review-gate/SKILL.md` replace

   ````text
   risky security: auth, tenancy, secrets, crypto, a migration, a dependency manifest, a deserialization entry point, exloom's own settings
   ````

   with

   ````text
   risky security: a dependency manifest or a deserialization entry point; data migration; changes exloom's own settings; changes how git shows files; the task is about auth, secrets, permissions or crypto; the changed code touches auth, secrets or crypto
   ````

   In `plugins/exloom/skills/review-gate/rationale.md` replace

   ````text
   A reviewer may note that a finding looks like one of a class; it may
   not demand a general fix. Fixing the instance and tracking the class in a ticket
   is a normal answer, not a lesser one. The alternative turns a one-line change
   into a predicate, a new method, a refactor and four test classes — all new
   unreviewed code that the next round then finds defects in. That is how a branch
   grows every round and never ships.
   ````

   with

   ````text
   A reviewer may note that a finding looks like one of a class; it may
   not demand a general fix. Fixing the instance and tracking the class in a ticket
   is a normal answer.
   ````

5. `README.md`, "Risk decides who reviews": the two risky rows become

   ```text
   | risky: changes an HTTP route or API endpoint; the task guards against a harmful outcome | L1 + adversarial |
   | risky security: a dependency manifest or a deserialization entry point; data migration; changes exloom's own settings; changes how git shows files; the task is about auth, secrets, permissions or crypto; the changed code touches auth, secrets or crypto | L1 + adversarial + security |
   ```

   and below the table:

   > Tests and documents alone are normal. A route is read from the changed lines, never from a folder name or the number of files: Spring, Micronaut and JAX-RS mappings, ASP.NET attributes and minimal-API maps, Express-style and Go router calls with a path, Flask and FastAPI decorators, Django URL entries, Rails route entries, and paths in an OpenAPI file. A route written through a project's own wrapper is not recognised. "The task guards against a harmful outcome" means the spec has a requirement of the form IF … THEN.

   In "Try it in two minutes", step 7: "Touch `auth/` or a migration" becomes "Change a sign-in check or add a migration".

6. `HOW-IT-WORKS.md`: replace the paragraph "How deep the review goes is not a question..." with "How deep the review goes is not a question. The **risk** is derived from the diff and the spec. A normal change gets L1; the rest get more:" and a table with the header `| Change | Adds |`, the two rows of step 5's first column, and the second column `the adversarial reviewer` and `the adversarial reviewer and the security auditor`.

**Validate:** `bash scripts/test-all.sh --only runs`, then `bash scripts/test-all.sh --only 'documents say what the code does|SURFACE|test-vs-source'`. Expected: no `FAIL`, exit 0. Both ceilings hold.

**Commit:** `plan:docs-match-code task-6: a route or endpoint definition is risky, and every risk table lists what is checked`

### Task 7: A pass on the second run says so

**Criteria:** F-001/R-8/AC-1, F-001/R-8/AC-2

**Files:** `plugins/exloom/scripts/record-tests.sh`, `plugins/exloom/hooks/lib.sh`, `plugins/exloom/README.md`, `plugins/exloom/HOW-IT-WORKS.md`, `scripts/test-exloom-runs.sh`

1. Write the failing tests in `scripts/test-exloom-runs.sh`, after `ok "...and says the first run failed" ...`:

   ```bash
   ok "F-001/R-8/AC-1 the record marks the second-run pass" "$(tail -1 "$V/tests.json" | grep -c '"exit":0,.*"retried":true')" "1"
   ok "F-001/R-8/AC-1 ...and the branch summary says it" "$(exloom_branch_summary $B | grep -c 'the tests passed on a second run after a failure')" "1"
   repo steady; choose quick-fix Yes; code src/a.txt; tests
   ok "F-001/R-8/AC-2 a first-run pass mentions no second run" "$(grep -c retried "$V/tests.json")$(exloom_branch_summary $B | grep -c 'second run')" "00"
   ```

2. In `record-tests.sh`: `HOW=""` on line 22 becomes `HOW=""; RE=""`; on line 25 `rc=0;` becomes `rc=0; RE=',"retried":true';`; the `printf` format ends `"left":"%s"%s}\n` and its last arguments are `"$LEFT" "$RE"`.

3. In `lib.sh`, the last `printf` of `exloom_branch_summary` becomes:

   ```bash
     printf '%s · %s review pass(es) · %s · %s%s\n' "$dur" "$(exloom_round_count "$cl" "$tip")" \
       "$(exloom_guarantees "$cl" "$tip" | awk -F'\t' '{printf "%s%s %s", (NR>1?", ":""), $1, $2}')" "$(_exloom_proved_count "$cl" "$tip" "$spec")" \
       "$([[ "$(_exloom_tests_line "$cl" "$tip")" == *'"retried":true'* ]] && printf ' · the tests passed on a second run after a failure')"
   ```

   In `exloom_render_report` (line 1467) the Tests format `at %s\n` becomes `at %s%s\n`, with the last argument, on the existing line, `"$([[ "$line" == *'"retried":true'* ]] && printf ', on a second run after a failure')"`. The G3 reason stays: PRINCIPLES.md lists it.

4. `README.md`, the bullet "Tests run on a clean commit", add: "A failed run is tried once more; when the second run passes, the record, the report and the branch summary say the tests passed on a second run after a failure." `HOW-IT-WORKS.md`, the paragraph "The **whole suite** is guarantee 3", add the same sentence.

**Validate:** `bash scripts/test-all.sh --only runs`. Expected: no `FAIL`, exit 0.

**Commit:** `plan:docs-match-code task-7: a test run that passed on its second try is recorded and reported as such`

### Task 8: Ignored keys in .exloom.yml are named

**Criteria:** F-001/R-9/AC-1, F-001/R-9/AC-2, F-001/R-17/AC-2

**Files:** `plugins/exloom/hooks/policy.sh`, `plugins/exloom/scripts/config.sh`, `plugins/exloom/skills/exloom/SKILL.md`, `plugins/exloom/skills/exloom-setup/SKILL.md`, `plugins/exloom/skills/review-gate/rationale.md`, `plugins/exloom/README.md`, `scripts/test-exloom-policy.sh`

1. Write the failing tests in `scripts/test-exloom-policy.sh`, after `ok "show prints both" ...`, which is renamed `"F-001/R-9/AC-2 show prints both options and no ignored key"`:

   ```bash
   cp .exloom.yml "$REG/clean.yml"
   printf '\nrisk:\n  - api\n  - routes\nproof: off\nrisk:\n  - more\n' >> .exloom.yml
   ok "F-001/R-9/AC-1 each ignored key is named once" "$(bash "$CFG" show | sed -n 's/^ignored	//p' | tr '\n' ' ')" "risk proof "
   ok "F-001/R-9/AC-1 ...and the options are shown as before" "$(bash "$CFG" show | grep -v '^ignored' | cut -f1 | tr '\n' ' ')$(bash "$CFG" show | sed -n 's/^test_command	//p')" "test_command headless_approval npm test"
   cp "$REG/clean.yml" .exloom.yml
   ok "F-001/R-17/AC-2 this repository's own file holds no ignored key" "$(cd "$HERE/.." && bash "$CFG" show | grep -c '^ignored')" "0"
   ```

   The `sed` patterns hold a real tab after `ignored` and `test_command`.

2. In `policy.sh`, `_exloom_cfg_parse`:
   - `_EXLOOM_CFG_ERR=""; _EXLOOM_CFG_OUT=""` gains `; _EXLOOM_CFG_IGN=""`.
   - the cache hit line gains `_EXLOOM_CFG_IGN="${_EXLOOM_CFGC_IGN[$ci]:-}"`.
   - `_exloom_cfg_done` gains `_EXLOOM_CFGC_IGN[$s]="$_EXLOOM_CFG_IGN";` beside the other three.
   - the retired-key line becomes:

     ```bash
     case " $_EXLOOM_CFG_RETIRED " in *" $key "*) skip=1; [[ " $_EXLOOM_CFG_IGN " == *" $key "* ]] || _EXLOOM_CFG_IGN+="${_EXLOOM_CFG_IGN:+ }$key"; continue ;; esac
     ```

3. In `config.sh`, `show` becomes:

   ```bash
     show) _load; printf 'test_command\t%s\nheadless_approval\t%s\n' "${TC:-(none)}" "$HA"
       for k in ${_EXLOOM_CFG_IGN:-}; do printf 'ignored\t%s\n' "$k"; done ;;
   ```

4. Skills. Net words: -2.

   In `plugins/exloom/skills/exloom/SKILL.md` replace

   ````text
   print them as tables and stop
   ````

   with

   ````text
   print them as tables, naming each `ignored` key, and stop
   ````

   In `plugins/exloom/skills/exloom-setup/SKILL.md` replace

   ````text
   Otherwise show both options and their values.
   ````

   with

   ````text
   Otherwise show both options, and name each `ignored` key: this exloom does not read it.
   ````

   In `plugins/exloom/skills/review-gate/rationale.md` replace

   ````text
   If you find yourself enforcing something the gate does not ask for, stop.
   Self-imposed process is the most common cause of a branch that will not
   converge, and it is invisible in the checklist afterwards.
   ````

   with

   ````text
   If you find yourself enforcing something the gate does not ask for, stop.
   Self-imposed process is why branches do not converge.
   ````

5. `README.md`, "Everything else is fixed": after "is ignored, with the lines beneath it" add "; `/exloom status` and `/exloom-setup` name each one they find".

**Validate:** `bash scripts/test-exloom-policy.sh`, then `bash scripts/test-all.sh --only runs`. Expected: no `FAIL`, exit 0.

**Commit:** `plan:docs-match-code task-8: the configuration names each key this version ignores`

### Task 9: The builder of a bug fix is told to follow exloom:fixing-bugs

**Criteria:** F-001/R-12/AC-1, F-001/R-12/AC-2

**Files:** `plugins/exloom/hooks/run-step.sh`, `plugins/exloom/workflows/run.js`, `scripts/test-exloom-runs.sh`

1. Write the failing tests at the end of the section "the run script's steps are filled in by a hook" in `scripts/test-exloom-runs.sh`. The test image has no JavaScript runtime, so the prompt is checked in the script's text.

   ```bash
   repo wt1; choose work-type "Bug fix"
   ok "F-001/R-12/AC-1 the step says the work is a bug fix" "$(step exloom:step-next '{"step":"pending"}' | f work_type)" "bug fix"
   repo wt2; choose work-type "New feature"
   ok "F-001/R-12/AC-2 ...or a new feature" "$(step exloom:step-next '{"step":"pending"}' | f work_type)" "new feature"
   ok "F-001/R-12/AC-1 the builder's prompt names the skill and its three steps for a bug fix" "$(grep -c "work_type === 'bug fix'.*exloom:fixing-bugs.*reproduce.*failing test first.*commit the test and the fix together" "$X/workflows/run.js")" "1"
   ok "F-001/R-12/AC-2 ...and no other line of the run names it" "$(grep -c 'exloom:fixing-bugs' "$X/workflows/run.js")" "1"
   ```

2. In `run-step.sh`, `_next_json`, add to the final `printf`, after `\"plan\":\"$(_js "$plan")\",`: `\"work_type\":\"$(exloom_work_type "$CL" "$tip" 0)\",`.

3. In `run.js`, `NEXT` gains `work_type: str,` after `task_title: str,`. In `buildTask`, after `const what = ...`:

   ```js
   const bug = n.work_type === 'bug fix' ? '\nThis is a bug fix: load the skill exloom:fixing-bugs with the Skill tool and follow its steps 1 to 4: reproduce the bug, write the failing test first, and commit the test and the fix together. Put the root-cause line in the commit message.' : ''
   ```

   and the prompt starts `${what}${bug}${asked(...`. The root cause goes in the commit message because a builder may not edit `.claude/reviews`.

Docs affected: none; HOW-IT-WORKS already says a bug fix follows `exloom:fixing-bugs`.

**Validate:** `bash scripts/test-all.sh --only runs`, and where `node` is installed `node --check --input-type=module < plugins/exloom/workflows/run.js` reports nothing new compared with the same command on `git show HEAD:plugins/exloom/workflows/run.js`. Expected: no `FAIL`, exit 0; the code count is at most 4319.

**Commit:** `plan:docs-match-code task-9: the builder of a bug fix follows exloom:fixing-bugs`

### Task 10: The start of a branch is described as it is

**Criteria:** F-001/R-13/AC-1, F-001/R-13/AC-2

**Files:** `plugins/exloom/HOW-IT-WORKS.md`, `plugins/exloom/skills/exloom/SKILL.md`, `plugins/exloom/skills/using-exloom/SKILL.md`, `plugins/exloom/skills/using-exloom/worked-example.md`, `scripts/test-exloom-gate.sh`

1. Write the failing tests in `scripts/test-exloom-gate.sh`, at the end of the section "the documents say what the code does" (it defines `XR`, `RDM` and `HIW`):

   ```bash
   INITQ="$(grep '^| `init` |' "$XR/skills/exloom/SKILL.md" | grep -oE '`[^`]*branch <branch>\?`' | sort -u | grep -c .)"
   HOWQ="$(awk '/^## .*questions when a branch starts/{h=1; next} /^## /{h=0} h && /^\| \*\*/' "$HIW")"
   ok "F-001/R-13/AC-1 HOW-IT-WORKS lists as many start questions as the skill asks" "$(grep -c . <<< "$HOWQ")" "$INITQ"
   ok "F-001/R-13/AC-1 ...the prove question among them" "$(grep -c 'Prove a test catches the change?' <<< "$HOWQ")" "1"
   ok "F-001/R-13/AC-1 ...and both documents give that number" "$INITQ $(grep -c '^## Up to six questions when a branch starts' "$HIW")$(grep -c 'asks up to six things' "$XR/skills/using-exloom/SKILL.md")" "6 11"
   SN="$(sed -nE 's/.*as `\/exloom-setup` step ([0-9]+) does.*/\1/p' "$XR/skills/exloom/SKILL.md" | head -1)"
   ok "F-001/R-13/AC-2 the /exloom-setup step the skill names pins the test command" "$(grep -c "^## $SN\. The test command" "$XR/skills/exloom-setup/SKILL.md")" "1"
   ```

2. Skills. Net words: +3.

   In `plugins/exloom/skills/exloom/SKILL.md` replace

   ````text
   as `/exloom-setup` step 2 does
   ````

   with

   ````text
   as `/exloom-setup` step 1 does
   ````

   In `plugins/exloom/skills/using-exloom/SKILL.md` replace

   ````text
   At the start it asks four things in one dialog: is this a quick fix, what kind of work it is, whether to review each task, and whether to run or waive the smoke test.
   ````

   with

   ````text
   At the start it asks up to six things: quick fix or not, the kind of work, when to review, whether to run the app, where to build, and whether to prove the tests (for a feature, with the spec approval).
   ````

   In `plugins/exloom/skills/using-exloom/worked-example.md` replace

   ````text
   Then one dialog, three questions, each with a recommended option marked:
   ````

   with

   ````text
   Then the start questions, three of them here:
   ````

3. `HOW-IT-WORKS.md`:
   - The heading becomes "## Up to six questions when a branch starts".
   - "**Run the app once before review?**" row becomes: "Skip it (recommended unless a screen changes): only the automated tests run, and the record says so. Run it: after the tests pass the change is started and used once, and the result is recorded".
   - Add the last row: `| **Prove a test catches the change?** | Asked here for a bug fix or a quick fix, with the spec approval for a new feature, and not for a change to existing code. Prove it: the tests are rerun without the change to show they catch it. Skip it: only a risky change is proved |`.
   - In the steps table, "then the four start questions" becomes "then the start questions".

**Validate:** `bash scripts/test-all.sh --only 'documents say what the code does|docs describe the plugin'`. Expected: no `FAIL`, exit 0.

**Commit:** `plan:docs-match-code task-10: the start questions and the setup step are described as they are`

### Task 11: The review is described as it runs

**Criteria:** F-001/R-14/AC-1

**Files:** `plugins/exloom/README.md`, `plugins/exloom/HOW-IT-WORKS.md`, `plugins/exloom/skills/review-complete/SKILL.md`, `plugins/exloom/skills/review-gate/rationale.md`, `plugins/exloom/skills/using-exloom/SKILL.md`, `plugins/exloom/skills/harden/SKILL.md`, `plugins/exloom/agents/adversarial-reviewer.md`, `scripts/test-exloom-gate.sh`

1. Write the failing tests in `scripts/test-exloom-gate.sh`, at the end of the section "the documents say what the code does":

   ```bash
   RCS="$XR/skills/review-complete/SKILL.md"; UXS="$XR/skills/using-exloom/SKILL.md"; HDS="$XR/skills/harden/SKILL.md"
   for d in "$RDM" "$HIW" "$RCS" "$UXS"; do
     ok "F-001/R-14/AC-1 ${d#"$XR"/}: the others run alongside L1, and again when risky code changes" "$(grep -qiE 'alongside .?(L1|l1-reviewer)' "$d" && echo a)$(grep -qE 'again when a later commit changes( the)? risky code' "$d" && echo b)" "ab"
     ok "F-001/R-14/AC-1 ${d#"$XR"/}: a HIGH pre-existing security finding is asked of the person" "$(grep -qE 'HIGH pre-existing finding of the security auditor is asked of the person' "$d" && echo yes)" "yes"
   done
   for d in "$RDM" "$HIW" "$HDS"; do
     ok "F-001/R-14/AC-1 ${d#"$XR"/}: no spec reviewer on a branch that already has code" "$(grep -c 'does not run on a branch that already has code' "$d")" "1"
   done
   ok "F-001/R-14/AC-1 nothing says those reviewers wait for L1 or run only once" "$(grep -rlE "with L1's findings|after L1 passes|both run once|follow with its findings" "$RDM" "$HIW" "$XR/skills" "$XR/agents" | grep -c .)" "0"
   ```

2. Skills and agent. Net words: -8.

   In `plugins/exloom/skills/review-complete/SKILL.md` replace

   ````text
   `l1-reviewer` reads the whole branch first. The others follow with its findings, so they do not report them again. A reviewer
   ````

   with

   ````text
   The others run alongside `l1-reviewer`, and are asked again when a later commit changes risky code. A reviewer
   ````

   In `plugins/exloom/skills/review-complete/SKILL.md` replace

   ````text
   Advisory, out-of-scope and pre-existing findings are listed in the pull request note under "Found, not changed by this branch": no decision, no round, no fix.
   ````

   with

   ````text
   Advisory and pre-existing findings are listed in the pull request note under "Found, not changed here", with no decision or fix. Only a HIGH pre-existing finding of the security auditor is asked of the person.
   ````

   In `plugins/exloom/skills/using-exloom/SKILL.md` replace

   ````text
   both run once, after L1.
   ````

   with

   ````text
   both run alongside L1, and again when a later commit changes risky code. A HIGH pre-existing finding of the security auditor is asked of the person.
   ````

   In `plugins/exloom/skills/harden/SKILL.md` replace

   ````text
   It reviews the spec, asks the person to approve it, and names what is still owed.
   ````

   with

   ````text
   It asks the person to approve the spec and names what is still owed. The spec reviewer does not run on a branch that already has code.
   ````

   In `plugins/exloom/agents/adversarial-reviewer.md` replace

   ````text
   Used by /exloom once, after L1 passes;
   ````

   with

   ````text
   Used by /exloom alongside L1;
   ````

   In `plugins/exloom/skills/harden/SKILL.md` replace

   ````text
   Do not describe intentions the code does not have, and do not change the code while writing it: gaps become review findings or tickets.
   ````

   with

   ````text
   Describe only what the code does, and do not change it: gaps become findings or tickets.
   ````

   In `plugins/exloom/skills/review-gate/rationale.md` replace

   ````text
   Requiring simultaneity means N reviewers chase a
   target that moves every time one of them is answered — the probability that all
   N are satisfied at one commit falls off a cliff as N grows, and each fix resets
   the ones that were already happy. The decomposition is principled rather than a
   cost compromise: L1 is about
   ````

   with

   ````text
   Requiring simultaneity means N reviewers chase a
   target that moves every time one of them is answered. L1 is about
   ````

3. `README.md`:
   - Below the risk table: "**L1 must cover the code you push.** The adversarial and security reviewers run alongside L1, must have approved on the branch, and are asked again when a later commit changes risky code."
   - The spec reviewer paragraph: after "runs once, and gates nothing" add ". It does not run on a branch that already has code, so `/harden` goes without it".
   - "Advisory, out-of-scope and pre-existing findings are listed in the pull request note and never start another round." gains "Only a HIGH pre-existing finding of the security auditor is asked of the person."
   - In the bullet "The pull request says what was checked", nothing changes.
   - "11 agents": "`adversarial-reviewer` and `security-auditor` once, when the risk calls for them" becomes "`adversarial-reviewer` and `security-auditor` alongside it, when the risk calls for them"; `spec-reviewer` keeps its text.
   - "Adversarial approval is bounded": "so commits landing after it are not seen by it" becomes "so a later commit that changes no risky code is not seen by it".

4. `HOW-IT-WORKS.md`:
   - After "`/harden` recovers the spec from the diff and the person approves it" add ". The spec reviewer does not run on a branch that already has code".
   - The `review` row: "the run dispatches L1, then the others with L1's findings." becomes "the run dispatches every required reviewer at once, the others alongside L1; they are asked again when a later commit changes risky code."
   - The `accept` row gains: "A HIGH pre-existing finding of the security auditor is asked of the person here too".

   Where two edits put the same phrase in one file twice, keep one: the third test expects one.

**Validate:** `bash scripts/test-all.sh --only 'documents say what the code does|advisory and old-code|spec review is advice'`. Expected: no `FAIL`, exit 0.

**Commit:** `plan:docs-match-code task-11: the documents describe the review as it runs`

### Task 12: The tests, the proof and the smoke test are described as they run

**Criteria:** F-001/R-15/AC-1, F-001/R-15/AC-2

**Files:** `plugins/exloom/README.md`, `plugins/exloom/HOW-IT-WORKS.md`, `plugins/exloom/skills/review-gate/SKILL.md`, `plugins/exloom/skills/review-gate/rationale.md`, `plugins/exloom/skills/smoke-test/SKILL.md`, `plugins/exloom/skills/using-exloom/SKILL.md`, `scripts/test-exloom-gate.sh`

1. Write the failing tests in `scripts/test-exloom-gate.sh`, at the end of the section "the documents say what the code does":

   ```bash
   MISS=""; for r in $(grep -oE '_receipt(_early)? [A-Z_]+' "$XR/scripts/prove-change-is-tested.sh" | awk '{print $2}' | sort -u); do grep -qF "\`$r\`" "$RDM" || MISS="$MISS $r"; done
   ok "F-001/R-15/AC-1 the README lists every result the proof can record" "$MISS" ""
   ok "F-001/R-15/AC-1 ...the 120-second cap, and no tests owned by CI" "$(grep -c '120 seconds' "$RDM") $(grep -c 'owned by CI' "$RDM")" "1 0"
   ok "F-001/R-15/AC-1 ...and when the proof is owed" "$(grep -c 'owed on every risky change, whatever was answered at the start, and on any change where the person answered `Prove it`' "$RDM")" "1"
   for d in "$RDM" "$HIW" "$XR/skills/review-gate/SKILL.md" "$XR/skills/smoke-test/SKILL.md" "$XR/skills/using-exloom/SKILL.md"; do
     ok "F-001/R-15/AC-2 ${d#"$XR"/}: when the smoke test is recommended and skipped, and what follows a failure" \
        "$(grep -qE 'recommended only when a screen changes' "$d" && echo a)$(grep -qE 'skipped when only tests or docs changed' "$d" && echo b)$(grep -qE 'fixed and committed, and the review then covers that commit' "$d" && echo c)" "abc"
   done
   ok "F-001/R-15/AC-2 nothing says it runs on every branch or cannot reopen a review" "$(grep -lE 'Both run on every branch|cannot reopen a review|none of them can reopen a review' "$RDM" "$HIW" "$XR"/skills/*/SKILL.md | grep -c .)" "0"
   ```

2. Skills. Net words: -4.

   In `plugins/exloom/skills/review-gate/rationale.md` delete:

   ````text
   Mixing the two is what gets a review protocol abandoned. Scale ceremony with
   blast radius and every small change pays for a spec; scale depth with the
   answer and a migration can be labelled a quick fix.
   ````

   with the blank line above it.

   In `plugins/exloom/skills/review-gate/SKILL.md` replace

   ````text
   The smoke test is skipped only when the person chose `Skip it`.
   ````

   with

   ````text
   The smoke test is recommended only when a screen changes, and skipped when only tests or docs changed or the person chose `Skip it`.
   ````

   In `plugins/exloom/skills/review-gate/SKILL.md` replace

   ````text
   recorded by `record-smoke.sh`. Nothing is committed for it.
   ````

   with

   ````text
   recorded by `record-smoke.sh`. A failure is fixed and committed, and the review then covers that commit.
   ````

   In `plugins/exloom/skills/smoke-test/SKILL.md` replace

   ````text
   It runs once per branch, before the review, so a problem it finds is fixed before any reviewer reads the code. It is recorded
   ````

   with

   ````text
   It is recommended only when a screen changes, and skipped when only tests or docs changed. It runs before the review: a failure is fixed and committed, and the review then covers that commit. It is recorded
   ````

   In `plugins/exloom/skills/using-exloom/SKILL.md` replace

   ````text
   A smoke test and a proof are optional, off unless the repository switched them on.
   ````

   with

   ````text
   A risky change, or the answer `Prove it`, also needs the proof. The smoke test is recommended only when a screen changes and skipped when only tests or docs changed; a failure is fixed and committed, and the review then covers that commit.
   ````

   In `plugins/exloom/skills/review-gate/rationale.md` replace

   ````text
   Hence the shape: every change gets an L1 review and a real smoke test — booted
   system, executed user action, observed result — run before the review, so what it
   finds is fixed before a reviewer reads the code.
   ````

   with

   ````text
   Hence the shape: every change gets an L1 review, and a change to a screen a real
   smoke test before it, so what it finds is fixed before a reviewer reads the code.
   ````

   In `plugins/exloom/skills/review-gate/rationale.md` replace

   ````text
   A spec written before the code is a guess. One recovered from code that runs and
   passes its tests describes something real — which makes it the better review of
   the two, not a salvage operation.
   ````

   with

   ````text
   A spec recovered from code that runs and passes its tests describes something real.
   ````

3. `README.md`:
   - Row G3, column "Met by": delete "; or tests owned by CI". Add below the table: "The tests guarantee is met only by the pinned command."
   - "Both run on every branch. The smoke test is skipped only when..." becomes "The proof runs where it is owed. The smoke test is recommended only when a screen changes, and is skipped when only tests or docs changed or the person answers "Skip it" at the start, which the record says."
   - The smoke bullet, from "Nothing is committed for it" on, becomes: "A failure is fixed and committed, and the review then covers that commit; it is tried three times at most, and a run that still fails is shown in the report and holds nothing up."
   - "the smoke test runs unless a person skips it" becomes "the smoke test runs unless a person skips it or only tests or docs changed".
   - "Tests, the proof and the smoke test commit nothing" stays true and stays.
   - Add to the list of results:

     ```text
     - `VOID`: the tests fail at the base already, so the runs cannot be compared.
     - `NOT_RUN`: the proof did not run to an end. When exloom cannot narrow to the changed tests it runs the whole suite, and stops each such run after 120 seconds.
     - `PROOF_ERROR`: without the change the tests stop on an error instead of failing an assertion, so nothing is shown.
     ```

     These follow lines 318, 606 and 715 of `prove-change-is-tested.sh`.

4. `HOW-IT-WORKS.md`:
   - The `smoke` row: "`/smoke-test`, once the tests pass and before the review. It is recommended only when a screen changes, and skipped when only tests or docs changed. A failure is fixed and committed, and the review then covers that commit; three tries at most, after which it is reported, not a stop".
   - "Tests, the smoke test and the proof commit no code, so none of them can reopen a review." becomes "Running the tests, the smoke test or the proof commits no code. The smoke test comes before the review so that a fix it leads to is reviewed with the rest."
   - After the sentence on the retried whole suite (`selection_source: fallback`) add: "When there is nothing to narrow to, the whole suite is all the proof has; each run of it is stopped after 120 seconds and the result is then `NOT_RUN`."

**Validate:** `bash scripts/test-all.sh --only 'documents say what the code does|whole suite runs'`. Expected: no `FAIL`, exit 0.

**Commit:** `plan:docs-match-code task-12: the documents describe the tests, the proof and the smoke test as they run`

### Task 13: The bypass names its two hooks, and the whole suite passes

**Criteria:** F-001/R-16/AC-1, F-001/R-16/AC-2, F-001/R-17/AC-1

**Files:** `plugins/exloom/README.md`, `plugins/exloom/HOW-IT-WORKS.md`, `scripts/test-exloom-gate.sh`

1. Write the failing tests in `scripts/test-exloom-gate.sh`, at the end of the section "the documents say what the code does":

   ```bash
   BYP="$(cd "$HOOKS_ABS" && grep -lF 'EXLOOM_REVIEW_SKIP:-0' *.sh | tr '\n' ' ')"
   ok "F-001/R-16/AC-2 two hooks honour the bypass" "$BYP" "block-unverified-push.sh protect-verdicts.sh "
   for d in "$RDM" "$HIW"; do
     ok "F-001/R-16/AC-1 ${d#"$XR"/} names them and says the rest keep running" "$(for h in $BYP; do grep -qF "\`$h\`" "$d" && printf y; done)$(grep -qF 'The other hooks keep running' "$d" && printf y)$(grep -c 'turns them off' "$d")" "yyy0"
   done
   ```

2. In both files, in the paragraph that starts "The gate is not enforcement" (README) or "This is not enforcement" (HOW-IT-WORKS), replace "and `EXLOOM_REVIEW_SKIP=1` turns them off." with:

   > and `EXLOOM_REVIEW_SKIP=1` turns off two of them: the push gate (`block-unverified-push.sh`) and the guard on hand-written records (`protect-verdicts.sh`). The other hooks keep running.

   README, "Emergency bypass": "It is honoured unconditionally" becomes "Those two hooks honour it unconditionally".

3. Run the whole suite. F-001/R-17/AC-1 is its sections "exloom has nothing PRINCIPLES.md does not list" and "exloom does not grow".

**Validate:**

```bash
bash scripts/test-all.sh
git diff v7.3.2 --stat -- plugins/exloom/PRINCIPLES.md plugins/exloom/.claude-plugin/plugin.json .exloom.yml
git diff origin/main -- scripts/test-exloom-gate.sh | grep -E '^[+-].*(grow_now|grow_then|INS=|CODE=)'
```

Expected: the suite exits 0 with no `FAIL`; the other two print nothing that this branch changed.

**Commit:** `plan:docs-match-code task-13: the documents name the two hooks the bypass turns off`

## Review Checklist

- [ ] Every criterion ref appears in a test name.
- [ ] `git diff origin/main` touches neither `PRINCIPLES.md`, the ceilings, `plugin.json` nor `.exloom.yml`.
- [ ] Code is at most 4319 lines and instructions at most 30948 words, at every commit.
- [ ] No new question, setting, step that stops for a person, or `met`/`accepted` wording.
- [ ] `Skip it` appears in no condition that meets a guarantee.
- [ ] `_exloom_headless_ok` is false for every `CLAUDE_CODE_ENTRYPOINT` that does not start with `sdk-`.
- [ ] `_only_reads` still refuses redirects, substitutions, `&`, `||`, newlines and `--output`.
- [ ] The reasons in the four risk tables equal the `_sec` and `_risky` calls.
- [ ] No session link or attribution line in any commit or file.

## Deviation Log

| Task | Planned | Done instead | Why |
|---|---|---|---|
