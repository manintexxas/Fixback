# FIXBACK Universal Login Flow Test System

**Status:** Requirement-first test package, prepared for integration execution.  
**Repository snapshot reviewed:** `003ac85880a9604e19573d1e596aae8beafcc36c`  
**Package:** `tests/login_flow`  
**Primary entry point:** `TestLoginFlow`  
**Security analysis standard:** `sec(5).md` (the supplied security standard, copied without modification).

## 1. Purpose

This package verifies the login system against externally defined requirements. It does not import FIXBACK application services, repositories, handlers, or internal implementation types. The application is treated as a black-box HTTP service, while PostgreSQL is inspected through a dedicated test connection to verify durable security invariants.

The tests are not generated from the current implementation's functions. The requirements and expected outcomes are declared in `REQUIREMENTS.md`; the code is only the subject being evaluated. That document distinguishes confirmed product decisions from the draft security/API baselines that must be ratified before this package is used as a release gate.

## 2. Test perspectives

`TestLoginFlow` is the single acceptance-test entry point and executes these groups:

| Group | Perspective | Primary question |
|---|---|---|
| `User` | User | Can a legitimate user sign in, refresh, and explicitly revoke sessions? |
| `Concurrency` | Auditor / adversarial | Do simultaneous operations preserve session invariants? |
| `Stress` | Availability | Does bounded concurrent load produce measurable and controlled outcomes? Optional. |
| `Attacker` | Attacker | Can malformed input, credential probing, token tampering, or spoofed forwarding headers bypass controls? |
| `Auditor` | Auditor | Do database constraints, token storage, session families, and audit events preserve required invariants? |

The perspectives follow the supplied security standard's attacker analysis, three review levels, and evidence-first finding classification.

## 3. Why some functions live outside `TestLoginFlow`

Go's test runner requires dedicated entry points for benchmarks and fuzz targets. Therefore:

- `TestLoginFlow` is the single main acceptance test.
- `Benchmark...` functions are separate because Go discovers benchmarks through the `BenchmarkX` signature.
- `Fuzz...` functions are separate because Go discovers fuzz targets through the `FuzzX` signature.
- Race detection is a Go toolchain mode (`-race`), not another function.

They are still part of this one test system and use the same external contract, fixtures, and isolated environment.

## 4. Safety requirements

The suite is deliberately guarded:

1. `LOGIN_FLOW_TEST_DATABASE_URL` must point to a database whose name contains `_test` and whose PostgreSQL host is loopback (`localhost`, `127.0.0.1`, or `::1`).
2. HTTP defaults to `http://127.0.0.1:8080`. A non-loopback target requires HTTPS and explicit `LOGIN_FLOW_ALLOW_REMOTE_TARGET=true`.
3. HTTP redirects are not followed, and environment proxy settings are not used. This prevents credentials from being silently forwarded to another host.
4. Stress is disabled unless `LOGIN_FLOW_STRESS_REQUESTS` is greater than zero. It is capped at 10,000 requests and concurrency 16.
5. Rate-limit probes are disabled unless `LOGIN_FLOW_RATE_LIMIT_PROBE_MODE=pair` or `ip`. They can temporarily rate-limit the test source IP, so use only an isolated API instance.
6. Fuzzing is disabled unless `LOGIN_FLOW_ENABLE_FUZZING=true`. It sends mutated input to the running API and must only be used against an isolated test instance.
7. The username casing and soft-delete tests use a transaction and roll it back. They require write permission on the dedicated test database, but do not persist fixture rows.

Never point this package at production, a shared development database, or an API connected to real user data.

## 5. API contract under test

The test contract is versioned and intentionally explicit:

| Operation | Request | Expected success | Expected rejection |
|---|---|---|---|
| Login | `POST /v1/auth/login`, JSON `{username,password,remember_me}` | `200`, `data.access_token`, `data.refresh_token`, `data.token_type`, `data.expires_in` | `400` malformed input, `401` invalid credentials, `429` limited with `Retry-After`, `503` unavailable, `504` request timeout |
| Refresh | `POST /v1/auth/refresh`, JSON `{refresh_token}` | `200` with a new token pair | `400` malformed/empty input, `401` invalid/replayed/revoked token, `503` unavailable |
| Logout | `POST /v1/auth/logout`, JSON `{refresh_token}` | `204` | `400` malformed/empty input, `503` unavailable |
| Logout all | `POST /v1/auth/logout-all`, bearer access token | `204` | `401` missing/invalid access token, `503` unavailable |

