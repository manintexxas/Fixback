# FIXBACK Login Flow Requirements and Traceability Matrix

**Status:** draft normative acceptance contract for the current username-password login phase.  
**Security review method:** the supplied `sec(5).md`.  
**Test philosophy:** requirements first; production code is the subject under test, not the source of expected behavior.

### Requirement provenance

- **Confirmed project decisions:** this phase covers username/password login only; username matching is case-insensitive in the agreed ASCII normalization domain; original username casing is retained; a soft-deleted username can be reused; explicit logout/revocation controls session persistence.
- **Security baseline specified by this test contract:** Argon2id minimum parameters, HS256 access JWT properties, 15-minute maximum access-token lifetime, 32-byte opaque refresh tokens, HMAC-SHA-256 refresh-token storage, bounded request sizes, and the public response/status contract. These are normative in this draft, but any detail not already recorded in an approved FIXBACK decision/ADR should be ratified before this suite becomes a release gate.
- **Implementation independence:** expected behavior and failure conditions are declared below. Production package/function names are not used to generate scenarios. Existing implementation details are consulted only for integration wiring and for documenting known conflicts, never as proof that a requirement is satisfied.

## 1. Scope

This package covers the end-user username/password authentication flow and its session lifecycle. It does not define registration or provider authentication.

In scope:

- username/password sign-in;
- username identity rules;
- password verification and public error behavior;
- login rate limiting;
- access-token and refresh-token properties;
- session persistence and revocation;
- PostgreSQL persistence invariants;
- authentication audit events;
- adversarial input, concurrency, fuzzing, stress, and performance checks.

Out of scope for this phase: registration, email or phone verification, password recovery, Google/Apple login, admin identity, Location, and Flutter presentation behavior.

## 2. Normative requirement catalog

The words **MUST**, **MUST NOT**, and **SHOULD** are testable requirement language.

