# FIXBACK Login Delivery Plan

**Status:** Proposed execution baseline  
**Version:** 1.0  
**Date:** 2026-12-12  
**Target:** Working development login with verified rate limiting and timeout behavior  
**Scope:** Username/password authentication only

---

> **Implementation status update, December 16, 2026:** This document records the original username/password login delivery baseline and its historical scope. Its earlier exclusions for registration and account recovery are no longer current. Login now uses the real Flutter-to-Go API; Sign Up uses registration OTP, a one-time registration grant, account creation, and session issuance; Forgot Account uses the recovery API; and Remember Me selects a server-enforced refresh-session lifetime. See [AUTH_FRONTEND_BACKEND_INTEGRATION.md](../implementation/AUTH_FRONTEND_BACKEND_INTEGRATION.md) for the current endpoint contract, local environment requirements, migration, and operational steps. The original batch notes below remain as historical planning context, not a statement that registration or recovery is unavailable.

## 1. Goal

Deliver one complete development authentication flow:

1. A development user can authenticate from the Flutter login screen.
2. The Go API verifies the username and password against PostgreSQL.
3. A successful login creates a persistent refresh session and returns an access/refresh token pair.
4. Failed credentials return a generic response.
5. Repeated failed attempts are rate-limited by the backend.
6. API and Flutter request timeouts are handled predictably and can be tested.
7. Refresh and logout behavior is covered by automated tests.

The backend and PostgreSQL remain the source of truth. The Flutter UI must not simulate authentication in the completed flow.

## 2. Explicit Scope Boundaries

Included:

- Development username/password login.
- PostgreSQL user lookup and refresh-session persistence.
- Access-token verification, refresh rotation, logout and logout-all.
- Backend rate limiting and Retry-After behavior.
- API request deadlines and Flutter network timeout handling.
- Development-only user bootstrap for local testing.
- Unit, HTTP, database integration, Flutter, and end-to-end verification.
- Local development setup documentation and repeatable migration instructions.

Excluded:

- User registration and account creation endpoints.
- Google Sign-In integration.
- Apple Sign-In integration.
- Phone/email OTP and password recovery.
- Production deployment and multi-region/distributed rate-limit infrastructure.
- Feed, Ticket, and ML implementation.

The existing Google and Apple UI controls may remain as unavailable placeholders. They must not be represented as working authentication methods. Registration remains unavailable.

## 3. Verified Starting Position

The following files currently exist on main:

- internal/application/auth/login.go
- internal/application/auth/session.go
- internal/infrastructure/persistence/postgres/auth_repository.go
- internal/infrastructure/persistence/postgres/session_repository.go
- internal/platform/security/password/argon2id.go
- internal/platform/security/token/jwt.go
- internal/platform/security/token/refresh.go
- internal/transport/http/handler/auth.go
- internal/transport/http/middleware/authentication.go
- internal/transport/http/router/router.go
- Authentication migrations 000003 through 000007
- tests/internal/batch_1_api_test.go
- tests/internal/batch_2_api_test.go
- Flutter login presentation under mobile/user/lib/features/auth/presentation/

The login page still uses a fixed visual result and a delayed mock request. The mobile package does not yet have an HTTP client dependency. Batch 2 tests cover the login core, but the new session, token, handler, and authentication middleware components do not yet have equivalent dedicated test coverage.

No repository-level migration runner or GitHub Actions test workflow was found during the initial audit. No remote test execution is claimed by this plan.

## 4. Batch Sequence

Each batch is a bounded unit of work. Production code and centralized tests remain separate. A batch is complete only after its stated tests have actually run and the evidence is recorded.

### Batch 3 - Repository Hygiene and Database Migration Consistency

**Purpose:** Make the repository and local database setup repeatable before extending authentication.

Work:

- Remove generated executables, .dart_tool, and Flutter build/test cache artifacts from Git tracking.
- Extend .gitignore for Go, Flutter, Dart, and local environment files.
- Restore migration documentation.
- Correct the misplaced 000007 down migration so up/down files share the migration root.
- Resolve the duplicate active-username index using a forward-only migration if earlier migrations may already have been applied. Do not silently rewrite deployed migration history.
- Document the expected migration command and database prerequisites.
- Add a safe development configuration example without committing actual secrets.

Acceptance:

