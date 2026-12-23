# exloom

**Guided team development for Claude Code: from an idea to a reviewed, tested push.**

## Why exloom exists

An AI coding assistant will write a feature in minutes and tell you it is done. For one person working alone, that is enough: they asked for it, they watched it happen, and they decide whether to trust it.

A team is different. The person who reviews the pull request, the lead who signs it off and the developer who picks the code up next month were not in that conversation. They need answers the code alone does not give:

- What was actually asked for, and did a person agree to it?
- Was the code reviewed by something other than the assistant that wrote it?
- Do the tests pass on the code that is being pushed, not on an earlier version?
- If a problem was found and left in, who decided that?

Today those answers are usually "the assistant said so". exloom's idea is simple: **the assistant's word is not evidence; a recorded event is.**

So exloom splits the work in two.

**People decide what only people can decide.** What to build (the spec), and what to do about a problem the review could not get fixed. Each decision is a click in a dialog, and exloom records the click itself. A sentence the assistant writes in a file does not count.

**Everything else runs without anyone watching.** After the spec is approved, a fixed script plans the work, builds it task by task, runs the tests, sends the result to independent reviewer agents and has their findings fixed. The order of those steps is in the script, not in instructions the assistant may or may not follow, and each result is written down by exloom, never by the agent that produced it.

**Then the push is checked.** Before code leaves the developer's machine, exloom looks for three records: a person approved the spec, the final code was reviewed, and the tests passed on that code. If one is missing, the push is refused with the reason.

What the team gets is one page per branch, in the pull request, that says what was asked for, what each reviewer checked and found, what was fixed, and what a person chose to accept. Nobody has to take the assistant's word, or the author's.

That is the difference from the many good tools that help one developer go faster. They make the assistant more capable. exloom makes its work something a team can verify.

## How it is built

Most assistant workflows are written as instructions: pages of text telling the assistant to plan first, then test, then ask for a review. They work as long as the assistant follows them, and nothing notices when it skips one. Earlier versions of exloom were built that way too, and that is where they failed.

exloom now has three parts, each doing the one thing it is suited to:

| Part | What it is | What it does |
|---|---|---|
| The conversation | one short skill, `/exloom` | Talks with the person: the questions at the start, the spec, the approval, and any decision on a finding. Nothing else. |
| The run | a script (`workflows/run.js`) | Holds the order of the steps as code: plan, build each task, tests, review, fix, up to three rounds. It asks exloom "what is next?", starts the agent for that step, and repeats. An agent does its one step and cannot choose the next. |
| The records and the gate | shell hooks that Claude Code runs itself | Write down each result as it happens (a person's click, a reviewer's verdict, a test run) and check those records before a push. The assistant cannot write these records, and a hook refuses if it tries. |

Four things follow from that:

- **A step cannot be skipped by persuasion.** The script decides what runs next, from the records, not from what an agent says it did.
- **Nobody marks their own work.** The agent that builds does not review; a reviewer returns a verdict and a hook records it; the test result is the command's exit code, not a sentence.
- **A person is needed twice, not throughout.** At the start: the questions and the spec approval. At the end: any decision still open. In between the run never asks. It does all the work it can first (the other reviewers, the fixes, the proof, the rest of the plan), then ends either ready to push or with every open decision together, so the developer can leave it running.
- **Only the run does the run's work.** A session that tries to start the builder, planner, fixer or a code reviewer by hand is refused and told to put what it wants under `## Instructions` in the checklist and run `/exloom`. A review started by hand would be paid for and never counted.

## What it does

On a feature branch, `/exloom` asks the person its few questions, then runs each step until the branch is ready or a person has to decide:

1. **Brainstorm and spec** — the request becomes a spec with numbered requirements and acceptance criteria. A change to existing code gets a short change note; a bug fix starts from a failing test.
2. **Plan** — a step-by-step plan someone other than its author can execute.
3. **Build** — one task at a time, one commit each. The builder and the reviewer work from the same checklist (`shared/code-checks.md`), and the tests a task changed run as soon as it is built.
4. **Tests** — the pinned test command runs on the committed code, before the review. A risky change, and any change where the person answered `Prove it`, also gets the proof (the tests are rerun without the change to show they catch it), and the app is run once unless the person skipped it or only tests or docs changed.
5. **Review** — the whole branch is reviewed once against the code, the spec and its design, a large branch in parts; a fixer agent fixes only what is reported, its tests run, and the reviewer checks the fix before the full suite runs again; and after three fix rounds a person decides what is left, once everything else is done. A security reviewer's medium finding is fixed like a high one, and a finding where one tenant or user reaches another's data is never treated as minor.
6. **Push** — allowed once three guarantees hold.