| ID | Status | Requirement |
|---|---|---|
| LF-IDENT-001 | REQUIRED | Login MUST identify an account using username and password only. |
| LF-IDENT-002 | REQUIRED | Username lookup and active-account uniqueness MUST be case-insensitive for the agreed ASCII normalization domain. |
| LF-IDENT-003 | REQUIRED | The original username casing MUST be preserved for display and storage. Authentication normalization MUST NOT rewrite the stored display value. |
| LF-IDENT-004 | REQUIRED | A soft-deleted account MUST NOT reserve its former username; a new active account may reuse it. Existing historical records remain attached to the old immutable user ID. |
| LF-PASS-001 | REQUIRED | Passwords MUST be verified using Argon2id; plaintext passwords MUST NOT be stored. |
| LF-PASS-002 | REQUIRED | The baseline Argon2id profile MUST use version 19, at least 19,456 KiB memory, at least 2 iterations, at least 1 lane, at least 16 bytes of salt, and at least 32 bytes of derived key. |
| LF-PASS-003 | REQUIRED | Password verification MUST not disclose stored hashes or supplied passwords through HTTP responses or authentication-event storage. |
| LF-ERR-001 | REQUIRED | Unknown username, wrong password, and inactive-account login MUST expose the same public authentication error shape and status. |
| LF-ERR-002 | REQUIRED | Malformed, oversized, ambiguous, or unsupported login payloads MUST be rejected before authentication succeeds. |
| LF-ERR-003 | REQUIRED | Internal dependency errors MUST not disclose database, repository, hash, or token details to the caller. |
| LF-RATE-001 | REQUIRED | Login attempts MUST be rate-limited by the agreed account/IP dimensions. A limit response MUST include a positive `Retry-After` value. |
| LF-RATE-002 | REQUIRED | Untrusted `X-Forwarded-For` values MUST NOT let a caller rotate the perceived client IP and bypass IP limits. Forwarded addresses may only be trusted behind explicitly configured trusted proxies. |
| LF-TOKEN-001 | REQUIRED | Access tokens MUST be signed JWTs using the approved HS256 baseline and required issuer, audience, subject, session-family, token-ID, issued-at, and expiry claims. The verifier MUST reject altered signatures and unsupported algorithms. |
| LF-TOKEN-002 | REQUIRED | Access-token expiry MUST be positive, bounded by the agreed 15-minute maximum, and enforced by protected endpoints. |
| LF-TOKEN-003 | REQUIRED | Refresh tokens MUST be opaque, canonical base64url encodings of 32 random bytes. They MUST NOT be JWTs. |
| LF-TOKEN-004 | REQUIRED | Only an HMAC-SHA-256 digest of the decoded 32-byte refresh-token secret may be stored. The raw refresh token MUST NOT be persisted in the database or authentication audit events. |
| LF-TOKEN-005 | REQUIRED | Refresh-token digests MUST be 32 bytes and unique. |
| LF-SESSION-001 | REQUIRED | A successful login MUST persist a new session before returning its tokens. |
| LF-SESSION-002 | REQUIRED | Each login/device session MUST have its own session family. Independent logins MUST NOT share a family identifier. |
| LF-SESSION-003 | REQUIRED | Refresh MUST rotate the refresh token, retain the session-family identity, and ensure at most one active refresh token per family. |
| LF-SESSION-004 | REQUIRED | Reuse of a previously rotated refresh token MUST be rejected and MUST invalidate the affected session family. |
| LF-SESSION-005 | REQUIRED | Logout MUST revoke only the session family associated with the supplied refresh token; unrelated session families MUST remain usable. |
| LF-SESSION-006 | REQUIRED | Logout-all MUST revoke every active refresh session belonging to the authenticated user. |
| LF-SESSION-007 | REQUIRED | A refresh/session database failure MUST fail closed; the API MUST NOT report authentication success without durable session state. |
| LF-DB-001 | REQUIRED | Active usernames MUST be unique under the case-insensitive comparison rule; soft-deleted usernames may be reused. |
| LF-DB-002 | REQUIRED | Session rows MUST preserve valid generation, replacement, and revocation-state invariants. |
| LF-DB-003 | REQUIRED | Each session family MUST have no more than one active refresh token. |
| LF-AUDIT-001 | REQUIRED | Authentication success and relevant failures MUST be recorded in security audit events with safe reason/result fields. |
| LF-AUDIT-002 | REQUIRED | Audit events MUST NOT contain plaintext passwords, password hashes, raw access tokens, or raw refresh tokens. |
| LF-AUDIT-003 | REQUIRED | Public errors MUST remain generic while internal observability retains sufficient safe event and reason information for investigation. |
| LF-HTTP-001 | REQUIRED | Login, refresh, logout, and logout-all MUST follow the versioned HTTP contract in `README.md`. |
| LF-HTTP-002 | REQUIRED | Authentication request bodies MUST be bounded; the baseline maximum is 16 KiB. |
| LF-RES-001 | REQUIRED | Request cancellation and deadline expiry MUST not leave an unreachable active session that the client never received. |
| LF-RES-002 | CONDITIONAL | Database outage, ambiguous commit, and forced dependency timeout behavior MUST be tested in an isolated fault-injection environment. |
| LF-OBS-001 | REQUIRED | Internal authentication observability MUST count login outcomes and durations, rate-limit decisions, request timeout, and cancellation without exposing credentials as metric labels. |
| LF-PERF-003 | REQUIRED | Server CPU, resident memory, and database-pool behavior MUST be measured with server-side instrumentation during the baseline; client `-benchmem` values MUST NOT be presented as server allocations. |
| LF-PERF-001 | REQUIRED | Performance MUST be measured before optimization. The initial baseline records latency, throughput, CPU, memory, database pool behavior, and Argon2id concurrency cost. |
| LF-PERF-002 | CONDITIONAL | Stress thresholds become pass/fail criteria only after an explicit service-level target is agreed. |
| LF-RACE-001 | REQUIRED | Concurrent login and refresh operations MUST preserve session invariants. Go race instrumentation MUST be used on the API process for backend race detection. |
| LF-FUZZ-001 | CONDITIONAL | Login-body and refresh-token parsing MUST be fuzzed against an isolated API build with bounded input and execution time. |

