# Rationale — review-gate

Why the gate is shaped the way it is. Read once; the operating rules are in
[SKILL.md](SKILL.md).

## The blind spot the gate exists for

A change can pass every review it is given and still be broken, because reviews
that work from documents, specs, or single-layer code reads share one blind
spot: nobody boots the application, and nobody traces a value from a user action
through to an observable effect. A field the UI persists that no backend code
reads survives all of them. That failure is common, not exotic.

Two things catch it, and neither is a document review: a real smoke test, and a
hostile pass aimed specifically at cross-layer contracts. Reviews that grade the
author's own spec against the author's own code tend to rubber-stamp; per-layer
contract checks are blind to the seam between layers.

Hence the shape: every change gets an L1 review and a real smoke test — booted
system, executed user action, observed result — run before the review, so what it
finds is fixed before a reviewer reads the code. Anything risky also gets a
hostile pass with a cross-layer contract grep.

## Four rules people expect that do not exist

Sessions impose these on themselves, and each one multiplies rounds.

**Every required reviewer must approve the same commit.** Only `l1-reviewer`
must cover the commit you ship. Requiring simultaneity means N reviewers chase a
target that moves every time one of them is answered — the probability that all
N are satisfied at one commit falls off a cliff as N grows, and each fix resets
the ones that were already happy. The decomposition is principled rather than a
cost compromise: L1 is about the code as written, so it must see the final text;
adversarial and security are about design and integration, which a null-check
fix does not change.

**The working tree is frozen while a reviewer reads it.** There is no freeze
marker and no state machine. Inventing one produces a session that refuses to
edit files while waiting on a subagent, which is a deadlock with no exit.

**A source edit is blocked until a plan is approved.** There is no plan gate.
The one enforced gate is at push.

**A finding must be fixed across its whole class, with a test proving the class
is closed.** A reviewer may note that a finding looks like one of a class; it may
not demand a general fix. Fixing the instance and tracking the class in a ticket
is a normal answer, not a lesser one. The alternative turns a one-line change
into a predicate, a new method, a refactor and four test classes — all new
unreviewed code that the next round then finds defects in. That is how a branch
grows every round and never ships.

If you find yourself enforcing something the gate does not ask for, stop.
Self-imposed process is the most common cause of a branch that will not
converge, and it is invisible in the checklist afterwards.

## Why the work type is asked and the risk is derived

Review depth should follow the blast radius of the diff, which is a property of
the diff: so the risk is derived and cannot be lowered. Ceremony is different. A
spec and a plan are worth their cost on a feature and are overhead on a one-line
fix, and reading the diff does not tell you which one you are in. That is a
decision, so the person is asked, and only their click counts.

Mixing the two is what gets a review protocol abandoned. Scale ceremony with
blast radius and every small change pays for a spec; scale depth with the
answer and a migration can be labelled a quick fix.

## Why /harden rather than a rewrite

A quick fix that turns out to matter recovers its spec from the diff that now
exists, and the person approves it. Nothing is regenerated and no ref changes.

A spec written before the code is a guess. One recovered from code that runs and
passes its tests describes something real — which makes it the better review of
the two, not a salvage operation.

## Why only recorded events count

Earlier versions read the checklist: a line under a heading could close a
finding, waive a check or approve a spec, and the session that wanted the push
could write that line. Now each guarantee is met by an event the session cannot
produce by writing text: a person's click, a reviewer's own verdict, a test run.
The report says `met`, `accepted` or `not met` for each, so a reader sees what a
person accepted instead of a branch that merely looks finished.
