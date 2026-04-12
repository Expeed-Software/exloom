# CLAUDE.md — Spring Boot

## Project Overview

[TBD — fill in: what this service does, who uses it, and where it fits in the system.]

- **Service name:** [TBD]
- **Team owner:** [TBD]
- **Port (local):** [TBD, default 8080]
- **Database:** [TBD — e.g., PostgreSQL 15]

## Stack

- **Language:** Java 21+
- **Framework:** Spring Boot 3.x
- **Build tool:** Maven (`./mvnw`) or Gradle (`./gradlew`) — detect from project root
- **Persistence:** Spring Data JPA + Hibernate
- **Security:** Spring Security 6.x
- **HTTP client:** Spring WebClient (reactive) or RestTemplate (avoid new usage)
- **Migrations:** Flyway or Liquibase — detect from dependencies

## Conventions

Follow Expeed coding conventions (`expeed-coding-conventions.md`) plus these Spring-specific rules:

### Dependency Injection
- **Constructor injection only.** Never use `@Autowired` on fields or setters.
- For single-constructor classes, omit `@Autowired` entirely (Spring infers it).
- Lombok `@RequiredArgsConstructor` is acceptable if the project already uses Lombok.

### DTOs and Records
- Prefer Java records for immutable DTOs (request/response bodies, projections).
- Use records for value objects; use classes only when mutability is genuinely required.

### Error Handling
- Implement the Expeed error envelope via `@RestControllerAdvice`.
- All unhandled exceptions must produce a structured JSON error body — no stack traces to clients.
- Map domain exceptions to HTTP status codes in one central advice class.

### Controllers
- Keep controllers thin: validate input, delegate to service, return response.
- Use `@Valid` / `@Validated` on request bodies; let the advice handle `MethodArgumentNotValidException`.
- No business logic inside `@RestController` classes.

### Transactions
- `@Transactional` belongs on service methods, not controllers or repositories.
- Default propagation is fine for most cases; document deviations.

### Configuration
- Externalize all tunable values via `application.yml` (not `.properties`).
- Use `@ConfigurationProperties` records for typed config binding.
- Never hardcode URLs, credentials, timeouts, or port numbers in source.

### Naming
- Packages: `com.expeed.<service>.<layer>` (controller, service, repository, domain, config).
- Classes: `UserService`, `UserController`, `UserRepository` — no `Impl` suffix unless unavoidable.

## Testing

- **Unit tests:** JUnit 5 + Mockito. Test service layer in isolation — mock repositories.
- **Integration tests:** `@SpringBootTest` + Testcontainers for real database/infrastructure.
- **HTTP layer:** `@WebMvcTest` + MockMvc for controller slice tests.
- **Test naming:** `<ClassUnderTest>Test` for units, `<ClassUnderTest>IT` for integration.

### Testcontainers requirement
Use Testcontainers **1.21.3 or later**. The Spring BOM ships 1.20.x which is incompatible
with Docker Engine 29.x. Pin explicitly:

```groovy
// gradle.properties
testcontainersVersion=1.21.3

// build.gradle
testImplementation(platform("org.testcontainers:testcontainers-bom:${testcontainersVersion}"))
```

For Maven:
```xml
<testcontainers.version>1.21.3</testcontainers.version>
```

## Running Locally

```bash
# Maven
./mvnw spring-boot:run

# Gradle
./gradlew bootRun
```

Ensure required environment variables are set (see `.env.example` or `application-local.yml`).

## Common Commands

```bash
# Run tests (Maven)
./mvnw test

# Run tests + integration tests (Maven)
./mvnw verify

# Apply code formatting (Maven + Spotless)
./mvnw spotless:apply

# Run tests (Gradle)
./gradlew test

# Run all checks (Gradle)
./gradlew check

# Apply code formatting (Gradle + Spotless)
./gradlew spotlessApply

# Build artifact
./mvnw package -DskipTests   # Maven
./gradlew build -x test      # Gradle
```

## Expeed Baselines

This project follows Expeed baselines from the expeed-dev plugin:

- Error envelope: see `references/expeed-error-envelope.md`
- Logging: see `references/expeed-logging-conventions.md`
- Security: see `references/expeed-security-baseline.md`
- Review checklist: see `references/expeed-review-checklist.md`

## Overrides

_(Empty by default — use this section to explicitly override any Expeed baseline with a justification)_
