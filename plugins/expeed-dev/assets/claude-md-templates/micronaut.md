# CLAUDE.md — Micronaut

## Project Overview

[TBD — fill in: what this service does, who uses it, and where it fits in the system.]

- **Service name:** [TBD]
- **Team owner:** [TBD]
- **Port (local):** [TBD, default 8080]
- **Database:** [TBD — e.g., PostgreSQL 15]

## Stack

- **Language:** Java 21+
- **Framework:** Micronaut 4.x
- **Build tool:** Gradle (`./gradlew`)
- **Persistence:** Micronaut Data (JPA or JDBC — detect from project)
- **HTTP client:** Micronaut declarative `@Client`
- **Migrations:** Flyway (Micronaut default)
- **GraalVM native:** optional — check `build.gradle` for `graalvmNative` plugin

## Conventions

Follow Expeed coding conventions (`expeed-coding-conventions.md`) plus these Micronaut-specific rules:

### Dependency Injection
- Use Micronaut's compile-time DI — annotations are processed at build time, not runtime.
- `@Singleton`, `@Prototype`, `@RequestScope` for bean scopes; choose deliberately.
- Constructor injection is preferred; Micronaut supports it natively.
- No Spring annotations (`@Autowired`, `@Component`, `@Service`) — use Micronaut equivalents.

### Controllers and Clients
- Use `@Controller("/path")` for HTTP endpoints.
- Use `@Client("service-id")` or `@Client("${service.url}")` for declarative HTTP clients.
- Keep controllers thin: validate, delegate to `@Singleton` service, return response.

### DTOs and Records
- Prefer Java records for immutable request/response DTOs.
- Annotate with `@Introspected` when used with Micronaut serialization (Jackson or Serde).

### Error Handling
- Implement the Expeed error envelope via `@Error(global = true)` handlers or
  `ExceptionHandler<T>` implementations.
- All unhandled exceptions must produce a structured JSON error body.
- Centralize exception-to-status mapping; do not scatter `@Error` across controllers.

### Configuration
- Externalize all tunable values via `application.yml`.
- Use `@ConfigurationProperties` for typed config; pair with `@Requires` for conditional beans.
- Never hardcode URLs, credentials, timeouts, or port numbers in source.

### Naming
- Packages: `com.expeed.<service>.<layer>` (controller, service, repository, domain, config).
- No `-Impl` suffix unless the interface/implementation split is genuinely necessary.

## Testing

- **Unit tests:** JUnit 5. Mock collaborators with Mockito or Micronaut's `@MockBean`.
- **Integration tests:** `@MicronautTest` + Testcontainers for real database/infrastructure.
- **HTTP layer:** `@MicronautTest` with the embedded server + `@Client` injection.
- **Test naming:** `<ClassUnderTest>Test` for units, `<ClassUnderTest>IT` for integration.

### Testcontainers requirement
Use Testcontainers **1.21.3 or later**. The Micronaut BOM ships 1.20.x which is incompatible
with Docker Engine 29.x. Pin explicitly in `gradle.properties` and override the BOM:

```groovy
// gradle.properties
testcontainersVersion=1.21.3

// build.gradle
testImplementation(platform("org.testcontainers:testcontainers-bom:${testcontainersVersion}"))
testImplementation("org.testcontainers:testcontainers")
testImplementation("org.testcontainers:postgresql")  // adjust per DB
```

## Running Locally

```bash
./gradlew run
```

For continuous development with auto-reload:
```bash
./gradlew -t run   # continuous build + restart
```

Ensure required environment variables are set (see `.env.example` or `application-local.yml`).

## Common Commands

```bash
# Run unit tests
./gradlew test

# Run all checks (test + lint + static analysis)
./gradlew check

# Build shadow/fat JAR
./gradlew shadowJar

# Build native binary (if GraalVM configured)
./gradlew nativeCompile

# Apply code formatting (if Spotless configured)
./gradlew spotlessApply
```

## Expeed Baselines

This project follows Expeed baselines from the expeed-dev plugin:

- Error envelope: see `references/expeed-error-envelope.md`
- Logging: see `references/expeed-logging-conventions.md`
- Security: see `references/expeed-security-baseline.md`
- Review checklist: see `references/expeed-review-checklist.md`

## Overrides

_(Empty by default — use this section to explicitly override any Expeed baseline with a justification)_
