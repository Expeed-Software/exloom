# Expeed Multi-Tenant Patterns

Multi-tenancy means one deployment of your software serves many independent organizations (tenants). Getting it wrong means one tenant's data leaks into another's view — a trust-destroying, potentially legal-liability event. This document defines how Expeed services implement tenancy isolation.

---

## Tenant Identity

Tenant identity must be established from a trusted source, never inferred from user input.

- **Tenant ID in every JWT claim.** The `tenantId` claim is set by apptorID at authentication time and cannot be forged by a client. This is the canonical source of truth for who the caller belongs to.
- **Propagated via HTTP headers on service-to-service calls.** When service A calls service B, it must pass the tenant context as an HTTP header (`X-Tenant-Id`). Service B validates this header against the JWT in the request rather than trusting it blindly. For async flows (queues, jobs), tenant context is serialized as message metadata.
- **Never inferred from user input.** A client must not be able to supply a `tenantId` query parameter, body field, or path segment that the service uses as the authoritative tenant context. The tenant is always taken from the validated JWT claim, never from the request payload.
- **Validate tenant context at every service boundary.** When a request arrives, extract `tenantId` from the JWT. If the JWT is absent, expired, or lacks a `tenantId` claim, reject the request with 401 or 403 before any business logic executes.

---

## Database Strategies

Three strategies exist for isolating tenant data at the database layer. Choose based on your scale, isolation requirements, and operational complexity tolerance.

### (a) Shared schema with tenant column

A single set of tables contains all tenants' data. Every tenant-scoped table has a `tenant_id` column. All queries filter by `tenant_id`.

**Trade-offs:**
- Simplest to operate — one database, one schema migration, one set of backups.
- Lowest infrastructure cost, especially at low tenant counts.
- Cross-tenant contamination risk is highest: a missing WHERE clause leaks data across tenants. Requires rigorous query discipline (see below).
- Poor tenant-level isolation for compliance: if tenant A's data must be purged, you are deleting rows across tables, not dropping a schema.
- Appropriate for: SaaS products at early stage, low compliance burden, 1–500 tenants.

### (b) Row-Level Security (RLS)

Shared schema, but the database enforces tenant filtering at the engine level using database-native RLS policies (PostgreSQL RLS, SQL Server RLS). The application sets a session variable for the current tenant; the database rejects any query that would return another tenant's rows.

**Trade-offs:**
- Isolation enforced by the database, not application code — eliminates the missing-WHERE-clause risk.
- Application still uses a shared schema; migrations are simple.
- Requires careful RLS policy authoring and testing; bypasses in superuser connections are a risk if not locked down.
- Performance overhead from policy evaluation on every query; mitigated with proper indexing on `tenant_id`.
- Appropriate for: services with strict isolation requirements, teams that have had tenant leakage incidents, PostgreSQL-native stacks.

### (c) Schema-per-tenant

Each tenant gets a dedicated database schema (PostgreSQL) or database instance. The application routes connections based on tenant identity.

**Trade-offs:**
- Strongest isolation — a query cannot physically reach another tenant's data.
- Easy tenant data purge: drop the schema.
- Complex to operate: schema migrations must run for every tenant schema, connection pooling is harder, monitoring is multiplied.
- Expensive at scale: 10,000 tenants means 10,000 schemas.
- Appropriate for: regulated industries (healthcare, finance), tenants with contractual data isolation requirements, low-to-medium tenant count with high compliance burden.

---

## Query Discipline

Query discipline is the application-level practice that makes shared schema and RLS safe.

- **Every query touching tenant data MUST include a tenant filter.** There are no exceptions. A query that returns all invoices without a `tenant_id` filter is a cross-tenant leak waiting to happen.
- **Enforce via ORM middleware or repository base class, not caller discipline.** Do not rely on each developer remembering to add the WHERE clause. Implement a base repository class or ORM query interceptor that automatically appends `AND tenant_id = :currentTenant` to every query. Make it impossible to issue a tenant-scoped query without the filter.
- **Never rely on caller discipline alone.** Caller discipline erodes under pressure, during incidents, and when new developers join. Structural enforcement — middleware, base classes, CI checks — is the only reliable mechanism.

```java
// Good: base repository enforces tenant filter automatically
public abstract class TenantScopedRepository<T> {
    protected final TenantContext tenantContext;

    protected Query applyTenantFilter(Query query) {
        return query.setParameter("tenantId", tenantContext.getCurrentTenantId());
    }
}

// Good: usage — tenant filter applied structurally, not manually
public class InvoiceRepository extends TenantScopedRepository<Invoice> {
    public List<Invoice> findByStatus(InvoiceStatus status) {
        return applyTenantFilter(
            em.createQuery("FROM Invoice WHERE status = :status AND tenantId = :tenantId")
              .setParameter("status", status)
        ).getResultList();
    }
}
```

---

## Cross-Tenant Safeguards

Defense-in-depth beyond query discipline.