- No generated executable or machine-local build/cache artifact remains tracked.
- Every migration version has a correctly paired up/down file.
- A clean PostgreSQL database can apply all migrations in order.
- The existing database can be upgraded without editing previously applied migration files.
- Rollback behavior is documented and checked.

Tests/evidence:

- Migration inventory check.
- Apply-all test against PostgreSQL.
- Upgrade test from the current schema state.
- Rollback/re-apply check for the newest migration.

### Batch 4 - Session and Token Verification

**Purpose:** Verify the session implementation already present before relying on it from the client.

Work:

- Add centralized tests for SessionService.
- Add JWT and opaque refresh-token unit tests.
- Add PostgreSQL integration tests for session creation, token rotation, logout, logout-all, inactive accounts, and token reuse detection.
- Verify concurrent refresh attempts cannot produce two active tokens in one family.
- Verify account-level session mutations use a consistent lock order.
- Decide and document access-token revocation semantics. The current middleware verifies JWT claims but does not check whether the corresponding session family remains active. A logout therefore revokes refresh capability, while an already-issued access token may remain usable until its 15-minute expiry unless a revocation check is added.

Acceptance:

- Session state transitions are deterministic and transactionally correct.
- A rotated token cannot be reused successfully.
- Concurrent refresh attempts cannot leave multiple active generations.
- Logout and logout-all behavior matches the documented access-token revocation decision.
- No raw refresh token is stored in PostgreSQL or logged.

Tests/evidence:

- Session service unit tests with deterministic fakes.
- JWT signature, claim, expiry, issuer, audience, malformed-token, and tampering tests.
- Refresh-token format, entropy, canonical encoding, and keyed-hash tests.
- PostgreSQL integration tests, including concurrent refresh and revocation cases.
- Race test for concurrency-sensitive Go packages.

### Batch 5 - Backend Rate Limiting and Request Deadlines

**Purpose:** Protect the login endpoint and make slow or stalled requests produce controlled outcomes.

Work:

- Add backend-enforced login rate limiting. The client countdown is presentation only and must never be trusted as an enforcement mechanism.
- Use bounded, concurrency-safe limiter state with expiry and an injectable clock for deterministic tests.
- Key attempts using server-observed client information and a normalized username. Add an IP-level ceiling to limit username spraying from one source.
- Avoid global account lockout based only on username, which could be abused to deny service to another user.
- Return HTTP 429 with a stable error code and Retry-After.
- Add configurable request/database deadlines and map actual deadline expiry to a controlled timeout response.
- Ensure cancellation is propagated through repository operations.
- Keep limiter storage behind an interface. The initial development implementation may be in-memory; document that it is not distributed and is not suitable for multiple API replicas without a shared store.

Provisional development defaults, subject to tuning against tests:

- 5 failed attempts per IP/normalized-username pair in a 60-second window.
- 30-second cooldown after the threshold is reached.
- Separate IP-level ceiling to constrain broad credential spraying.
- 8-second server-side auth request deadline.
- 10-second Flutter HTTP request timeout.

These values must be configurable, not hidden constants.

Acceptance:

- Successful login clears the relevant failed-attempt state.
- Invalid credentials increment the intended counters.
- Requests over the limit are rejected before password hashing and database lookup.
- Retry-After is positive and consistent with the remaining cooldown.
- Expired limiter entries are removed or reclaimed.
- A cancelled/deadline-exceeded request does not continue creating a refresh session.
- Timeout and rate-limit responses do not leak internal details.

Tests/evidence:

- Threshold boundary tests.
- Window and cooldown expiry tests using a fake clock.
- Parallel/concurrent attempt tests under go test -race.
- HTTP tests for 401, 429, Retry-After, and timeout responses.
- Request cancellation and database timeout tests.

### Batch 6 - Flutter Development Login Integration

**Purpose:** Replace the visual login simulation with the real API.

Work:

- Add a cross-platform HTTP client and a configurable API base URL.
- Separate authentication API calls from presentation widgets.
- Replace _visualLoginResult and Future.delayed with a real login request.
- Parse the API token response and map invalid credentials, rate limiting, timeout, network failure, and server failure into UI states.
- Drive the countdown from the server's Retry-After value. The UI must not invent a cooldown independent of the server.
- Prevent duplicate submissions while a request is active.
- Add token storage using an appropriate platform-backed secure-storage strategy. Document web-specific limitations and avoid treating browser storage as equivalent to native secure storage.
- Keep password input untrimmed. Keep Google and Apple unavailable. Keep registration unavailable.
- Preserve the existing visual design and notification components unless a change is required for integration.

