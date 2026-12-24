# Worked example — one change, start to push

A Micronaut service. Ticket: **orders API should reject a discount larger than the line total.** Today it returns a negative amount.

You are on `dev`. You run `/exloom`. Everything below is what it does, in the order `exloom_next_step` returns.

---

## `branch`

`dev` is protected, so `exloom:isolating-execution` creates `fix/1042-negative-discount` off it. The hooks skip protected branches, so work left on `dev` or `main` is never gated at all.

## `init`, `commit`

`/review-init` writes and commits `.claude/reviews/fix/1042-negative-discount.md`. Then the start questions, five of them here:

> Is this a quick fix, on branch fix/1042-negative-discount? — **No (Recommended)**
> What kind of work is branch fix/1042-negative-discount? — **New feature**
> Review after each task, or once at the end, on branch fix/1042-negative-discount? — **Once at the end (Recommended)**
> Run the app once before review, on branch fix/1042-negative-discount? — **Run it**
> Build in its own folder, for branch fix/1042-negative-discount? — **Its own folder (Recommended)**

You click. It changes the API's behaviour, so not a quick fix; had you picked `Bug fix`, the spec and the plan would be skipped and `exloom:fixing-bugs` would run instead.

## `spec`, `spec-review`, `spec-approval`

`exloom:brainstorming` writes a short spec: current behaviour, chosen approach, one rejected approach (clamp to zero — hides the bad input), one criterion:

> F-1042 / R-1 / AC-1 — a discount larger than the gross returns 400 with `InvalidDiscount`, not a clamped total.

`spec-reviewer` reads it once. Then you see a synopsis and one dialog:

> Approve spec docs/exloom/specs/F-1042-negative-discount.md? — **Approve**
> Pin test command `./gradlew test` for branch fix/1042-negative-discount? — **Yes**

That click is guarantee 1. Nothing the session writes can stand in for it, and editing the spec afterwards asks again.

## `plan`, `build`

`exloom:planning-for-handoff` writes two tasks, each citing AC-1. `exloom:executing-handoff-plans` builds them, one commit each:

```java
// OrderTotal.java
int gross = unitPrice * qty;
if (discount > gross) throw new InvalidDiscountException(gross, discount);
return gross - discount;
```

Nothing else: no `DiscountPolicy` interface, no refactor of the caller. If the fix genuinely needs one, **stop and ask** — that is a scope decision.

`/exloom status` while this runs: `normal · task 1/2 · review 0/3 · G1 met, G2 not met, G3 not met · next: build`.

## `tests`

Three things, once, before any reviewer reads the code:

```
$ bash record-tests.sh                 # the pinned command on the committed code
exit 0                                 # guarantee 3

run 1/3: base source + base tests      PASS
run 2/3: base source + YOUR tests      FAIL  ← the point
run 3/3: your change + your tests      PASS
1 of 1 criteria proved

$ bash record-smoke.sh -- curl -s -XPOST localhost:8080/orders/quote -d '{"unitPrice":1,"qty":1,"discount":99}'
{"error":"InvalidDiscount","gross":1,"discount":99}
```

You had answered `Prove it` and `Run it`. If run 2 had **passed**, the test does not test the change, and you would be asked whether to ship without that proof.

## `review`

The whole-branch review runs once. This change is `normal`, so L1 only; a risky change adds `adversarial-reviewer`, a security-sensitive one `security-auditor`. It comes back:

> **Critical** — `OrderTotal.java:12` — the exception carries `gross` and `discount` but the controller's 400 body omits both, so the client cannot tell which line was rejected.
>
> VERDICT: REJECTED (1 items)

## `fix`

`exloom:fixer` gets that finding verbatim and makes the smallest fix. Commit, `record-tests.sh` again, then `l1-reviewer` in **verify** mode over the fix range only:

> ## Previous findings
> - OrderTotal.java:12 — NOT ADDRESSED: the body names the numbers but not the line id, which is what the client keys on.

A second fix round runs. Still open.

## `accept`

The fix rounds are used, so the finding is yours:

> Finding OrderTotal.java:12 on branch fix/1042-negative-discount?
> — Fix again · Accept: not a real problem · **Accept: fix later, with a ticket**

The ticket is about the amount, not the line id, so you accept it with ORD-1050. Guarantee 2 now reads `accepted`, not `met`, and the report says by which click.

## `push`

```
14 min (11 min working, 3 min waiting for a person) · 3 review pass(es) · G1 met, G2 accepted, G3 met · 1 of 1 proved
```

The report and the records are committed once, and `git push -u origin fix/1042-negative-discount` goes.

---

## What goes wrong, and where

| Symptom | Step | What is actually happening |
|---|---|---|
| The same finding keeps coming back | `fix` | It is being treated as a design brief. Fix what is cited; a fix needing new architecture is a ticket: accept it with one. |
| `PROOF VOID` | `tests` | The suite did not pass at the base commit. Either the throwaway worktree lacks gitignored deps, or the pinned test command names test classes that do not exist at the base. |
| Push blocked on a branch you thought was done | `push` | Run `/exloom`; it names the guarantee that is not met and the step that meets it. |
| Nothing blocks at all | — | The gate is on where the branch's checklist is committed: run `/exloom` on the branch. |
| A reviewer that already ran is asked again | `review` | Its verdict covers older code. Only L1 must cover the code you push. |