The steps are guidance a model follows. The last one is enforced: when a repository opts in, the Claude Code harness, not the model, refuses the push until a person approved the spec, the final code was reviewed, and the tests pass. Each is read from a recorded event, so a reviewer, a lead or the next developer can see what was asked for, what was built and what a person accepted, without taking the author's word for it.

## Requirements

- **Claude Code 2.1.353 or later** (`claude --version`), with the Workflow tool on ("Dynamic workflows" in `/config`).
- **Git.** The gate binds evidence to commits, so it needs history to check.
- **Bash.** On Windows, Claude Code runs plugin hooks through Git Bash. If you run the proof or lint scripts by hand, use Git Bash rather than WSL or PowerShell.
- **`jq` or `python3`**, for the full gate and for the run. Either one is enough; a `python` with neither beside it is not. Without `python3` the proof cannot count criteria or read test reports. Without either, the push block still works but falls back to coarse text matching, which can occasionally over-block a benign command that mentions `git push`. Git Bash bundles neither: install one.

Optional, and not bundled: a **Playwright** browser plugin lets exloom look at a screen when it themes a new project or compares a result with its mock, and **Context7** lets it check current library versions when it starts a project. With neither installed, exloom says what it did not check and carries on.

## Install

```
/plugin marketplace add https://github.com/Expeed-Software/exloom
/plugin install exloom@exloom
```

Or from a terminal: `claude plugin marketplace add https://github.com/Expeed-Software/exloom`, then `claude plugin install exloom@exloom`.

Updating requires a session restart, not just a reload — hooks are read at session start.

## Quick start

1. `/exloom-setup` — once per repository: turns the gate on, pins your test command, and commits the settings.
2. `/exloom` — on any feature branch: runs the next step (spec, plan, build, tests, review, fix) until the branch can be pushed. `/exloom status` prints where it stands in one line.

[How it works](HOW-IT-WORKS.md) has the start questions and every step `/exloom` runs, for when you want to run one yourself. [Roadmap](ROADMAP.md) says what comes after 7.0.

## What the gate actually verifies

Three guarantees, and nothing else:

| | Guarantee | Met by | A person may accept instead |
|---|---|---|---|
| G1 | A person approved the spec | their click on the approval question, for the spec as it is now | no. A quick fix, a bug fix and a change to existing code need none |
| G2 | The final code was reviewed | each required reviewer's own recorded APPROVED; L1's must cover the pushed code | yes, one click per open finding |
| G3 | The tests pass | the pinned test command, run by `record-tests.sh` on the committed code, exit 0 | only "no test is proved to catch the change", by click |

The tests guarantee is met only by the pinned command.

The report in `.claude/reviews/<branch>.md` prints each as **met**, **accepted** or **not met**, with the reason. Under **Review** it lists every finding with where it stands now (fixed, accepted by a person, open or noted), and each reviewer's own account of what it checked. A branch with an accepted finding does not read the same as a clean one.

**Nothing the session writes counts.** Every guarantee is read from a recorded event:

- **A person's answer is their click.** A hook records the option chosen in the question dialog, stamped with the branch. A line in the checklist, a typed sentence, or an answer the agent filled in is not read.
- **A reviewer's verdict is its own.** When a reviewer subagent completes, a hook writes `.claude/reviews/<branch>.verdicts/<agent>.json` naming the commit it saw and the verdict it reached. Another hook refuses to let that file be written by hand.
- **A finding stays open** until a verify pass marks it addressed or a person accepts it. A fresh review that does not mention it does not close it, and neither does a second run at the same commit.
- **Leftover files are a person's call.** Well-known generated folders (`node_modules`, `.venv`, `*.egg-info`, build output and the like) are ignored. For any other untracked path the builder calls generated, the run carries on without committing it and exloom asks a person at the end, records the click, and lists the path in the checklist under **Left out of git**. The project's `.gitignore` is never touched.
- **Records only grow.** They are mirrored outside the working tree; one deleted or cut back blocks the push.
- **Tests run on a clean commit.** `record-tests.sh` refuses uncommitted work, so the result belongs to the code that is pushed. A failed run is tried once more; when the second run passes, the record, the report and the branch summary say the tests passed on a second run after a failure. A test command changed on the branch needs the person's yes again, and it is asked before the run starts. The same command moved from the exloom 6 file into `.exloom.yml` is not a change and asks nothing.

