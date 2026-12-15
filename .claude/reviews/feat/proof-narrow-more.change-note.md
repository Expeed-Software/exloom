# Change note: the proof narrows on Maven, Go and Cargo too

**Now:** `prove-change-is-tested.sh` narrows its three runs to the tests the diff touches on Gradle, pytest, Jest, Vitest, Flutter and .NET (`_adapter`, `_narrow_cmd`). A Maven, Go or Cargo repository has no adapter, so every proof runs the whole suite three times. On a slow suite that is the longest wait in the loop.

**After:** three more adapters. Each `_narrow_cmd` returns one command, or nothing when the selection holds a file it cannot name, and then the whole suite runs as today.
- **Maven** (`mvnw` or `pom.xml`): `./mvnw -q test -Dtest='<A>,<B>' -Dsurefire.failIfNoSpecifiedTests=false`, with simple class names and no `-pl`; `mvn` when there is no wrapper. The surefire XML reports are read like Gradle's, so criteria in test names are counted. An older Surefire (before 2.12) rejects the property, the run fails, and the whole suite runs.
- **Go** (`go.mod`): `go test -count=1 ./<dir> …`, one per directory holding a selected `_test.go` (`./.` at the module root). A directory inside a nested module fails from the root and the whole suite runs.
- **Cargo** (`Cargo.toml`): one `cargo test --test <a> --test <b>`, for selections made only of top-level `tests/<name>.rs`. Any other selected file, such as `tests/common/x.rs`, means the whole suite.

Go and Cargo write no machine-readable report here, so a narrowed run counts no criteria, as their whole-suite runs already don't. Whole-suite detection is unchanged: a `pom.xml`-only repository still needs a pinned command, which every narrowed run falls back to when it fails. Detection order is unchanged and the new adapters come after the existing ones, so a repository with a root `package.json` or `pyproject.toml` keeps its current adapter. When the base has none of the selected tests, run 1 is skipped as it already is (`RUN1_STATE` `n/a`). The Certified lane, strict mode and the full suite at push are unchanged.

Non-goals: no change to the existing six adapters, `.claude/exloom-test-select`, or how selection picks the tests.

- AC-1: in a Maven repository, a diff changing `src/test/java/x/CalcTest.java` with its source runs a narrowed command naming `-Dtest=CalcTest` and `failIfNoSpecifiedTests=false`, runs no other test, and records `result` `PROVED`, `selection_source` `diff`.
- AC-2: in a Go repository, a diff changing `calc/calc_test.go` runs `go test -count=1 ./calc` and records `PROVED`, `diff`.
- AC-3: in a Cargo repository, a diff changing `tests/calc.rs` runs `cargo test --test calc`, runs no other test, and records `PROVED`, `diff`; a diff whose test is `tests/common/calc.rs` runs the whole suite and records `PROVED`, `fallback`.
- AC-4: when the narrowed Go or Maven command fails, the proof reruns on the pinned whole-suite command and records `PROVED`, `selection_source` `fallback`.