A successful response is expected to use a JSON `data` envelope. If the public API contract is deliberately changed, update `REQUIREMENTS.md` and this contract before changing the tests.

### Remember Me policy

`remember_me=false` creates a refresh session with the standard 24-hour default lifetime. `remember_me=true` creates a refresh session with the 30-day default lifetime. Both use secure client-side refresh-token storage. Access-token TTL is unchanged, and refresh-token rotation preserves the session's original absolute expiry. The server enforces the expiry in PostgreSQL; the client checkbox is not the security boundary.

## 6. Required test fixture

Create a dedicated PostgreSQL database, for example `fixback_login_test`, and apply the approved database migrations to it. Seed one active account specifically for this suite.

Required environment variables in Windows CMD:

```cmd
set LOGIN_FLOW_BASE_URL=http://127.0.0.1:8080
set LOGIN_FLOW_TEST_DATABASE_URL=postgres://fixback:YOUR_TEST_PASSWORD@127.0.0.1:5432/fixback_login_test?sslmode=disable
set LOGIN_FLOW_TEST_USERNAME=QaMixedCaseUser
set LOGIN_FLOW_TEST_PASSWORD=YOUR_TEST_ACCOUNT_PASSWORD
set LOGIN_FLOW_TEST_REFRESH_PEPPER=YOUR_TEST_ONLY_REFRESH_PEPPER_AT_LEAST_32_BYTES
```

`LOGIN_FLOW_TEST_REFRESH_PEPPER` must contain the exact test-only HMAC key bytes configured in the API process. Do not use or expose a production pepper. The test code never prints this value.

The fixture account must:

- use a unique test-only password of at least 16 characters, not containing or matching the username;
- exist in `public.users`;
- have `status = 'ACTIVE'`;
- have `deleted_at IS NULL`;
- use exactly the same stored casing as `LOGIN_FLOW_TEST_USERNAME`;
- store a valid Argon2id password hash meeting the baseline in `REQUIREMENTS.md`;
- be disposable and never represent a real user.

The API process must use the same dedicated test database. The test connection verifies the database name ends in or contains `_test`; it does not independently inspect the API process's environment.

## 7. Run commands

Run from the FIXBACK repository root.

### Main universal test

```cmd
go test ./tests/login_flow -run "^TestLoginFlow$" -count=1 -v
```

### Main test with test-package coverage

```cmd
go test ./tests/login_flow -run "^TestLoginFlow$" -count=1 -coverprofile=login-flow-test-package.cover

go tool cover -func=login-flow-test-package.cover
```

Important: Go's standard coverage profile reports statement coverage, not branch coverage. This profile measures Go statements in the test package. It is **not** backend application coverage because the API is a separate process and is tested over HTTP. Use the instrumented API procedure below for backend statement coverage; scenario traceability remains necessary for branch and requirement coverage.

### Backend process coverage

Build the API with Go coverage instrumentation, run it against the test database, execute the universal suite, then gracefully stop the API process so coverage data can be written.

```cmd
mkdir coverage\login-api
mkdir tmp

go build -cover -o tmp\api-coverage.exe ./cmd/api
set GOCOVERDIR=coverage\login-api
tmp\api-coverage.exe
```

In a second terminal, run the main universal test. After the API process has shut down:

```cmd
go tool covdata textfmt -i=coverage\login-api -o=coverage\login-api.out
go tool cover -func=coverage\login-api.out
```

The instrumented API must be the same build being evaluated. Do not infer backend coverage from the test-package coverage profile.

### Race detection

The race detector must instrument the API process to observe races inside the backend. Run the API in an instrumented process (where the platform/toolchain supports it):

```cmd
go run -race ./cmd/api
```

Then run the suite from another terminal:

```cmd
go test -race ./tests/login_flow -run "^TestLoginFlow$" -count=1 -v
```

The second command also checks the test harness itself. A non-instrumented remote API cannot report its internal data races to the test process.

### Benchmarks

```cmd
go test ./tests/login_flow -run "^$" -bench "Benchmark(LoginSessionLifecycle|RefreshRotation)$" -benchmem -count=5
```

Benchmarks make real API calls and write session history to the test database. Use a disposable database and compare runs on the same machine, API build, database configuration, and load conditions. `-benchmem` measures allocations in the benchmark client process; it does not measure server-side allocations.

### Fuzzing

```cmd
set LOGIN_FLOW_ENABLE_FUZZING=true
go test ./tests/login_flow -run "^$" -fuzz FuzzLoginHTTPBoundary -fuzztime 30s
go test ./tests/login_flow -run "^$" -fuzz FuzzRefreshTokenBoundary -fuzztime 30s
```