### Risk decides who reviews

Derived from the diff, never declared, never lowered:

| Change | Reviewers |
|---|---|
| normal | L1 |
| risky: changes an HTTP route or API endpoint; the task guards against a harmful outcome | L1 + adversarial |
| risky security: a dependency manifest or a deserialization entry point; data migration; changes exloom's own settings; changes how git shows files; the task is about auth, secrets, permissions or crypto; the changed code touches auth, secrets or crypto | L1 + adversarial + security |

Tests and documents alone are normal. A route is read from the changed lines, never from a folder name or the number of files: Spring, Micronaut and JAX-RS mappings, ASP.NET attributes and minimal-API maps, Express-style and Go router calls with a path, Flask and FastAPI decorators, Django URL entries, Rails route entries, and paths in an OpenAPI file. A route written through a project's own wrapper is not recognised. "The task guards against a harmful outcome" means the spec has a requirement of the form IF … THEN.

**L1 must cover the code you push.** The adversarial and security reviewers run alongside L1, must have approved on the branch, and are asked again when a later commit changes risky code.

### Several features at once

Once the spec is approved, the rest is a job, and a job has its own folder: a git worktree beside the repository (`<repo>.worktrees/<branch>`), so the session's folder goes back to the main line and the next feature can start while the first is built. Each job's agents are placed in its folder by a hook, and its records are written there. A job that needs a person says which branch is asking; `/exloom status` lists the jobs. Jobs live in the session: closing it pauses them, and `/exloom` picks each up from its committed records. `/review-cleanup` removes the worktree of a merged branch. Files git ignores but a job needs, such as `.env`, are copied when a committed `.worktreeinclude` lists them.  Answering "This folder" at the start keeps one job at a time in the session's folder.

### The proof and the smoke test

The proof runs where it is owed. The smoke test is recommended only when a screen changes, and is skipped when only tests or docs changed or the person answers "Skip it" at the start, which the record says.

- **The proof is an experiment.** `prove-change-is-tested.sh` runs your tests at the base commit, then at the base with your tests added, then with change and tests together. If your tests pass without your change, they do not test it. The report says `n of m criteria proved`; tests that cannot even load without the change prove nothing and count as zero. It is owed on every risky change, whatever was answered at the start, and on any change where the person answered `Prove it`. Where it is owed and nothing is proved, the push waits until a person says to ship it.
- **The smoke test** runs once, before the review: the command and what it printed, recorded by `record-smoke.sh`. A failure is fixed and committed, and the review then covers that commit; it is tried three times at most, and a run that still fails is shown in the report and holds nothing up.

### What the reviewers can and cannot do

The four reviewers — L1, adversarial, security and spec — have no file-editing tools. That is a narrower claim than read-only: they keep `Bash` because a review reads history with `git`, and `Bash` can write. What they cannot do is create a worktree; a hook refuses it by agent type and names `git diff` and `git show` instead.

A reviewer is dispatched, never resumed. Messaging one is refused, because a resumed reviewer carries its own earlier verdict and the session's framing into the next pass. A verify pass is a fresh dispatch.

The spec reviewer is advisory: it reads the spec and the code but never the conversation, reports under `## Spec review`, runs once, and gates nothing. It does not run on a branch that already has code, so `/harden` goes without it.

## Turn on the gate

Run `/exloom-setup` once: it pins and dry-runs the test command and checks that review files are not git-ignored.

**Per branch.** The first `/exloom` on a branch counts as a yes once the repository is set up; before that it asks "Use exloom on this branch?". A yes commits the branch's checklist, which is what the hooks read, so every later session on that branch behaves the same. A branch with no checklist is never gated. In a set-up repository the review records are guarded on every branch.

The gate is not enforcement. It is hooks in the developer's own session, and `EXLOOM_REVIEW_SKIP=1` turns off two of them: the push gate (`block-unverified-push.sh`) and the guard on hand-written records (`protect-verdicts.sh`). The other hooks keep running. What actually stops an unreviewed change from merging is CI and branch protection; the gate's job is to produce the evidence those checks can read.

