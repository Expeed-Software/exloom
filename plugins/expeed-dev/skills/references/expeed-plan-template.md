# Expeed Plan Template

This template defines the structure for a **handoff-ready plan** — a plan rigorous enough that someone other than the author can execute it without ambiguity. Use this for any plan where the executor may not be the plan author.

---

## When to use this template

- Plans that will be handed off to a different developer
- Plans for work that may be picked up later (weeks or months away)
- Any plan you want to be bulletproof to drift
- For solo in-the-moment work, the lighter `.claude/plans/current.md` convention is fine.

---

## Required sections

Every plan MUST include these sections in this order. Skipping a section should be a deliberate, noted decision — not an oversight.

### 1. Metadata

Track provenance and status here. This section answers: who wrote this, when, and where does it stand?

Fields to include:
- **Ticket:** Link or ID (e.g., `PROJ-1234` or a Jira/Linear URL)
- **Author:** Name or handle of the plan author
- **Date written:** ISO date (e.g., `2026-04-12`)
- **Target:** Sprint name, release, or completion date
- **Status:** One of `draft` | `reviewed` | `in-progress` | `completed`

The status field is the single source of truth for handoff state. Update it as work progresses — don't leave it stuck on `draft` when execution has begun.

### 2. Goal

One paragraph: what problem this solves, for whom, and why now. No implementation detail.

This section must be understandable by a non-technical stakeholder. If you find yourself mentioning a class name, a method, or a framework, move that detail to a later section. The goal should survive a change in implementation approach — if it doesn't, it was describing the implementation, not the goal.

Ask: "If we shipped this plan perfectly, what would be different for the user or the system?"

### 3. Acceptance Criteria

A numbered list of observable, testable outcomes. If an outcome can't be verified without asking the author, rewrite it.

Guidelines:
- Each criterion must be independently verifiable by someone who wasn't in the room.
- Prefer "Given X, when Y, then Z" phrasing where behavior is complex.
- Avoid vague words like "fast", "clean", "intuitive" — either make them measurable or cut them.
- If a criterion requires manual testing, state who does it and what they check.
- This list doubles as the reviewer's checklist: if all criteria pass, the work ships.

### 4. Files to Touch

Exact paths of every file to be created or modified. Include a one-line reason for each.

Format:
```
src/main/java/com/expeed/health/HealthController.java  — create: new health endpoint
src/main/resources/application.yml                     — modify: expose /health on management port
src/test/java/com/expeed/health/HealthControllerTest.java — create: integration tests for health endpoint
```

This section prevents executor drift. When an executor doesn't know where a change goes, they guess — and guesses compound. If a file isn't listed here, it shouldn't be touched. If the executor must touch an unlisted file, they log it in the Deviation Log.

### 5. Existing Patterns to Follow

References to existing code the executor should emulate — naming, structure, style. This is the brownfield discipline enforcement mechanism. **Never empty for non-greenfield work.**

For each pattern, state:
- What file or class demonstrates it
- What specifically to emulate (package structure, annotation style, test setup, error handling pattern, etc.)

Example entries:
- Error handling: see `OrderController.java` — use `@ExceptionHandler` pattern with `ApiError` response wrapper, not raw exceptions
- Test structure: see `UserServiceTest.java` — Mockito-based, no Spring context, arrange/act/assert blocks with descriptive names
- Endpoint naming: see `ProductController.java` — REST nouns not verbs, versioned via path prefix `/api/v1/`

This section prevents executors from inventing new patterns when perfectly good ones already exist.

### 6. Edge Cases

Bullet list of edge cases with how each is handled. "Out of scope" is a valid handling — declare it explicitly.

For each edge case:
- State the condition
- State the handling: handled (with brief description), deferred (with ticket), or out of scope (with brief rationale)

If you can't think of any edge cases for a non-trivial feature, you haven't thought hard enough. Common prompts:
- What if the input is null, empty, or malformed?
- What if a downstream service is unavailable?
- What if this runs concurrently?
- What if the data volume is 100x normal?
- What if the user has an unusual permission combination?

### 7. Non-Goals

Explicit list of things this plan does NOT do. Prevents scope creep during execution.

Write these as affirmative statements of what is excluded, not as negatives:
- "This plan covers the health endpoint only. Metrics and tracing are handled separately in PROJ-1290."
- "Authentication for the health endpoint is out of scope; the endpoint is intentionally public."

Non-goals are especially important when the ticket description is broad. They communicate that the author thought about the full scope and deliberately drew a boundary — not that they forgot.

### 8. Executor FAQ

Anticipated questions the executor will have and their answers. Populate based on known ambiguities in the plan.

Format as Q&A:
> **Q: Should I add this endpoint to the existing `AppController` or create a new controller?**  
> A: New controller. See "Files to Touch" and "Existing Patterns."

> **Q: What if the downstream DB check times out?**  
> A: Return `503 Service Unavailable` with a JSON body `{"status":"down","component":"db"}`. See edge cases.

The goal is to eliminate the need for the executor to interrupt the author mid-execution. Every Q added here is one fewer Slack message during sprint week.

### 9. Review Checklist

The list of things the reviewer will verify before approving. Pre-agreed between author and reviewer, so no surprises at review time.

