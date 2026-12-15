# Change note: the first /exloom pins the test command itself

**Now:** a repository gets a pinned test command only through `/exloom-setup`, a separate run most first-time users don't know about. Without it the proof finds no command and concludes nothing. Pinning one later, on a feature branch, makes that branch Tier 3 (`hooks/lib.sh:474-479`: any `.claude/exloom-*` file in the diff), which adds a security audit, a runbook and revert questions to an ordinary change.

**After:** at its init step, when no `.claude/exloom-test-command` is committed and `.claude/exloom-proof.disabled` is not, `/exloom` detects the command with `/exloom-setup`'s table, dry-runs it, and commits it on the branch before any code. A failing or hanging dry-run is shown to the user, who names the right command or chooses to disable the proof. Adding `.claude/exloom-test-command` where the branch's base had none no longer raises the tier. Changing or deleting an existing one, and adding or changing any other `.claude/exloom-*` setting, still makes the branch Tier 3. `/exloom-setup` stays for the mandatory and strict choices.

- AC-1: on a branch whose base has no `.claude/exloom-test-command`, a diff adding only that file and a source file derives the tier of the source file alone, with no "changes the gate's own settings" reason.
- AC-2: a diff that changes or deletes an existing `.claude/exloom-test-command` still derives Tier 3.
- AC-3: a diff adding any other `.claude/exloom-*` file still derives Tier 3.
- AC-4: `/exloom`'s init step, with no committed test command and the proof not disabled, detects, dry-runs and commits the command before the next step; it never pins a command whose dry-run did not exit 0.