It applies to **feature branches only**: work committed directly to `main`, `master`, `dev` or `develop` is not gated, so start on a branch.

`.exloom.yml` holds two options, written by `/exloom-setup`. exloom reads the committed file only.

| Option | Default | Effect |
|---|---|---|
| `test_command` | none | the command `record-tests.sh` runs; a change to it waits for a person's yes |
| `headless_approval` | false | a run with no person present may stand in for the spec approval, recorded as accepted; read from the main line |

Everything else is fixed: the tests run here on every branch, with a time limit of twice their last passing run and at least an hour; the proof runs on every risky change and wherever the person answered `Prove it`; the smoke test runs unless a person skips it or only tests or docs changed; three fix rounds; the pull request ends with what exloom checked. A key from exloom 7.0 (`mandatory`, `ci`, `proof`, `risk` and the rest) is ignored, with the lines beneath it; `/exloom status` and `/exloom-setup` name each one they find. Any other unknown key or a bad value blocks the push. A repository with option files from exloom 6 (`.claude/exloom-*`) is stopped until `/exloom-setup` converts them.

Pin `test_command` in every repo. Auto-detection guesses, and for some stacks the guess hangs or tests nothing:

| Stack | Pinned command |
|---|---|
| Angular | `./node_modules/.bin/ng test --watch=false --browsers=ChromeHeadless` (plain `npm test` watches and opens a browser) |
| React (Vite / Vitest) | `./node_modules/.bin/vitest run` |
| React (CRA / Jest) | `CI=true npm test` |
| Strapi | `npm test`, once the repo defines a test script; Strapi scaffolds none |
| .NET | `dotnet test <App>.sln` |
| Flutter | `flutter test` |
| Java | `./gradlew test` (exloom adds `--rerun` to each test task and the build cache) or `./mvnw -q test` |

The proof records one of these results, all shown in the report:

- `PROVED`: a test fails without the change and passes with it.
- `NOT_PROVED`: the tests ran and passed without the change.
- `NOT_APPLICABLE`: the tests do not load without the change. Nothing is proved.
- `NOT_TESTABLE`: every changed file is a style, asset, lockfile, dependency manifest, config file or document.
- `TESTS_ONLY`: only tests changed.
- `NO_NEW_BEHAVIOUR`, `NO_TEST_CHANGED`: no test changed.
- `VOID`: the tests fail at the base already, so the runs cannot be compared.
- `NOT_RUN`: the proof did not run to an end. When exloom cannot narrow to the changed tests it runs the whole suite, and stops each such run after 120 seconds.
- `PROOF_ERROR`: without the change the tests stop on an error instead of failing an assertion, so nothing is shown.

Where the proof is owed, anything but `PROVED`, `TESTS_ONLY` or `NOT_TESTABLE` needs a person's yes before the push.

**Upgrading from 6.x:**

- Options live in one committed file, `.exloom.yml`. The `.claude/exloom-*` files of exloom 6 are no longer read: until they are converted, `/exloom` names `setup` as the next step and a push is refused. `/exloom` does the conversion itself, once per repository: it keeps the test command, removes the old files and commits that on the branch, asking nothing.
- Tiers, lanes, strict mode, the minimum tier, rulings written in the checklist and the signed checklist commit are gone.
- After the spec is approved the work runs as one scripted job, in its own worktree beside the repository. It needs Claude Code's Workflow tool ("Dynamic workflows" in `/config`); where that is off, `/exloom` says how to switch it on and stops before asking anything.
- A branch in flight keeps its recorded approvals and verdicts and continues from the step `/exloom` names.
- 7.0 is the gate on the developer's machine. The check on the server, which reads the same committed records in CI, is planned as the first step of level 2 (see ROADMAP.md).

Emergency bypass: `EXLOOM_REVIEW_SKIP=1` in your Claude Code session env. Those two hooks honour it unconditionally, and it records itself in `.claude/reviews/<branch>.bypass.json` — commit that with the change so the bypass is findable afterwards.