Format as checkboxes (the reviewer fills these in):
- [ ] All acceptance criteria verified
- [ ] No files touched beyond those listed in section 4 (or deviations logged)
- [ ] Existing patterns followed (section 5)
- [ ] Edge cases handled as specified (section 6)
- [ ] No scope creep beyond non-goals (section 7)
- [ ] Tests added or updated for changed behavior
- [ ] Deviation Log reviewed and deviations are acceptable

Add task-specific items. For example, a security-sensitive plan might add: `[ ] Security team sign-off obtained`.

### 10. Deviation Log (initially empty, filled by executor)

Space for the executor to record any plan-vs-reality conflicts encountered during execution.

Format:
```
[Date] [Author] — Deviation: <what was planned> vs <what was done> — Reason: <why>
```

Example:
```
2026-04-14 alex.kim — Deviation: planned to add health check to existing ManagementConfig.java,
  but that class was removed in a recent refactor. Created HealthConfig.java instead. Reason: target
  file no longer exists; new file follows same pattern.
```

This log is not optional. It is the mechanism that keeps plans honest over time. A plan that was executed without any deviations is rare — a log that shows no deviations should be questioned, not celebrated.

---

## Example plan

Below is a short example plan using this template. Use it as a calibration reference — not as copy-paste content.

---

**Plan: Add health check endpoint to the UserService**

### 1. Metadata

- **Ticket:** PROJ-2041 — https://linear.app/expeed/issue/PROJ-2041
- **Author:** sarah.dev
- **Date written:** 2026-04-12
- **Target:** Sprint 34 (ends 2026-04-25)
- **Status:** reviewed

### 2. Goal

The Kubernetes deployment for `user-service` currently has no liveness or readiness probes, causing the cluster to restart pods unnecessarily during slow DB connections. This plan adds a `/actuator/health` endpoint that Kubernetes can probe, allowing the cluster to distinguish between a slow-starting pod and a genuinely failed one. This unblocks the platform team's rollout of automatic pod recovery (PROJ-2039).

### 3. Acceptance Criteria

1. `GET /actuator/health` returns `200 OK` with `{"status":"UP"}` when the service and DB are healthy.
2. `GET /actuator/health` returns `503 Service Unavailable` with `{"status":"DOWN","components":{"db":{"status":"DOWN"}}}` when the DB is unreachable.
3. The endpoint is accessible without authentication (no `Authorization` header required).
4. Kubernetes liveness and readiness probe configs in `deployment.yaml` reference `/actuator/health`.
5. An integration test confirms both healthy and unhealthy response shapes.

### 4. Files to Touch

```
build.gradle                                               — modify: add spring-boot-starter-actuator dependency
src/main/resources/application.yml                         — modify: expose health endpoint, set management port to 8081
src/test/java/com/expeed/user/health/HealthEndpointIT.java — create: integration test for health endpoint responses
k8s/deployment.yaml                                        — modify: add livenessProbe and readinessProbe stanzas
```

### 5. Existing Patterns to Follow

- Dependency declarations: see `build.gradle` lines 30–45 — use the existing Spring BOM, do not pin actuator version separately.
- Integration test structure: see `UserRepositoryIT.java` — uses `@SpringBootTest` with `@ActiveProfiles("test")`, Testcontainers for the DB, and `RestAssured` for HTTP assertions.
- `application.yml` structure: see existing file — management config goes under `management:` key, not as a separate profile file.

### 6. Edge Cases

- **DB is slow but alive (query takes > 2s):** Spring Actuator's default DB health check uses a timeout; if the query exceeds it, the endpoint returns DOWN. Acceptable — slow DB is a valid degraded state. Out of scope to tune the timeout in this plan (tracked separately).
- **Multiple DB instances:** `user-service` has one datasource. Multi-datasource handling is out of scope.
- **Actuator endpoints beyond `/health`:** Only `/health` is exposed. All other actuator endpoints remain disabled.
- **Concurrent health check load:** Actuator health checks are stateless; no concurrency concern.

### 7. Non-Goals

- This plan does not add metrics, tracing, or info endpoints — those are PROJ-2055.
- This plan does not add authentication to the health endpoint; it is intentionally public per platform team requirements.
- This plan does not change the main application port (8080) or any existing endpoint paths.

### 8. Executor FAQ

> **Q: Should I use Spring Boot Actuator or write a custom endpoint?**  
> A: Spring Boot Actuator — it already handles DB connectivity checks and produces the correct JSON shape for Kubernetes.

> **Q: The management port is currently unset. Can I just use the default (same as app port)?**  
> A: No. Set `management.server.port=8081` explicitly. The platform team's firewall rules expect health probes on 8081.

> **Q: The existing `application-test.yml` doesn't set a management port. Do I need to add one?**  
> A: Yes, add `management.server.port=8082` to `application-test.yml` to avoid port collision in test.

### 9. Review Checklist

- [ ] All 5 acceptance criteria verified manually or by tests
- [ ] Only the 4 listed files were touched (or deviations logged)
- [ ] Actuator dependency uses project BOM, no pinned version
- [ ] Integration test covers both healthy and unhealthy paths
- [ ] `deployment.yaml` liveness and readiness probes point to correct port and path
- [ ] No other actuator endpoints unintentionally exposed
- [ ] Deviation Log reviewed

### 10. Deviation Log

_(empty at plan creation — executor fills this in)_