## 3. Test traceability

| Requirement IDs | Scenario location | Evidence produced |
|---|---|---|
| LF-IDENT-001, 002 | `user.go` | Success with original and case-varied username |
| LF-IDENT-003, 004, LF-DB-001 | `postgres.go`, `auditor.go` | Transactional mixed-case insert, soft-delete reuse, duplicate rejection, and historical activity remains linked to the old user ID |
| LF-PASS-001, 002, 003 | `postgres.go`, `attacker.go` | Argon2id profile validation, generic failure shape, secret non-disclosure |
| LF-ERR-001, 002, 003 | `attacker.go` | Equivalent credential errors, malformed/unknown/oversized payload handling |
| LF-RATE-001, 002 | `attacker.go` | 429 and `Retry-After`; varied spoofed forwarding headers |
| LF-TOKEN-001, 002, 003 | `fixtures.go`, `attacker.go` | JWT claims and lifetime, opaque refresh-token format, token tampering rejection |
| LF-TOKEN-004, 005 | `postgres.go` | Recomputed HMAC-SHA-256 matches stored digest; no raw-token columns/values, 32-byte digests, unique digest index |
| LF-SESSION-001, 002, 003, 004, 005, 006 | `user.go`, `concurrency.go`, `postgres.go` | Immediate durable session visibility, family uniqueness, rotation, replay, scoped logout, and logout-all |
| LF-DB-002, 003 | `postgres.go` | Global refresh-session consistency queries |
| LF-AUDIT-001, 002, 003 | `postgres.go`, `auditor.go` | Success/failure event assertions and schema secret-field inspection |
| LF-HTTP-001, 002 | `fixtures.go`, `attacker.go` | External API contract and bounded/malformed body scenarios |
| LF-SESSION-007, LF-ERR-003 | Conditional fault-injection environment | Database and dependency errors need controlled failure injection to verify fail-closed behavior and generic public errors |
| LF-RES-001 | Requirement gap / follow-up | Must be added with a controllable slow-client/cancellation fixture before claiming complete coverage |
| LF-RES-002 | Conditional environment | Fault injection required; not executed against shared dependencies |
| LF-OBS-001 | Internal instrumentation follow-up | Requires a safe metrics snapshot/collector in the instrumented API process; no public metrics endpoint is assumed |
| LF-PERF-003 | External measurement follow-up | Requires server-side CPU/RSS and PostgreSQL pool instrumentation; this package reports client-observed latency and throughput only |
| LF-PERF-001, 002 | `benchmark_test.go`, `stress.go` | Reproducible benchmark and bounded stress observations |
| LF-RACE-001 | `concurrency.go` + `-race` | Observable concurrency guarantees plus API race detector output |
| LF-FUZZ-001 | `fuzz_test.go` | Fuzz corpus and crash/error reproductions |

## 4. Security review levels

The suite applies the three analysis levels from `sec(5).md`:

### Level 1: Basic

Empty values, whitespace, invalid JSON, trailing JSON, oversized request body, malformed token, missing authorization, generic error shape, and response consistency.

### Level 2: Adversarial input

Username casing, unknown fields, malformed encodings, token tampering, credential enumeration, and spoofed forwarding headers.

### Level 3: Interactions and state

Concurrent login, duplicate refresh use, family invalidation, database state invariants, token-replacement chains, resource-limited stress, and fuzzing.

Only controls relevant to the login/session scope are included. File-upload, path traversal, MIME/polyglot, and image-specific checks from the general standard are out of scope for this package.

## 5. Three perspectives

### Attacker

- Which input is attacker-controlled?
- Can malformed or ambiguous input bypass validation?
- Can account existence be inferred from public responses?
- Can token mutation, replay, or untrusted forwarding headers defeat controls?
- Can concurrent requests create multiple active refresh credentials or exhaust resources?