- **Middleware that rejects requests if tenant context is missing.** Every request handler must be guarded by middleware that validates the tenant context is present, valid, and loaded before the handler executes. Return 401 if the JWT has no `tenantId` claim; return 403 if the tenant is suspended or does not exist.
- **Tests that verify cross-tenant access fails.** See the testing section below. These tests are the safety net for every future change to the query layer.
- **Metrics and alerting on cross-tenant access attempts.** Instrument any point in the code where a tenant boundary check explicitly fails (e.g., a resource was found but belongs to a different tenant). Alert on elevated rates — this pattern may indicate a bug or an active attack.
- **Audit log on cross-tenant authorization failures.** Per `expeed-security-baseline.md`, every authorization denial is an audit event. Cross-tenant denials are particularly important to capture.

---

## Cache Keys

A cache that is not tenant-scoped will serve one tenant's data to another tenant.

- **Always include `tenantId` in cache keys.** This applies to in-process caches (Caffeine, Guava), distributed caches (Redis, Memcached), HTTP response caches, and CDN cache rules.
- **The cache key must be deterministic and unique per tenant.** A safe pattern: `{serviceName}:{tenantId}:{entityType}:{entityId}` or `{tenantId}:{operationName}:{parameters}`.
- **When a tenant's data changes, invalidate only that tenant's cache entries.** Do not flush the entire cache on a per-tenant update — this creates unnecessary load. Scope invalidation to the affected tenant and entity.
- **CDN and HTTP caching require care.** If your API returns tenant-specific data over HTTP, ensure the `Vary` header includes the tenant identifier header, or use cache keys that include the tenant. Never cache a multi-tenant endpoint without verifying that the cache is per-tenant.

```
# Good cache key patterns
invoices:tenant_01HXYZ:list:status=DRAFT
user-permissions:tenant_01HXYZ:user_01ABCD
config:tenant_01HXYZ:feature-flags

# Bad — no tenant scope, will pollute across tenants
invoices:list:status=DRAFT
feature-flags
```

---

## Background Jobs

Background workers operate outside of a request context. They must re-establish tenant context before doing any work.

- **Tenant context must be serialized with the job.** When enqueueing a background job — in a queue, a scheduler, a batch system — the `tenantId` must be stored as part of the job payload or metadata. Do not assume it is available from the environment.
- **Background workers re-establish context before running.** When a worker picks up a job, it reads the `tenantId` from the job payload and establishes the tenant context for that execution — the same context that would be established from a JWT in a web request.
- **Workers must not process jobs without a tenant context.** If a job lacks a `tenantId` (e.g., a legacy job, a corrupted payload), fail the job with a clear error and do not attempt to run business logic that would issue queries without a tenant filter.
- **Scheduled jobs that run for all tenants must iterate explicitly.** A job that processes all tenants must load the list of active tenants and run each tenant's work in a separate context. Do not run cross-tenant logic in a single pass that bypasses tenant filtering.

```python
# Good: tenant context restored from job payload before any work
def process_invoice_reminder_job(job: Job):
    tenant_id = job.metadata["tenantId"]
    if not tenant_id:
        raise JobConfigurationError("tenantId missing from job metadata")

    with tenant_context(tenant_id):
        invoices = invoice_repo.find_overdue()  # tenant filter applied automatically
        for invoice in invoices:
            notification_service.send_reminder(invoice)
```

---

## Testing Multi-Tenant Code

Tests for multi-tenant code must verify not just that the right data is returned, but that the wrong data is not returned.

- **Every test that exercises a tenant-scoped query must also verify that a different tenant's data is NOT returned.** This is the key discipline. A test that only asserts "tenant A gets their invoices" is incomplete. Add an assertion that tenant B's invoices are absent from the result.
- **Use two distinct tenant fixtures in every multi-tenant test.** Create test data for at least two tenants. Exercise the code as tenant A and assert that tenant B's data does not appear. Then exercise as tenant B and assert tenant A's data does not appear.
- **Test that the tenant filter enforcement cannot be bypassed.** If you use a base repository class with automatic tenant filtering, test that calling the repository without an active tenant context throws an error rather than returning all rows.
- **Test cross-tenant ownership checks.** If tenant A tries to access a resource that belongs to tenant B (by guessing the resource ID), the service must return 403 or 404, never the resource. Write a test for this.

```python
def test_invoice_list_returns_only_current_tenant_invoices():
    tenant_a = create_test_tenant()
    tenant_b = create_test_tenant()
    invoice_a = create_invoice(tenant=tenant_a)
    invoice_b = create_invoice(tenant=tenant_b)

    with tenant_context(tenant_a):
        results = invoice_repo.find_all()

    result_ids = [r.id for r in results]
    assert invoice_a.id in result_ids       # tenant A's invoice is present
    assert invoice_b.id not in result_ids   # tenant B's invoice is absent


def test_cross_tenant_access_returns_403():
    tenant_a = create_test_tenant()
    tenant_b = create_test_tenant()
    invoice_b = create_invoice(tenant=tenant_b)

    response = api_client.get(
        f"/invoices/{invoice_b.id}",
        headers=auth_headers(tenant_a)
    )

    assert response.status_code == 403
```
