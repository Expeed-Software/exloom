# Expeed Security Baseline

Minimum security practices for every Expeed project. Not a replacement for security review — a floor. If your project is regulated (PCI, HIPAA, SOC 2) or handles particularly sensitive data, additional controls apply beyond what is documented here.

---

## Secrets Handling

A secret that reaches source control is a compromised secret, full stop.

- **Never commit secrets to git.** API keys, database passwords, JWT signing keys, OAuth client secrets, and service account credentials must not appear in any file that is or could be committed. This includes test configuration files, example configs, and commented-out code.
- **Always read secrets from the environment or a secret manager.** Acceptable sources: environment variables, AWS Secrets Manager, HashiCorp Vault, Azure Key Vault, GCP Secret Manager. Never hardcode secrets in application.properties, application.yml, or any config file that is committed.
- **Rotate on suspicion.** If there is any possibility a secret was exposed — committed to a branch, logged, included in an error message — rotate it immediately, do not wait to confirm. Rotation is cheap; a compromised credential is not.
- **Never log secrets.** Do not log tokens, passwords, connection strings, or signing keys at any level. See `expeed-logging-conventions.md`.
- **Never return secrets in responses.** API responses, error envelopes, and diagnostic endpoints must not include credentials, tokens (beyond the access token being issued), or internal service keys.
- **Add secret-detection to CI.** Use `detect-secrets`, `trufflehog`, or equivalent in the CI pipeline to catch accidental commits before they reach the main branch.

---

## Authentication

Expeed uses apptorID as the identity provider for all applications.