### Auditor

- Are usernames and session families protected by database invariants?
- Are all state transitions atomic and internally consistent?
- Are password and token secrets absent from storage intended for audit metadata?
- Are success and relevant failure events observable without exposing secrets?
- Does the evidence match the expected behavior rather than the implementation's current shape?

### User

- Can a legitimate account sign in using the intended username rules?
- Does refresh keep a session alive by rotating credentials?
- Does explicit logout stop the refresh credential from being reused?
- Does logout-all revoke sessions across separate login/device families?
- Are errors understandable without revealing sensitive account state?

## 6. Three design alternatives for the test architecture

| Alternative | Design | Trade-off |
|---|---|---|
| A: Minimal | Test package imports application packages and mocks collaborators | Fast and precise for unit tests, but expected behavior can accidentally mirror current internal design; misses real HTTP/DB integration |
| B: Balanced (selected) | Black-box HTTP acceptance tests plus read-only/in-transaction PostgreSQL invariant checks; separate benchmark/fuzz entry points required by Go | Independent of internal service structure; exercises real API and DB; requires a dedicated test environment and a documented external contract |
| C: Advanced | Add instrumented API coverage, fault injection, proxy topology, distributed load generation, and external penetration tooling | Wider operational evidence, but adds setup and operational complexity; staged after the balanced baseline |

**Selected:** Alternative B for the initial universal suite. Add the instrumentation available in the Go toolchain for coverage and race detection. Keep distributed load and fault injection conditional until there is a dedicated environment.

## 7. Explicit invariants

1. A login response with success contains both a valid access token and a separate opaque refresh token.
2. An access JWT has a verifiable signature at the protected endpoint and contains required identity/session/time claims.
3. A refresh credential is accepted at most once per generation.
4. A session family has at most one active refresh token.
5. A replayed rotated refresh token invalidates its family.
6. Logout and logout-all invalidate refresh credentials in their intended scope.
7. Case-insensitive uniqueness never forces the stored display username to lowercase.
8. Soft-deleted usernames can be reused without reassigning historical records to a new user ID.
9. Unknown username and wrong password do not have distinguishable public error shapes.
10. Passwords and raw tokens are not stored in authentication event metadata.
11. A database/session failure never becomes a false successful login response.
12. Concurrency must not violate any of the preceding invariants.

## 8. Known gaps before claiming complete coverage

- Cancellation and deadline response-interruption behavior needs a controlled slow-client scenario.
- Database-down, commit-ambiguity, and dependency-timeout scenarios require fault injection; LF-SESSION-007 and LF-ERR-003 are not covered until that environment exists.
- Internal authentication metrics are not directly observed by this black-box package. LF-OBS-001 needs a safe in-process metrics collector or dedicated backend metrics tests.
- CPU, RSS, and PostgreSQL pool utilization are not measured by this package. LF-PERF-003 needs server-side and database instrumentation; the current stress helper measures client-observed latency and throughput only.
- Inactive-account error equivalence requires a disposable inactive fixture or a transactional test-only control path.
- The current rate-limit opt-in scenario focuses on IP limiting under spoofed `X-Forwarded-For`; a separate clean-process scenario is still needed to measure the account+IP pair threshold independently.
- Public logout tests assert refresh-token revocation. Immediate invalidation of already-issued access JWTs is not asserted until the access-token revocation contract is explicitly fixed; the bounded remaining exposure is the access-token TTL.
- One timing sample for known-user and unknown-user failures is logged per run. It is a preliminary observation, not a statistical timing-distribution test or deterministic pass/fail threshold.
- The current repository migration history's lowercase-only username constraint conflicts with LF-IDENT-003; this suite must expose that mismatch rather than silently adapt the requirement.

A requirement is not considered fully covered merely because a related helper exists. It is covered only after the corresponding scenario runs and its expected result is recorded.
