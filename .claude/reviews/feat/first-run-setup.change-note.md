# Change note: the first /exloom pins the test command itself

**Now:** a repository gets a pinned test command only through `/exloom-setup`, a separate run most first-time users don't know about. Without it the proof finds no command and concludes nothing. Pinning one later, on a feature branch, makes that branch Tier 3 (`hooks/lib.sh:474-479`: any `.claude/exloom-*` file in the diff), which adds a security audit, a runbook and revert questions to an ordinary change.

**After:** at its init step, when no `.claude/exloom-test-command` is committed and `.claude/exloom-proof.disabled` is not, `/exloom` proposes a command from `/exloom-setup`'s table and pins it under that skill's rule: run non-interactively with a 10-minute timeout, in a temporary copy without installed dependencies, and pinned only if it exits 0. A command the user types instead is dry-run the same way. If no command passes, the user may disable the proof, or carry on without one, in which case the proof step reports the missing command later. The command is committed whenever init runs, including on a branch that already has code.

The tier rule compares the branch's fork point (`exloom_fork_point`, the base the tier is already derived against) with its tip. `.claude/exloom-test-command` absent at the fork point and present at the tip is an addition, however many commits touched it. An addition whose command is one of `/exloom-setup`'s stock commands no longer raises the tier; any other first command still does, since a crafted one could pass only with the change and fake the proof. Changing or deleting one that exists at the fork point, and adding or changing any other `.claude/exloom-*` file, still makes the branch Tier 3. That includes `.claude/exloom-proof.disabled`, deliberately: turning the proof off is weakening a protection.

Non-goals: init does not write `.claude/exloom-test-select`; `/exloom-setup` stays for that and for the mandatory and strict choices.

- AC-1: with no `.claude/exloom-test-command` at the fork point, a diff adding a stock command and one source file derives the tier of the source file alone, with no "changes the gate's own settings" reason; a diff adding any other command derives Tier 3.
- AC-2: a diff that changes or deletes a `.claude/exloom-test-command` present at the fork point derives Tier 3.
- AC-3: a diff adding any other `.claude/exloom-*` file derives Tier 3.
- AC-4: `/exloom`'s init step, with no committed test command and the proof not disabled, pins a command under `/exloom-setup`'s dry-run rule before the next step, and never pins one whose dry-run did not exit 0.