Fuzz targets send requests to the configured API and must only run against an isolated test process/database. Reset or restart that test instance after fuzzing if rate-limit state or logs need a clean baseline.

### Bounded stress test

```cmd
set LOGIN_FLOW_STRESS_REQUESTS=100
set LOGIN_FLOW_STRESS_CONCURRENCY=4
go test ./tests/login_flow -run "^TestLoginFlow$" -count=1 -v
```

Unset or set `LOGIN_FLOW_STRESS_REQUESTS=0` to disable stress. Increase load gradually; do not jump directly to the maximum.

### Rate-limit lockout probes

Run each mode on a fresh isolated API process. The probe may temporarily lock the test client's actual source IP.

Account/IP pair limit:

```cmd
set LOGIN_FLOW_RATE_LIMIT_PROBE_MODE=pair
go test ./tests/login_flow -run "^TestLoginFlow/Attacker/account-IP_pair_lockout" -count=1 -v
```

IP limit with spoofed forwarding headers:

```cmd
set LOGIN_FLOW_RATE_LIMIT_PROBE_MODE=ip
go test ./tests/login_flow -run "^TestLoginFlow/Attacker/forwarded_IP_spoofing" -count=1 -v
```

The pair probe checks that a locked `(client IP, username)` pair does not automatically lock a different pair from the same source IP. Configure the isolated test instance so the pair threshold is reached before the aggregate IP threshold; otherwise the two controls cannot be distinguished. The IP probe varies `X-Forwarded-For` while keeping the actual client source unchanged. Each mode should be run separately because the first probe changes in-memory limiter state. Restart the isolated API between modes if the lockout cooldown has not expired.

## 8. Race, stress, and performance interpretation

- `-race` finds Go data races only in code compiled with race instrumentation.
- Concurrency scenarios validate observable session guarantees even if a race detector is unavailable.
- Stress output reports completed login/logout flows, rate-limited responses, unexpected failures, throughput, and p50/p95/p99 login latency.
- Server CPU, resident memory, and PostgreSQL pool utilization require external/server-side instrumentation; this package does not claim to collect those metrics automatically.
- No arbitrary latency SLA is assumed in this package. Establish a baseline first, then set an explicit threshold from measured operational requirements.
- Benchmark results must be compared against the same commit, Go version, operating system, hardware, Argon2id parameters, API configuration, PostgreSQL version, and connection-pool configuration.
- Do not optimize code based on a single noisy run. Preserve before/after evidence in `SUMMARY.md`.

## 9. Known requirement mismatch to verify

The repository migration history at the audited source revision includes a lowercase-only username check. The agreed product requirement is case-insensitive username matching **while preserving the original casing**. This suite deliberately checks that the database permits original casing to be retained and will report a failure if lowercase-only storage is enforced.

The test suite does not edit, delete, or rewrite migrations. Treat a failure here as a requirement/design conflict to resolve through the project's migration decision process.

## 10. Scope boundaries

### Required now

- Username/password login.
- Case-insensitive username lookup and uniqueness, preserving display casing.
- Generic public credential errors.
- Argon2id password storage.
- Rate limiting and untrusted forwarded-header handling.
- JWT and opaque refresh-token properties.
- Session creation, persistence, refresh rotation, replay detection, logout, and logout-all.
- PostgreSQL constraints and authentication audit events.
- Concurrency, race instrumentation, fuzz, bounded stress, and repeatable benchmarks.

### Conditional

- IP lockout probe, fuzzing against a live API, and stress load. These require an isolated environment and explicit opt-in.
- Database-outage, storage-failure, and forced timeout tests. These require a controlled fault-injection environment; this package does not take down shared dependencies.
- Timing-distribution analysis. One known-user/unknown-user timing sample is logged per run; repeated controlled runs are needed to build a useful distribution. It is not a deterministic pass/fail gate because host noise can dominate small samples.

### Deferred

- Registration, email/phone verification, password recovery, Google/Apple identity providers, and admin authentication.
- Flutter widget, integration, and visual tests.
- Production deployment, real proxy topology, and external penetration testing.

## 11. Evidence and findings

Use `SUMMARY.md` to record every discovered defect, correction, and later optimization. Each finding must include:

- Problem.
- Identification and evidence.
- Root cause.
- Severity and affected perspective.
- Resolution.
- Regression test.
- Verification outcome.
- Before/after performance evidence where relevant.

A passing test suite does not prove the entire system secure. It proves only that the documented scenarios passed under the recorded test conditions.
