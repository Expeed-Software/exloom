---
name: using-exloom
description: Use when starting work that will produce a commit — the one entry point is /exloom, which runs every exloom step for the branch in order.
---

On a feature branch, run /exloom. Do not run the steps yourself.

# Using exloom

exloom produces evidence that transfers between people — a spec, a plan, a recorded test run, recorded reviews — and gates it once, at push. `/exloom` does the next step for the branch and runs again until the branch can be pushed or a person has to decide.

## What /exloom does

In order: `branch`, `init`, `spec`, `spec-approval`, `plan`, `build`, `review`, `fix`, `tests`, `push`. The `/exloom` skill says what each step does.

At the start it asks up to six things: quick fix or not, the kind of work, when to review, whether to run the app, where to build, and whether to prove the tests (for a feature, with the spec approval). After the spec is approved the rest is a job in its own worktree, so another feature can be started while it is built. A quick fix or a bug fix skips `spec` and `plan`. If a quick fix turns out to matter, `/harden` recovers the spec from the diff.

## What a push needs

Three guarantees, each read from a recorded event: a person approved the spec, the final code was reviewed, the tests pass. A risky change, or the answer `Prove it`, also needs the proof. The smoke test is recommended only when a screen changes and skipped when only tests or docs changed; a failure is fixed and committed, and the review then covers that commit.

## Review rounds

The whole branch is reviewed once. After a REJECTED review, the fixer applies the smallest fix for what was cited and the same reviewer verifies it. After three fix rounds the person decides each open finding by click: fix again, or accept. A risky change adds the adversarial reviewer, and a security-sensitive one the security auditor; both run alongside L1, and again when a later commit changes risky code. A HIGH pre-existing finding of the security auditor is asked of the person.

## Commands

```
/exloom           runs the next step until push
/exloom status    one line: risk, task, review pass, the three guarantees, next step
/exloom-setup     set a repository up, once
/harden           when a quick fix turns out to matter
/review-cleanup   archive checklists of branches that no longer exist
```

`/review-init`, `/smoke-test` and `/review-complete` belong to /exloom. Doing their steps by hand leaves the push blocked: records exist only when a reviewer, a test run or the person makes one.

Call yourself when needed: `exloom:starting-a-project` (a new project, before any feature), `exloom:defining-a-design-system` (the look of a product with screens), `exloom:capturing-learnings`, `exloom:authoring-claude-md`, `exloom:auditing-plan-fidelity`, `exloom:maintaining-reference-docs`. `exloom:review-gate` describes the gate.

## Is the gate on here?

Where the branch's checklist is committed. `/exloom` asks once per branch whether to use it.
