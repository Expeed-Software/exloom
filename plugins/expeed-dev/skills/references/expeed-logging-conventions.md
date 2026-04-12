# Expeed Logging Conventions

---

## Log Levels

Choosing the wrong log level is how production logs become noise and alerts become ignored. Use exactly one level per event based on these rules:

**ERROR** — someone should be paged. The system has entered a state that requires human attention. Examples: unhandled exceptions, failed database connections, data corruption detected, downstream service returning 5xx on a critical path.

**WARN** — worth investigating, not worth waking someone up for. The system handled it, but something is off. Examples: retry succeeded after initial failure, deprecated API usage detected, cache miss rate unusually high, optional config missing (using default).

**INFO** — routine operational events. Summarizes what the system is doing at a level useful for post-incident review. Examples: service started, config loaded, request received, job started/completed, important state transitions.

**DEBUG** — developer-only detail. Not enabled in production by default. Examples: intermediate computation values, cache hit/miss per request, SQL queries, full request/response bodies in integration tests.

**TRACE** — exhaustive low-level tracing. Only enabled for targeted debugging sessions. Examples: method entry/exit, loop iteration counts, byte-level serialization steps.

Rule of thumb: if you would not want to read this log line at 2am during an incident, use DEBUG or TRACE. If you would look at it first to understand what happened, use INFO or WARN. If you would be paged for it, use ERROR.

---

## Structured Fields

All Expeed services must emit structured JSON logs. Do not use free-text log concatenation in production services.

**Always include these fields on every log line:**

| Field | Type | Notes |
|-------|------|-------|
| `service` | string | Service name, e.g. `billing-api` |
| `env` | string | `production`, `staging`, `development` |
| `traceId` | string | From `X-Trace-Id` header or generated at request entry |
| `timestamp` | ISO 8601 | UTC preferred, millisecond precision |
| `level` | string | `ERROR`, `WARN`, `INFO`, `DEBUG`, `TRACE` |
| `message` | string | Human-readable summary |

**Include when available:**

| Field | Notes |
|-------|-------|
| `tenantId` | Required in multi-tenant services for all request-scoped logs |
| `userId` | Include only when authenticated and not PII-restricted per tenant agreement |
| `requestId` | Unique per request; same as traceId if using distributed tracing |
| `durationMs` | For timed operations (requests, queries, job runs) |
| `statusCode` | For HTTP request/response logs |

**Never include:**

- Passwords, API keys, bearer tokens, session tokens
- Raw credit card numbers, CVVs, bank account numbers
- Social security numbers or national ID numbers
- Full PII fields unless explicitly required and documented in the service's data handling policy
- Stack traces in INFO or below — stack traces belong in ERROR logs only

---

## PII Handling

PII in logs is a compliance and trust problem. Once logged, PII is hard to purge and easy to leak via log aggregation tools.

**Mask before logging, not after.** Do not rely on log scrubbing pipelines to remove PII — they are a safety net, not the first line of defense. Strip PII at the point where you construct the log entry.

**Use consistent redaction tokens.** Replace redacted values with `[REDACTED]` so log analysis tools can identify masked fields consistently. Do not use empty strings, `null`, or custom tokens per team.

```json
{
  "message": "User authentication succeeded",
  "userId": "usr_01HXYZ1234",
  "email": "[REDACTED]",
  "traceId": "01HXYZABCD",
  "level": "INFO"
}
```

**If in doubt, leave it out.** When you are not sure if a field contains PII, do not log it. Log the identifier (userId, tenantId, invoiceId) and look up the details in the database if needed during investigation.

**Partial masking for debugging.** If a value is needed for debugging but contains PII (e.g., email address to confirm routing), log a truncated or hashed form: `john***@example.com` or a SHA-256 hash of the raw value.

---

## Correlation IDs

Every request that enters an Expeed service must be associated with a traceId that follows it through every downstream call, log line, and error response.

**At the entry point (API gateway or first service):** Generate a traceId if the incoming request does not include one. Use a UUID v4 or ULID. Set it as `X-Trace-Id` on all outgoing requests.

**At every downstream service:** Read `X-Trace-Id` from the incoming request. If absent, generate one and log a warning — this means a caller is not propagating the header. Include the traceId in every log line for the duration of the request.

**In message queues and async jobs:** Serialize the traceId as message metadata. Background workers must extract and reinstate the traceId before processing begins, so log lines from async work are correlated with the request that triggered them.

**In HTTP responses:** Return the traceId in the `X-Trace-Id` response header and in any error envelope (`error.traceId`). This allows clients and support engineers to trace a specific failed request.

```
Request header:  X-Trace-Id: 01HXYZ1234ABCDEF
Response header: X-Trace-Id: 01HXYZ1234ABCDEF
Error field:     error.traceId: "01HXYZ1234ABCDEF"
Log lines:       { "traceId": "01HXYZ1234ABCDEF", ... }
```

---

## What to Log

Log events that are meaningful for understanding system behavior, diagnosing failures, and auditing important transitions.

- **Service lifecycle:** startup (with version, config source), successful config load (log config keys resolved, never values), graceful shutdown initiated, shutdown complete.
- **Incoming requests:** method, path, tenant (if applicable), traceId, user identifier (not PII fields). Log at INFO on completion with status code and duration. Do not log body payloads unless they are fully PII-free.
- **Outgoing requests:** destination service/URL (without credentials), method, traceId passed, status code received, duration. Log failures at WARN or ERROR.
- **Exceptions:** full stack trace at ERROR. Include the traceId, relevant entity IDs, and any context that will help reproduce the issue. Do not log the same exception multiple times across layers — once at the handling point.
- **State transitions:** when a domain entity moves through significant states (invoice DRAFT → SUBMITTED → PAID), log at INFO with the entity ID and the new state.
- **Security events:** see `expeed-security-baseline.md` for required audit log entries.

---

## What NOT to Log

Log volume has a cost: storage, indexing, noise during incidents, and accidental PII exposure.

- **Loops and per-iteration events at INFO.** If you are processing 10,000 records in a batch, log the start and end of the batch, not each record. Use metrics (counters, histograms) for per-item observability.
- **Happy-path boilerplate at INFO.** "Entered method X", "Exiting method X", "null check passed" — these belong at TRACE or not at all.
- **Payloads containing PII.** Even if the current payload does not contain PII, once you start logging payloads you create a pattern that eventually will include PII. Log identifiers, not data.
- **Debug-only verbosity in production.** SQL query text, HTTP response bodies, serialized request objects — these belong at DEBUG, disabled in production. Enable on demand for targeted debugging.
- **Redundant contextual info.** If the traceId is already on the log entry, do not also log "processing request for traceId X" in the message string.