- **Prefer OAuth2/OIDC via apptorID.** Do not build custom username/password authentication unless there is a documented reason apptorID cannot meet the requirement. Use the standard PKCE flow for browser-based apps and client credentials for service-to-service.
- **Validate JWTs on every request.** Every protected endpoint must validate the JWT: signature (using the provider's public key), expiry (`exp` claim), audience (`aud` claim), issuer (`iss` claim). Do not skip validation for "internal" services — compromised internal services are a common attack path.
- **Use short-lived access tokens with refresh.** Access tokens should have a TTL of 15–60 minutes. Refresh tokens should be rotatable and revocable. Do not issue long-lived access tokens as a convenience workaround.
- **Support revocation.** Use apptorID's token revocation endpoint when a user logs out or a compromise is suspected. Services that cache token validation results must respect the revocation check or use a short enough cache TTL that revoked tokens expire quickly.
- **Do not roll your own crypto.** Use the apptorID SDK or a well-maintained JWT library. Do not implement JWT parsing or signature validation manually.

---

## Authorization

Authentication confirms who the caller is. Authorization decides what they are allowed to do. These are separate concerns and must be implemented separately.

- **Explicit over implicit.** Every protected operation must have an explicit authorization check. Do not assume that because a user is authenticated they are authorized for every action.
- **Deny by default.** If there is no explicit rule granting access, access is denied. Never default to permissive.
- **Check at the boundary.** Authorization checks belong in the controller, handler, or API gateway layer — at the point where the request enters your service. Do not rely on business logic layers to enforce authorization, because call paths can change.
- **Do not check inside business logic as the only check.** A service method that checks authorization inside it may be called from a path that bypasses that check. The boundary check is mandatory; an additional in-service check is defense-in-depth, not a substitute.
- **Include tenant context in every authorization decision.** In multi-tenant systems, verify that the resource being accessed belongs to the caller's tenant. See `expeed-multi-tenant-patterns.md`.

---

## Input Validation

Every piece of data that enters your system from the outside world is untrusted.

- **Validate at the boundary.** Validate inputs when they arrive — at the API controller, message consumer, or file importer. Do not pass raw external input into the system and validate it later.
- **Allowlists over denylists.** Define what is acceptable (valid email format, amount between 0.01 and 999999.99, status one of DRAFT/SUBMITTED/PAID) rather than trying to reject known bad values. Denylists are always incomplete.
- **Validate types, ranges, formats, and lengths.** Do not assume that because a field is a number in your schema it will arrive as a number. Validate that it is a number, that it is in the expected range, and that it does not exceed the maximum allowed value.
- **Reject unknown fields.** Do not silently ignore unexpected fields in request payloads. Fail fast on unexpected input, or explicitly discard and log it. Unknown fields can be a sign of a versioning mismatch or an injection attempt.
- **File uploads need extra care.** Validate MIME type from the file contents (not the `Content-Type` header), enforce size limits before reading the entire file, and never use user-supplied filenames in filesystem paths.

---

## SQL Injection

SQL injection remains one of the most prevalent and devastating vulnerabilities. The defense is simple and non-negotiable.

- **Parameterized queries only.** Every query that includes external data must use parameterized queries or prepared statements. The database driver handles escaping, not your code.
- **No string concatenation into SQL.** This includes f-strings, string format, concatenation operators, and template literals. There is no safe way to build SQL by concatenating untrusted input.
- **No user input in table or column names without an allowlist.** Parameterization does not work for identifiers (table names, column names). If you must accept dynamic table or column names, validate against an explicit allowlist of known-safe values before constructing the query.
- **ORMs are not magic protection.** Most ORMs are safe by default but provide escape hatches (raw query methods, native queries). These escape hatches carry the same SQL injection risk as hand-written SQL. Apply the same rules.

```java
// Good: parameterized
PreparedStatement stmt = conn.prepareStatement(
    "SELECT * FROM invoices WHERE tenant_id = ? AND invoice_id = ?"
);
stmt.setString(1, tenantId);
stmt.setString(2, invoiceId);

// Bad: concatenation — never do this
String sql = "SELECT * FROM invoices WHERE tenant_id = '" + tenantId
    + "' AND invoice_id = '" + invoiceId + "'";
```

---

## XSS / CSRF

Cross-site scripting and cross-site request forgery are the dominant browser-side vulnerabilities.

- **Escape output context-aware.** HTML context, JavaScript context, URL context, and CSS context each require different escaping. Use a templating engine that escapes by default (React's JSX, Angular templates, Thymeleaf with `th:text`, etc.). Never insert untrusted content into the DOM using raw HTML injection APIs.
- **Content-Security-Policy header.** Set a CSP header that restricts script sources. Start with `default-src 'self'` and expand only where necessary with explicit allowlists.
- **CSRF tokens on state-changing requests.** All POST, PUT, PATCH, and DELETE requests from browser clients must include a CSRF token tied to the user's session. Verify it server-side before processing.
- **SameSite cookies.** Set `SameSite=Strict` or `SameSite=Lax` on session and auth cookies. This prevents cookies from being sent on cross-site requests, which is the mechanism CSRF exploits.
- **`Secure` and `HttpOnly` cookie flags.** Auth cookies must have `Secure` (HTTPS only) and `HttpOnly` (not accessible to JavaScript) set. This limits the damage from both network interception and XSS.

---

## Dependencies

Third-party code is your code once it's in your build. Vulnerabilities in dependencies are your vulnerabilities.

- **Scan regularly.** Use Snyk, Dependabot, OWASP Dependency-Check, or an equivalent tool in CI. New PRs should fail if they introduce a dependency with a critical or high-severity known vulnerability.
- **Patch critical vulnerabilities within 24 hours.** When a critical CVE is published for a dependency you use, patch it in the next business day. High-severity vulnerabilities should be patched within one week. This is a process expectation, not just a recommendation.
- **No pinned-and-forgotten versions.** Pinning a dependency to an old version to avoid an upgrade is acceptable temporarily. It must be tracked as a ticket and not left indefinitely. Stale pins accumulate unpatched CVEs.
- **Review new dependencies before adding them.** Before adding a new library, verify: Is it actively maintained? Does it have a history of CVEs? Is there a lighter-weight alternative already in the project? Does it pull in a large transitive dependency tree?
- **Transitive dependencies count.** A vulnerability in a transitive dependency is just as dangerous as one in a direct dependency. Scanning tools cover transitive deps — make sure yours is configured to do so.

---

## Audit Logging

Audit logs answer the question "who did what, when, to which resource?" They are distinct from application logs (which answer "is the system healthy?") and must be preserved even if application logs are not.

Every Expeed service must audit-log the following events:

- **Authentication events:** successful login, failed login (with reason), logout, token refresh, password change, account locked.
- **Authorization failures:** every time a caller is denied access to a resource, log the caller identity, the resource, and the action attempted.
- **Sensitive data access:** access to PII, financial records, health data, or other data classified as sensitive. Log who accessed what, not the data itself.
- **Configuration changes:** changes to service configuration, feature flags, security settings, or tenant settings.
- **Admin actions:** any action taken by an operator or support user that affects user data.

Audit log requirements:

- Audit logs must be append-only. Application code must not have the ability to delete or modify audit log entries.
- Preserve audit logs for the retention period specified in the data handling policy (check with legal/compliance for your service). The default minimum is 1 year.
- Audit logs must include: timestamp (UTC), actor identity (userId or service identity), action, resource type, resource ID, outcome (success/failure), traceId.
- Audit logs should be written to a separate destination from application logs to prevent accidental overwrite or cleanup.

---

## OWASP Top 10 Quick Reference

The OWASP Top 10 describes the most critical web application security risks. Expeed's handling for each:

1. **Broken Access Control** — Expeed handling: deny-by-default authorization, tenant isolation enforced at query layer (see `expeed-multi-tenant-patterns.md`).
2. **Cryptographic Failures** — Expeed handling: secrets in secret manager, HTTPS enforced, no custom crypto, short-lived tokens.
3. **Injection** — Expeed handling: parameterized queries only, input validation at boundary, no dynamic identifiers from user input.
4. **Insecure Design** — Expeed handling: threat modeling during plan phase, security review for high-risk features, this baseline as minimum.
5. **Security Misconfiguration** — Expeed handling: infrastructure-as-code reviewed, default credentials never used, CSP and security headers set, error messages sanitized.
6. **Vulnerable and Outdated Components** — Expeed handling: Snyk/Dependabot in CI, critical CVEs patched within 24h, no pinned-and-forgotten versions.
7. **Identification and Authentication Failures** — Expeed handling: apptorID for all auth, short-lived JWTs, token revocation, no custom auth schemes.
8. **Software and Data Integrity Failures** — Expeed handling: signed artifacts in CI/CD, dependency checksums verified, supply chain scanning.
9. **Security Logging and Monitoring Failures** — Expeed handling: structured logs with traceId, audit logs for sensitive events, alerting on auth failures, this logging baseline.
10. **Server-Side Request Forgery (SSRF)** — Expeed handling: allowlist outbound URLs where services make user-influenced requests, block access to instance metadata endpoints.
