# Expeed Error Envelope

---

## Purpose

A standardized error shape ensures that every Expeed service speaks the same language when something goes wrong. Without a shared envelope, clients must handle each service's unique error format, monitoring dashboards cannot normalize across services, and on-call engineers spend time decoding what each response means instead of diagnosing the actual problem.

The Expeed Error Envelope provides:

- **Uniform client handling.** Frontend and mobile clients implement one error-parsing path, not one per service.
- **Easier observability.** Log aggregation, alerting, and dashboards can filter and group by `error.code` across all services in one query.
- **Cross-service consistency.** When a downstream service returns an error that propagates to an upstream service's response, the shape is preserved and the traceId connects the dots.

All Expeed services that expose HTTP APIs must return errors in this format.

---

## Schema

```json
{
  "error": {
    "code": "string (required) — machine-readable error code, SCREAMING_SNAKE_CASE",
    "message": "string (required) — human-readable description, never PII",
    "details": "object (optional) — structured context for validation errors and diagnostics",
    "traceId": "string (required) — correlation ID for cross-service tracing",
    "timestamp": "string (required) — ISO 8601 datetime, e.g. 2026-04-12T10:30:00Z"
  }
}
```

### Field rules

**`error.code`**
Machine-readable, stable identifier for the error class. Use SCREAMING_SNAKE_CASE. Examples: `VALIDATION_FAILED`, `INVOICE_NOT_FOUND`, `TENANT_SUSPENDED`. Codes should be stable across releases — clients may branch on them. Never use HTTP status codes as error codes.

**`error.message`**
Human-readable string safe to display to an operator or log. Must never contain PII (names, emails, phone numbers, addresses), secrets (tokens, passwords), or raw database/stack content. In production, messages for 5xx errors should be generic ("An unexpected error occurred"); in development environments they may be more specific.

**`error.details`**
Optional structured object. Used for validation errors (field-level messages), structured diagnostic context, or downstream error payloads. Shape is error-code-specific. Clients should not depend on `details` being present — its absence means the top-level `code` and `message` are sufficient.

**`error.traceId`**
The correlation ID for the request. Must match the `X-Trace-Id` header sent in the request and any log entries for that request. Required even if tracing infrastructure is not yet in place — generate a UUID if no tracing system provides one.

**`error.timestamp`**
ISO 8601 with timezone (UTC preferred). Records when the error was generated, not when the request was received.

---

## HTTP Status Code Mapping

| HTTP Status | Meaning | Error Code Pattern |
|-------------|---------|-------------------|
| 400 | Validation failed — request is malformed or violates business rules | `VALIDATION_FAILED`, `INVALID_*` |
| 401 | Authentication missing or invalid — no valid credentials provided | `AUTHENTICATION_REQUIRED`, `TOKEN_INVALID`, `TOKEN_EXPIRED` |
| 403 | Authentication present but authorization denied — caller cannot do this | `ACCESS_DENIED`, `INSUFFICIENT_PERMISSIONS`, `TENANT_MISMATCH` |
| 404 | Resource not found | `*_NOT_FOUND` |
| 409 | Conflict — resource already exists or state transition not allowed | `DUPLICATE_*`, `CONFLICT_*`, `INVALID_STATE_TRANSITION` |
| 429 | Rate limit exceeded | `RATE_LIMIT_EXCEEDED` |
| 500 | Unexpected server error | `INTERNAL_ERROR` |
| 503 | Downstream service unavailable | `DOWNSTREAM_UNAVAILABLE`, `*_SERVICE_UNAVAILABLE` |

Do not use 422 — use 400 with `VALIDATION_FAILED` and populate `error.details` with field-level messages.

Do not use 200 for errors. Some legacy APIs return `{ "success": false }` with a 200 status. Expeed services do not do this.

---

## Example Responses

### Validation error (400)

```json
{
  "error": {
    "code": "VALIDATION_FAILED",
    "message": "Request validation failed. Check the details field for field-level errors.",
    "details": {
      "fields": [
        {
          "field": "amount",
          "message": "Amount must be greater than zero."
        },
        {
          "field": "currency",
          "message": "Currency must be a valid ISO 4217 code."
        }
      ]
    },
    "traceId": "01HXYZ1234ABCDEF5678",
    "timestamp": "2026-04-12T10:30:00Z"
  }
}
```

### Authentication error (401)

```json
{
  "error": {
    "code": "TOKEN_EXPIRED",
    "message": "The access token has expired. Please refresh your session.",
    "traceId": "01HXYZ9876FEDCBA4321",
    "timestamp": "2026-04-12T10:31:15Z"
  }
}
```

### Internal server error (500)

```json
{
  "error": {
    "code": "INTERNAL_ERROR",
    "message": "An unexpected error occurred. If this persists, contact support with the traceId.",
    "traceId": "01HXYZABCDEF12345678",
    "timestamp": "2026-04-12T10:32:44Z"
  }
}
```

### Rate limit error (429)

```json
{
  "error": {
    "code": "RATE_LIMIT_EXCEEDED",
    "message": "Too many requests. Retry after the indicated time.",
    "details": {
      "retryAfterSeconds": 30,
      "limit": 100,
      "window": "60s"
    },
    "traceId": "01HXYZDEADBEEF999888",
    "timestamp": "2026-04-12T10:33:00Z"
  }
}
```

---

## How to Propagate Errors

When an error crosses service boundaries, preserve the original context while translating it into the calling service's domain.

**At the originating service:** Construct a full error envelope. Include all required fields. Log the error with the traceId.

**At an intermediate service:** If you receive an upstream error and need to propagate it to your caller, do one of the following:
- If the upstream error is meaningful to your caller (e.g., a 404 on a resource your caller requested), translate it into your own error envelope with an appropriate code, and include the upstream traceId in `error.details` for debugging.
- If the upstream error is an implementation detail your caller does not need (e.g., a configuration fetch failing), transform it into a `503 DOWNSTREAM_UNAVAILABLE` with your own error envelope.

**Never pass raw upstream error bodies directly to your caller.** This leaks internal service topology and may expose unintended details.

**Preserve cause chains in logs.** When you catch an upstream error, log the original error (with its message and traceId) at the current service level before constructing your response.

**Propagate traceId through the entire chain.** The same traceId that entered the system at the edge should be present in every log line and every error envelope across all services involved in that request.

---

## Client Expectations

Clients (web, mobile, third-party integrators) should handle the error envelope as follows:

**Always check the HTTP status code first.** Determine the error class (4xx vs 5xx, auth vs validation) from the status code before reading the envelope.

**Branch on `error.code` for programmatic handling.** Display logic or retry logic should key on `error.code`, not `error.message`. Messages may change; codes are stable.

**Display logic by error class:**
- `400 VALIDATION_FAILED`: surface `error.details.fields` messages inline on the form. Do not show the top-level message.
- `401`: redirect to login or trigger token refresh. Do not display the raw message.
- `403`: show a "you don't have permission" message. Do not show the raw error code.
- `404`: show a "not found" state in the UI.
- `429`: back off and retry after `error.details.retryAfterSeconds` if present. Show a "please wait" message.
- `500`/`503`: show a generic error with the traceId so users can report it.

**Retry logic for transient errors:**
- `503` with a `Retry-After` header: respect the header, then retry with exponential backoff.
- `429`: use `error.details.retryAfterSeconds` if present; otherwise back off for 30 seconds.
- `500`: do not retry automatically unless the operation is known to be idempotent.
- `4xx` (other than 429): do not retry — the request is invalid and will fail again.

**Never surface raw `error.message` for 500 errors to end users.** Show a generic message and include the `traceId` as a reference code for support.