Runs with no one present: `headless_approval: true` in `.exloom.yml` lets a headless or SDK run (`claude -p`, CI) stand in for the spec approval and the test-command confirmation. It is read from the main line only, so it takes effect once merged, and it does nothing in a session where a person can be asked. An administrator can allow the same, for such runs only, for every repository on a machine with `"EXLOOM_HEADLESS_APPROVE": "1"` under `env` in Claude Code's managed settings (`managed-settings.json`, which only an administrator can write: `C:\Program Files\ClaudeCode\` on Windows, `/Library/Application Support/ClaudeCode/` on macOS, `/etc/claude-code/` on Linux). User or repository settings never count. Each stand-in is written to `.claude/reviews/<branch>.verdicts/headless.jsonl` and the report shows the guarantee as accepted, not met, and names which of the two allowed it. It never stands in for accepting a finding or an unproved change. Such a run always goes the new-feature way, and the session waits for its job and ends with one line a caller can read: `exloom: ready, <branch>` or `exloom: needs a decision, <step>, <branch>`. A wrapper of your own that starts a job and ends its turn must set `CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS=0`, or Claude Code stops background work 10 minutes after the last turn.

## Try it in two minutes

1. Install exloom and run `/exloom-setup`.
2. `git checkout -b try/exloom-gate`, make a small code change, **commit it**.
3. `/exloom` — creates the checklist, asks the start questions, runs the tests, dispatches the reviewer and records the reviewed commit, until it reports the branch ready.
4. `git push` is allowed.
5. Make **another** code commit without re-reviewing, then push again — **blocked**. The review no longer covers the tip.

Step 5 is the point: the review is bound to the exact commit it reviewed, not to the existence of a checklist.

Two more, because they are what stops a checklist being self-written:

6. Try to create `.claude/reviews/<branch>.verdicts/l1-reviewer.json` by hand — **denied**. Reading it is not.
7. Change a sign-in check or add a migration — the change is risky security and the gate asks for all three reviewers.
8. Write "approved" or "accepted" anywhere in the checklist — nothing changes. Only a click is read.

## Troubleshooting

**`$'\r': command not found`, or the hooks print shell errors instead of evidence.** exloom's installed scripts have Windows line endings, and `bash` outside Git Bash — WSL, Docker, CI — stops at the first `\r`. Nothing is unsafe: a broken hook errors rather than approves, so pushes are blocked rather than let through. From 6.0.23 the scripts are checked out with Unix line endings whatever your git settings, so update the plugin:

```bash
claude plugin marketplace update exloom
claude plugin update exloom@exloom
```

If that leaves the old files in place, remove the marketplace and add it again. `/exloom` and `/exloom-setup` both check for this and say the same thing.

## When the review will not converge

Every loop is bounded:

- **One whole-branch review, then at most three fix rounds.** A per-task review, when the person asks for one, gets two. After a fix the reviewer runs in verify mode; findings it marks `ADDRESSED` close on their own.
- **Then the person decides.** Each finding still open is asked by click: fix again, accept as not a real problem, or accept to fix later with a ticket. The report shows the guarantee as accepted and names the finding.
- **Re-review checks the fix, not the branch.** A verify pass reads its earlier findings and the fix range only.
- **A real problem in code the branch touched is Important and fixed in the run**, duplication and a weak test included. Advisory, out-of-scope and pre-existing findings are listed in the pull request note and never start another round. Only a HIGH pre-existing finding of the security auditor is asked of the person.
- **A separate fixer** makes the smallest fix at the cited line.
- **No code counts without its review.** Tests, the proof and the smoke test commit nothing; a fix is verified by the reviewer that found the problem, and the full suite runs at the last commit.
- **Merging main costs no review.** A merge of the base branch alone keeps the L1 approval and the test result.
- **A doc the change makes untrue is updated with it.** The builder does it and the review checks it, for any doc in the repository. A later commit keeps the review and the test result only when it changes nothing but Markdown files under `docs/`, comments, or both. Any other change, a README or a diagram included, is reviewed and tested again. A comment counts only when it is the whole line, and never in a shell script.
- **The pull request says what was checked.** It opens with ready or not ready, a table of the three checks with who approved and when, why the change got the reviews it did, what was built, what was seen when the app ran, and only what a reviewer should look at: skips, accepted findings, assumptions, choices the build made, and problems found in code the branch did not change.
- **Tags are not branches.** `git push origin v1.0.0` for an existing tag, and `git push --tags`, push no branch code and are not gated.

## What's inside

