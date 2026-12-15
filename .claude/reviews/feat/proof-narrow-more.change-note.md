# Change note: the proof narrows on Maven, Go and Cargo too

**Now:** `prove-change-is-tested.sh` narrows its three runs to the tests the diff touches on Gradle, pytest, Jest, Vitest, Flutter and .NET (`_adapter`, `_narrow_cmd`). A Maven, Go or Cargo repository has no adapter, so every proof runs the whole suite three times. On a slow suite that is the longest wait in the loop.

**After:** three more adapters, detected after the existing ones so no current repository changes stack:
- **Maven** (`mvnw` or `pom.xml`): `./mvnw -q test -Dtest=<classes> -Dsurefire.failIfNoSpecifiedTests=false` (`mvn` when there is no wrapper). The surefire XML reports are read like Gradle's, so criteria in test names are counted.
- **Go** (`go.mod`): `go test -count=1 <package dirs>`, one `./<dir>` per directory holding a selected `_test.go` file.
- **Cargo** (`Cargo.toml`): `cargo test --test <name>` per selected `tests/<name>.rs`. A selected file anywhere else, such as a unit test inside `src/`, cannot be named alone, so the whole suite runs.

A narrowed run that fails still falls back to the pinned whole-suite command, as it does for every adapter. The Certified lane and strict mode still run the whole suite. The full suite at push is unchanged.

Non-goals: no change to the existing six adapters, `.claude/exloom-test-select`, or how selection picks the tests.

- AC-1: in a Maven repository, a diff touching `src/test/java/x/CalcTest.java` runs the narrowed Maven command naming `CalcTest`, and the receipt's `selection_source` is `diff`.
- AC-2: in a Go repository, a diff touching `calc/calc_test.go` runs `go test -count=1 ./calc`, and the receipt's `selection_source` is `diff`.
- AC-3: in a Cargo repository, a diff touching `tests/calc.rs` runs `cargo test --test calc`; a diff whose only test is inside `src/` runs the whole suite (`selection_source` `fallback`).
- AC-4: a narrowed Maven, Go or Cargo command that fails is retried on the pinned whole-suite command, and the proof still concludes.
