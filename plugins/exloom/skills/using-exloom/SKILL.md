---
name: using-exloom
description: Use when starting work that will produce a commit — the one entry point is /exloom, which runs every exloom step for the branch in order.
---

On a feature branch, run /exloom. Do not run the steps yourself.

# Using exloom

exloom produces evidence that transfers between people — a spec, a plan, a recorded test run, recorded reviews — and gates it once, at push. `/exloom` does the next step for the branch and runs again until the branch can be pushed or a person has to decide.

## What /exloom does

In order: `branch`, `init`, `spec`, `spec-approval`, `plan`, `build`, `tests`, `review`, `fix`, `push`. The `/exloom` skill says what each step does.

At the start it asks four things in one dialog: is this a quick fix, what kind of work it is, whether to review each task, and whether to run or waive the smoke test. After the spec is approved the rest is a job in its own worktree, so another feature can be started while it is built. A quick fix or a bug fix skips `spec` and `plan`. If a quick fix turns out to matter, `/harden` recovers the spec from the diff.

## What a push needs

Three guarantees, each read from a recorded event: a person approved the spec, the final code was reviewed, the tests pass. A smoke test and a proof are optional, off unless the repository switched them on.

## Review rounds

The whole branch is reviewed once. After a REJECTED review, the fixer applies the smallest fix for what was cited and the same reviewer verifies it. After three fix rounds the person decides each open finding by click: fix again, or accept. A risky change adds the adversarial reviewer, and a security-sensitive one the security auditor; both run once, after L1.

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

Where the branch's checklist is committed, or everywhere if `.exloom.yml` says `mandatory: true`. **Never set that yourself**: it gates everyone. `/exloom-setup` offers it and the user decides.
