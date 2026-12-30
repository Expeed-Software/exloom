# Mistakes that are easy to make

A reminder, not a standard: the work is right only when it does what people need. These apply to what the branch adds or changes, never to code it leaves alone. The examples are JVM and TypeScript; apply each one's equivalent in this project's stack.

1. **Correctness.** Off-by-one, wrong operator, inverted boolean, shadowed variable. A dereference of a possibly-null value with no check before it. Type confusion (`Integer` vs `int`, `Instant` vs `LocalDateTime`). An exception swallowed without logging, or rethrown without its cause. Shared mutable state without synchronisation; `@Transactional` self-invocation.
2. **Resource leaks.** Streams, clients and connections not closed. Subscriptions, listeners and sockets with no teardown. Executors never shut down.
3. **Test quality.** No assertion. Asserting only that a mock was called. Happy path only, on code with obvious edge cases. Skipped tests with no issue link. A test that claims an integration contract (data persisted, message sent, threads racing) but mocks that boundary: would the assertion still pass if the stub returned something else? A unit test that mocks a collaborator to isolate one component is fine. A test reuses the suite's shared database, broker and application context instead of starting its own.
4. **Consistency.** Code that diverges from its file's style, or hardcodes what its neighbours read from config. A comment or doc the change made untrue.
5. **No duplication.** Reuse an existing helper before writing one. Extract shared code at its second copy, never for code used once.
6. **One job per file.** A file the branch creates or grows keeps one job; past 700 lines it is split by job. A new file goes in the folder for its job.
7. **Every state of a screen.** A screen that is added or changed has its empty, loading and error states, not only the one with data.
8. **UI against the design system**, when `docs/design-system.md` exists and UI code changes: no raw colour, size, spacing or font where that document names a token, and no new component that duplicates a listed one. Values it has no token for pass.