Acceptance:

- A valid development account can log in from Flutter against the local Go API.
- Incorrect credentials produce the generic login message.
- A 429 response disables submission for the server-provided cooldown.
- Network errors and timeout show distinct, recoverable UI feedback.
- No password or token is written to logs.
- Google, Apple, and registration do not accidentally invoke fake successful flows.

Tests/evidence:

- API client unit tests using a mock HTTP transport.
- Timeout, malformed response, 401, 429, and 5xx mapping tests.
- Widget tests for loading, success, invalid credentials, countdown, timeout, and retry.
- Flutter analyze and test output.

### Batch 7 - Development User Bootstrap and End-to-End Verification

**Purpose:** Prove the full development flow without creating a public registration feature.

Work:

- Add a development-only user bootstrap command or script.
- Require an explicit development environment and explicit username/password input.
- Hash the development password with the production Argon2id implementation.
- Refuse to run outside APP_ENV=development.
- Do not commit development credentials or seed a default password.
- Document generation of the JWT signing key and refresh-token pepper.
- Run the real Go API, apply migrations, create a development account, and connect Flutter.
- Verify login, refresh, logout, rate limiting, cooldown recovery, request timeout, and invalid credentials.

Acceptance:

- One explicit development user can authenticate from the Flutter app.
- A successful login creates one active refresh session in PostgreSQL.
- Refresh rotates the token and invalidates the previous refresh token.
- Logout revokes the relevant session family.
- Rate-limit tests demonstrate both rejection and recovery after cooldown.
- Timeout tests demonstrate client feedback and server cancellation behavior.
- The flow works without Google, Apple, or registration.

Tests/evidence:

- End-to-end run against real PostgreSQL.
- API response and database-state assertions.
- Rate-limit threshold and cooldown run.
- Delayed-server/client-timeout run.
- Flutter development login run.
- Final test summary with exact commands and outputs.

### Batch 8 - CI and Completion Gate

**Purpose:** Prevent regressions after the development login is accepted.

Work:

- Add GitHub Actions for Go tests, race-sensitive auth tests, migration checks, and Flutter analyze/widget tests.
- Add a PostgreSQL service for database integration tests.
- Ensure secrets are supplied through CI configuration, not committed files.
- Publish a concise developer runbook for reproducing the full flow.

Acceptance:

- CI runs on pushes to main.
- Required checks pass on the final implementation commit.
- A developer can reproduce the login flow using the documented commands.
- The repository records exact test commands, outcomes, and known limitations.

## 5. Cross-Batch Guardrails

- Do not implement registration, Google Sign-In, Apple Sign-In, OTP, or password recovery in this delivery.
- Do not replace PostgreSQL with mock data for runtime authentication.
- Do not put production fixtures or development credentials in source control.
- Do not trust client-side rate-limit countdowns.
- Do not log passwords, hashes, raw access tokens, or raw refresh tokens.
- Do not rewrite applied migrations; use forward migrations for schema corrections.
- Do not claim a test passed unless its command was run and output was inspected.
- Keep tests centralized under tests/internal for Go batch tests; package-local existing tests may remain where already present.
- Preserve the existing Location API, design-system tokens, and current login visual baseline.
- Do not begin the next batch until the current batch's tests and acceptance criteria have been reviewed.

## 6. Current Status

| Batch | Status |
|---|---|
| Batch 1 - API foundation | Previously implemented; prior local test output was reported as passing. |
| Batch 2 - Login core | Present on main; prior formatting was recorded, but current remote test execution has not been independently verified. |
| Batch 3 - Repository and migration consistency | Not started |
| Batch 4 - Session and token verification | Not started |
| Batch 5 - Rate limiting and request deadlines | Not started |
| Batch 6 - Flutter API integration | Not started |
| Batch 7 - Development bootstrap and end-to-end verification | Not started |
| Batch 8 - CI and completion gate | Not started |

## 7. Change Log

- 2026-12-12: Created the delivery plan from the current main repository audit. Recorded existing implementation, gaps, explicit exclusions, batch acceptance criteria, and the development-login completion gate.