- **20 skills** — four you type as commands: `/exloom`, `/exloom-setup`, `/harden`, `/review-cleanup`. The rest are playbooks `/exloom` uses (`review-init`, `smoke-test` and `review-complete` among them), plus `starting-a-project` for a new project (product and architecture docs, and a skeleton whose commands pass) and `defining-a-design-system` (tokens, components and UI patterns in one document, checked at review): `brainstorming` (with a UI mock step for new screens, and a change-note mode for edits to existing code), `fixing-bugs` (reproduce, then test and fix in one commit), `planning-for-handoff`, `isolating-execution`, `executing-handoff-plans`, `auditing-plan-fidelity`, `review-gate`, `capturing-learnings`, `authoring-claude-md`, `maintaining-reference-docs`, and `using-exloom` (the index).
- **11 agents** — `l1-reviewer` once over the branch, and per plan task when the person asks for that; `adversarial-reviewer` and `security-auditor` alongside it, when the risk calls for them; `spec-reviewer`, which reads a finished spec against the code and never gates anything; `planner`, `builder` and `fixer`, which write the plan, build one task and apply the smallest fix for findings they are given; `step-next`, `step-tests`, `step-commit` and `step-end`, placeholders whose answers a hook fills in by running the real check. No reviewer can edit a file or create a worktree, and none records its own verdict: it returns it, and a hook writes the record.
- **1 scripted run** — `workflows/run.js`, started by `/exloom` as `exloom:run`. It holds the order of the steps after the spec is approved.
- **6 scripts** — `config.sh` (the one writer of `.exloom.yml`), `record-tests.sh` (the pinned test command on the committed code), `prove-change-is-tested.sh` (narrowed to the tests the diff touches, falling back to the whole suite when that command will not run), `record-smoke.sh`, `lint-spec.sh` (gapless refs, a criterion under every requirement, no placeholders), and `record-verdict.sh`, which only the run's hook calls, with the verdict a reviewer returned.
- **9 hook scripts**, 10 registrations — record a person's click, fill in and record each step of the run (the next step, a test run, a reviewer's verdict), register a run, place a job's agents in its folder, deny writing a record by hand, refuse to message an agent of a run or start one by hand, keep a reviewer's shell read-only, block the push until the three guarantees hold, announce the flow at session start in a repository with the gate on. They run as `bash -p`, so a `BASH_ENV` set in the environment cannot run code inside them.
- **2 templates** — the head of the review checklist, and the spec format.

## Honest scope

- **Only the gate enforces.** Plan discipline, test-first and review quality are strong defaults, not guarantees. Turn the gate on for the part that genuinely cannot be skipped.
- **It proves a reviewer ran, not that the review was good.** A determined author can disable the plugin or use the documented bypass. It is a cooperating-team gate, not an adversarial security boundary. What changes is that the lazy path no longer produces a passing artifact.
- **The push matcher is textual.** It covers `git push`, `gh pr create` and five GitHub MCP tools (`push_files`, `create_or_update_file`, `delete_file`, `create_pull_request`, `merge_pull_request`) under exactly two server prefixes: `mcp__github__` and `mcp__plugin_github_github__`. A GitHub server installed under any other name is not gated, and no other connector's tools are. A push through such a server, a raw API call, or a deliberately obfuscated command could still slip by — and being fail-closed, it can occasionally over-block a benign command containing the words `git push`. exloom judges a push before it runs, so where it is on, the push must be the whole command: `git push origin <branch>` (a trailing `2>&1 | tail -n` is fine), and `gh pr create --head <branch> --title … --body …` with literal text or a here-document whose tag is quoted. Any other command that holds a push — a `cd` or a commit in front of it, a second command after it, a variable, a nested shell, or text that only mentions one — is refused with those two forms; a commit whose message mentions a push is not.
- **The security review is a first pass, not a guarantee.** It runs the scanners a repo has — secrets, dependency audit, static analysis — and reviews the diff for how AI-written code commonly fails. It never certifies code secure, its coverage is only as good as the tools installed, and it does not replace SAST, DAST or a pentest.
- **Adversarial approval is bounded.** It must approve somewhere on the branch, not on the tip, so a later commit that changes no risky code is not seen by it. That is deliberate — the alternative was branches that never converge — but it is a real coverage gap, and the fix commits it misses are the ones most likely to touch the seam it exists to catch.
- **Brownfield-first.** Your existing conventions win. exloom defers to the repo's `CLAUDE.md`; its defaults only fill gaps.
- **Claude Code only, for now.**

## License

[MIT](../../LICENSE).
