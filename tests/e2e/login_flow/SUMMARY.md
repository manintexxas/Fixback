# FIXBACK Login Flow Test Findings and Change Log

This file is the permanent evidence ledger for the universal login-flow test and the subsequent code-efficiency phase.

## 1. Recording rules

- One finding per problem or optimization.
- Do not record a suspected root cause as confirmed until evidence supports it.
- Do not mark an item VERIFIED without a reproducible test result.
- Preserve before/after benchmark conditions when measuring optimization.
- Correctness and security defects are fixed before performance optimization.
- Do not delete a regression test merely because the implementation has changed.
- Never record passwords, JWT keys, refresh-token peppers, database credentials, or raw tokens in this file.

## 2. Status values

| Status | Meaning |
| --- | --- |
| OPEN | Evidence indicates a problem; no fix selected yet |
| INVESTIGATING | Root-cause analysis is in progress |
| FIXED | A change has been made but full verification is incomplete |
| VERIFIED | Regression test and required verification passed |
| ACCEPTED_RISK | The risk is documented and explicitly accepted |
| DEFERRED | Outside current scope or awaiting a required environment |

## 3. Finding template

Copy this section for each defect or optimization.

### LF-FINDING-YYYY-NNN: Short title

- **Date:** YYYY-MM-DD
- **Status:** OPEN / INVESTIGATING / FIXED / VERIFIED / ACCEPTED_RISK / DEFERRED
- **Severity:** Critical / High / Medium / Low / Informational
- **Perspective:** Attacker / Auditor / User / Performance
- **Requirement IDs:** LF-...
- **Affected commit:** SHA or UNKNOWN
- **Environment:** Go version, OS/architecture, CPU/RAM, PostgreSQL version/configuration, API configuration

#### Problem

Describe the observable failure or measured inefficiency.

#### Identification and evidence

Record the exact command, test name, input, expected result, actual result, logs/trace/metrics, and reproducibility.

#### Root cause

State the confirmed technical cause. If it is not confirmed, write `UNKNOWN` and list the remaining hypotheses.

#### Attack scenario / impact

Describe attacker-controlled preconditions where applicable, the violated security invariant, and realistic confidentiality/integrity/availability impact.

#### Resolution

Record the minimal corrective change and the files affected. Avoid unrelated cleanup.

#### Regression test

Record the permanent test added or updated to prevent recurrence.

#### Verification outcome

- Functional: NOT RUN / PASS / FAIL
- Security: NOT RUN / PASS / FAIL
- Database: NOT RUN / PASS / FAIL
- Race: NOT RUN / PASS / FAIL / NOT APPLICABLE
- Coverage: NOT RUN / RESULT
- Stress: NOT RUN / RESULT

#### Performance evidence (for optimizations)

| Metric | Before | After | Delta | Same conditions? |
| --- | ---: | ---: | ---: | --- |
| p50 latency | | | | |
| p95 latency | | | | |
| p99 latency | | | | |
| Throughput | | | | |
| CPU | | | | |
| RSS / memory | | | | |
| Allocations/op | | | | |
| DB query / pool behavior | | | | |

#### Decision

Explain why the change is retained, reverted, or deferred.

---

## 4. Completion decision and verified baseline

### Login-flow scope decision

**Status: COMPLETE for the current login-flow implementation and universal acceptance baseline.**

The following areas passed in the completed acceptance run:

- User: persistent login session, case-insensitive username lookup with original casing preserved, refresh-token rotation, single-session logout, and logout-all.
- Concurrency: parallel successful logins create distinct session families; concurrent refresh of one credential has one winner.
- Attacker: malformed/truncated JSON, unknown fields, multiple JSON values, duplicate JSON keys (including case-variant duplicates), oversized request bodies, credential-failure account-enumeration behavior, missing authentication, tampered credentials, and empty/boundary credentials.
- Auditor: username casing, database constraints, refresh-token digest integrity, credential-storage invariants, and authentication audit-event invariants.

The full acceptance run returned `PASS`, including `session_and_audit_storage_invariants_hold`. The benchmark phase also completed with `PASS`.

**Completion boundary:** this does not mean every possible authentication security test has been executed. The account-IP pair-lockout and forwarded-IP spoofing probes were reported as `SKIP` because they require isolated API probe modes. Stress and fuzz modes are opt-in and were not run in the evidence supplied here. These are deferred verification items, not failed acceptance scenarios.

### Final test package and environment

- **Date recorded:** 2026-12-13
- **Test package:** `./tests/e2e/login_flow`
- **Runner:** `run_login_flow_tests_e2e.cmd`
- **API target:** `http://127.0.0.1:8080`
- **Test database:** `fixback_test`
- **Test account:** dedicated seeded account `loginqa2026b` (ACTIVE); no password or user ID recorded here.
- **OS / architecture:** Windows / amd64
- **CPU:** 13th Gen Intel(R) Core(TM) i5-13420H
- **Go version:** actual runtime version was not captured in the final runner output. The repository's `go.mod` declaration is `go 1.27.1`; this is not a substitute for recording `go version` from the test machine.
- **PostgreSQL:** project environment was previously identified as PostgreSQL 18.6; the final runner output did not print the server version or detailed server configuration.
- **RAM:** not recorded.
- **API rate-limit configuration for the regular test run:** `AUTH_LOGIN_PAIR_LIMIT=1000` and `AUTH_LOGIN_IP_LIMIT=1000` were set for the API process to prevent ordinary suite phases from exhausting the shared login limiter. These are test-environment overrides, not a production-rate-limit recommendation.
- **Commit:** initial reviewed snapshot `003ac85880a9604e19573d1e596aae8beafcc36c`. The exact commit containing all final fixes was not supplied; record it from `git rev-parse HEAD` before treating this ledger as commit-pinned evidence.
- **Requirement IDs:** exact IDs were not included in the captured test output. Map these scenarios to the IDs in the repository's `REQUIREMENTS.md`; do not invent IDs in this ledger.

### Test phase results

| Phase / check | Result | Evidence boundary |
 ---|
| Universal acceptance | PASS | Full `TestLoginFlow` output supplied; User, Concurrency, Attacker, and Auditor groups passed. |
| Harness statement coverage | 60.9% | Measures `tests/e2e/login_flow` only. It is not backend/API code coverage. |
| Harness race detector | Reached completion in the final four-phase run | An earlier run failed because a parallel login received HTTP 429. After API rate-limit overrides were set, the runner reached phase `[4/4]` and benchmark exited `PASS`. The detailed successful `[3/4]` stdout was not retained in the evidence excerpt, so preserve the full next-run output if strict standalone race evidence is required. This race run instruments the test harness, not the already-running API process. |
| Login lifecycle benchmark | PASS | Five benchmark rounds recorded below. |
| Refresh rotation benchmark | PASS | Five benchmark rounds recorded below. |
| Account-IP pair-lockout probe | SKIP / DEFERRED | Requires `LOGIN_FLOW_RATE_LIMIT_PROBE_MODE=pair` on an isolated API process. |
| Forwarded-IP spoofing probe | SKIP / DEFERRED | Requires `LOGIN_FLOW_RATE_LIMIT_PROBE_MODE=ip` on an isolated API process. |
| Stress | NOT RUN | Opt-in mode; no result supplied. |
| Fuzzing | NOT RUN | Opt-in mode; no result supplied. |
| Backend-instrumented race / coverage | NOT RUN | Existing harness race/coverage commands do not instrument the separate API process. |

### Initial benchmark baseline (no optimization performed)

The following values are copied from the completed benchmark output. The five `ns/op` values are five Go benchmark rounds, not per-request p50/p95/p99 latency samples. The mean and median below summarize those five reported round-level values only.

### BenchmarkLoginSessionLifecycle

| Round | ns/op | B/op | allocs/op |
| ---: | ---: | ---: | ---: |
| 1 | 37,403,026 | 16,175 | 168 |
| 2 | 37,049,093 | 19,085 | 170 |
| 3 | 36,340,471 | 19,620 | 170 |
| 4 | 42,812,192 | 21,525 | 173 |
| 5 | 35,994,558 | 17,636 | 170 |
| **Mean** | **37,919,868** | **18,808** | **170.2** |
| **Median (of five rounds)** | **37,049,093** | | |

### BenchmarkRefreshRotation

| Round | ns/op | B/op | allocs/op |
| ---: | ---: | ---: | ---: |
| 1 | 2,435,290 | 8,612 | 91 |
| 2 | 2,914,459 | 8,568 | 91 |
| 3 | 3,648,662 | 8,532 | 91 |
| 4 | 4,659,038 | 8,525 | 91 |
| 5 | 4,691,700 | 8,528 | 91 |
| **Mean** | **3,669,830** | **8,553** | **91** |
| **Median (of five rounds)** | **3,648,662** | | |

No before/after comparison exists because no code optimization has been performed. Do not describe these benchmark-round medians as request-latency p50 values.

### LF-BASELINE-001: Universal suite package prepared and executed

- **Date:** 2026-12-13
- **Status:** VERIFIED for the current acceptance baseline; deferred probes remain listed above
- **Severity:** Informational
- **Perspective:** Attacker / Auditor / User / Performance
- **Requirement IDs:** Map from `REQUIREMENTS.md`; not reproduced in the captured output
- **Affected commit reviewed initially:** `003ac85880a9604e19573d1e596aae8beafcc36c`
- **Final affected commit:** UNKNOWN; final HEAD SHA not supplied

#### Problem

The login flow needed one requirement-driven test system with a single acceptance entry point and dedicated coverage, race, and benchmark phases.

#### Identification and evidence

The package is located at `tests/e2e/login_flow`. The runner executes acceptance, harness statement coverage, harness race, and benchmarks. An initial run could not find the configured active test account. The dedicated test account `loginqa2026b` was then seeded into `fixback_test`; the subsequent acceptance run passed.

The full acceptance output showed all User, Concurrency, Attacker (except the two explicitly skipped opt-in probes), and Auditor scenarios passing. The final benchmark phase returned `PASS`.

#### Root cause

The initial `no rows in result set` failure was test-environment setup: the configured username did not yet exist as an active user in the database queried by the harness. It was resolved by seeding the dedicated test account into the same test database. It was not an authentication implementation defect.

#### Resolution

Use a dedicated test database (`fixback_test`), a dedicated seeded test account, a matching API/test-harness refresh-pepper configuration, and the universal runner. No claim is made here that all stress, fuzz, or opt-in lockout probes have been completed.

#### Regression test

`go test ./tests/e2e/login_flow -run '^TestLoginFlow$' -count=1 -v`, executed through `run_login_flow_tests_e2e.cmd` for the full four-phase baseline.

#### Verification outcome

- Functional: PASS
- Security: PASS for executed security scenarios; two lockout/IP probes SKIP and remain deferred
- Database: PASS, including Auditor storage invariants
- Race: harness race phase reached completion in the final four-phase runner progression; see evidence limitation above
- Coverage: 60.9% of test-harness statements in the supplied coverage output; not backend coverage
- Stress: NOT RUN
- Fuzz: NOT RUN

#### Decision

Retain the universal suite as the current login-flow acceptance baseline. Treat the login-flow implementation and primary acceptance baseline as complete for the present scope. Keep the skipped lockout/IP probes, stress, fuzzing, and backend-instrumented analysis explicitly deferred rather than silently including them in the completion claim.

---

## 5. Verified findings

### LF-FINDING-2026-001: Refresh rotation violated immediate self-referencing foreign-key order

- **Date:** 2026-12-13
- **Status:** VERIFIED
- **Severity:** Medium
- **Perspective:** User / Auditor
- **Requirement IDs:** Map to refresh rotation and session-family integrity requirements in `REQUIREMENTS.md`
- **Affected commit:** Final fixing commit SHA not supplied; initial reviewed snapshot was `003ac85880a9604e19573d1e596aae8beafcc36c`
- **Environment:** Windows/amd64; API on `127.0.0.1:8080`; PostgreSQL test database `fixback_test`; exact final Go runtime, RAM, and PostgreSQL server settings not captured.

#### Problem

Refresh rotation returned HTTP 503. The concurrent refresh scenario also failed because the transaction could not complete. A related logout/session-isolation scenario also failed while the refresh transaction defect was present.

#### Identification and evidence

The E2E scenarios `refresh_rotates_the_refresh_credential` and `concurrent_refresh_of_one_credential_has_one_winner` failed before the correction. After the transaction-order correction, both scenarios passed in the full acceptance run. The final Auditor also passed the refresh-session replacement-chain and digest-storage invariants.

#### Root cause

The transaction attempted to write `replaced_by_id = nextID` before the row referenced by `nextID` existed. The self-referencing foreign key was checked immediately, so the transaction failed before the new session row could be inserted.

#### Attack scenario / impact

A legitimate refresh request, including a concurrent refresh attempt, could fail to rotate the session. The observed impact was availability and session continuity, not evidence of token disclosure or unauthorized authentication.

#### Resolution

Reorder the transaction so that the old session is marked rotated without first referencing a nonexistent row, the new session row is inserted, and the old row's `replaced_by_id` is linked after the new row exists. Keep the operations in the same transaction so rollback preserves consistency.

Affected area: `internal/infrastructure/persistence/postgres/session_repository.go`.

#### Regression test

- `TestLoginFlow/User/refresh_rotates_the_refresh_credential`
- `TestLoginFlow/Concurrency/concurrent_refresh_of_one_credential_has_one_winner`
- `TestLoginFlow/User/logout_revokes_only_the_selected_session_family`
- Auditor refresh-family replacement-chain invariants

#### Verification outcome

- Functional: PASS
- Security: PASS for the tested refresh/session invariants
- Database: PASS
- Race: PASS for the E2E concurrency scenario; API process was not instrumented by the harness race detector
- Coverage: See suite-level 60.9% harness result; not a backend coverage measure
- Stress: NOT RUN

#### Decision

Retain the transaction-order correction. It fixes the foreign-key ordering defect without weakening the foreign key or removing the replacement-chain invariant. The logout failure was a downstream symptom observed while refresh rotation failed; no separate production correction was identified for that symptom.

### LF-FINDING-2026-002: Duplicate JSON object keys were accepted by the login decoder

- **Date:** 2026-12-13
- **Status:** VERIFIED
- **Severity:** Low
- **Perspective:** Attacker / Auditor
- **Requirement IDs:** Map to malformed/ambiguous login payload requirements in `REQUIREMENTS.md`
- **Affected commit:** Final fixing commit SHA not supplied
- **Environment:** Same E2E environment described in §4.

#### Problem

Requests containing duplicate `username` keys and case-variant duplicate keys were not rejected with the required malformed-payload response. The observed response was HTTP 401 rather than the expected HTTP 400.

#### Identification and evidence

The attacker scenarios `duplicate_username_key` and `case-variant_duplicate_username_key` initially failed. The full acceptance output after the correction showed both subtests PASS, along with truncated JSON, unknown fields, multiple JSON values, and oversized body checks.

#### Root cause

Go's standard `encoding/json` decoder accepts duplicate object keys; `DisallowUnknownFields` does not reject duplicate keys. The later key value can overwrite the earlier value during decoding.

#### Attack scenario / impact

An ambiguous request can be interpreted differently by different components or intermediaries. Rejecting duplicate keys prevents parser ambiguity in authentication payloads.

#### Resolution

Add duplicate-key detection before decoding the authentication JSON payload, including case-insensitive key collision handling consistent with struct-field matching. Integrate it into the authentication request decoder.

Affected areas: `internal/transport/http/handler/auth.go` and the duplicate-key helper/test files under `internal/transport/http/handler/`.

#### Regression test

- `malformed_and_ambiguous_payloads_are_rejected/duplicate_username_key`
- `malformed_and_ambiguous_payloads_are_rejected/case-variant_duplicate_username_key`

#### Verification outcome

- Functional: PASS
- Security: PASS for the duplicate-key cases and related malformed-payload cases
- Database: NOT APPLICABLE
- Race: NOT APPLICABLE
- Coverage: Included in the suite-level harness coverage result; no isolated coverage result retained
- Stress: NOT RUN

#### Decision

Retain duplicate-key rejection. Do not weaken the test or rely on `DisallowUnknownFields` as a substitute for duplicate-key detection.

### LF-FINDING-2026-003: Test harness and API used different refresh-pepper representations/configuration

- **Date:** 2026-12-13
- **Status:** VERIFIED
- **Severity:** Medium
- **Perspective:** Auditor
- **Requirement IDs:** Map to refresh-token digest-at-rest and secret-handling requirements in `REQUIREMENTS.md`
- **Affected commit:** Final fixing commit SHA not supplied
- **Environment:** Same E2E environment described in §4; test and API were aligned to the same Base64 value sourced from `.env` for the successful run.

#### Problem

The Auditor reported that an issued refresh token had no matching HMAC-SHA-256 digest in `refresh_sessions`. During diagnosis, a separate PostgreSQL `SQLSTATE 22021` also occurred when binary pepper bytes were converted directly to a Go string and sent as a text query parameter.

#### Identification and evidence

The API configuration decodes `AUTH_REFRESH_TOKEN_PEPPER` from standard Base64 into bytes. The original test harness used `[]byte(os.Getenv("LOGIN_FLOW_TEST_REFRESH_PEPPER"))`, which treated the Base64 text itself as the HMAC key. A comparison later confirmed that the API-side and test-side pepper values did not match. After aligning the environment values and correcting the harness decoding, the full acceptance Auditor scenario `session_and_audit_storage_invariants_hold` passed, including its issued-token digest check.

The raw-secret inspection also stopped passing arbitrary binary pepper bytes as PostgreSQL text. The harness checks safe textual representations instead.

#### Root cause

The test harness did not use the same byte representation/configuration as the API: API configuration Base64-decodes the configured secret, while the original harness treated the encoded text as raw key bytes. In addition, the initial raw-secret scan converted decoded binary pepper bytes directly to `string`, which can contain invalid UTF-8 and fail PostgreSQL text encoding.

#### Attack scenario / impact

This was a test-harness configuration and audit-query defect. It caused false Auditor failures and prevented reliable verification of the database digest invariant. The evidence did not establish a production token-storage vulnerability.

#### Resolution

- Decode `LOGIN_FLOW_TEST_REFRESH_PEPPER` from standard Base64 in the harness before computing HMAC.
- Configure the API and harness from the same Base64 secret value, without recording the secret in logs or this ledger.
- Use textual Base64/hex encodings for secret-presence scanning instead of converting arbitrary binary pepper bytes directly to a string.

Affected area: `tests/e2e/login_flow/fixtures.go`; API production token hashing was not changed for this finding.

#### Regression test

`TestLoginFlow/Auditor/session_and_audit_storage_invariants_hold`, executed as part of the full `TestLoginFlow` acceptance run. Running this Auditor subtest alone is insufficient for checks that require successful/failed auth events generated by the User and Attacker scenarios.

#### Verification outcome

- Functional: PASS
- Security: PASS for issued refresh-token digest matching and raw-secret storage checks
- Database: PASS
- Race: NOT APPLICABLE
- Coverage: Included in suite-level 60.9% harness coverage output
- Stress: NOT RUN

#### Decision

Retain the Base64 decode and safe textual-secret scanning in the test harness. Keep the API's established Base64 configuration contract unchanged.

### LF-FINDING-2026-004: Shared API rate limiter interfered with the harness concurrency phase

- **Date:** 2026-12-13
- **Status:** VERIFIED for the regular test-run configuration; isolated lockout probes remain deferred
- **Severity:** Medium
- **Perspective:** User / Performance / Auditor
- **Requirement IDs:** Map to concurrent login and rate-limit test requirements in `REQUIREMENTS.md`
- **Affected commit:** No production code commit identified; test-process environment override only
- **Environment:** Windows/amd64; API `127.0.0.1:8080`; `fixback_test`; regular-run API overrides `AUTH_LOGIN_PAIR_LIMIT=1000` and `AUTH_LOGIN_IP_LIMIT=1000`.

#### Problem

The harness race phase's `parallel_successful_logins_create_distinct_session_families` scenario received HTTP 429 for one worker and observed only three session families instead of four.

#### Identification and evidence

With default rate-limit settings, the race phase reported:

- `login worker 0 returned HTTP 429`
- `expected 4 distinct session families, got 3`

The configuration defaults are five pair attempts per 60 seconds and twenty IP attempts per 60 seconds. The suite runs multiple phases against one already-running API process, so the API limiter state can be shared across phases. After the API was restarted with pair and IP limits set to 1000 for the regular test run, the runner proceeded to `[4/4] END-TO-END LOGIN AND REFRESH BENCHMARKS`, which completed with `PASS`. The successful detailed `[3/4]` output was not preserved in the supplied excerpt; retain the full runner output on the next run if standalone evidence is required.

#### Root cause

The normal harness phases shared the API's in-memory rate-limit counters while using production-like default quotas. Previous test attempts in the same API process consumed the pair/IP budget before the parallel-login test completed. This was test-environment interference, not evidence of a concurrency defect in session persistence.

#### Attack scenario / impact

No attacker exploit was established. Without test isolation or test-specific quotas, a legitimate concurrency test can be rejected by the limiter and produce a false failure. The production limiter itself must still be tested separately under its intended limits.

#### Resolution

For the regular acceptance/coverage/race/benchmark process only, set `AUTH_LOGIN_PAIR_LIMIT=1000` and `AUTH_LOGIN_IP_LIMIT=1000` in the API process before startup. Do not treat these values as production defaults and do not use them for lockout/security-probe runs.

No production code change was recorded for this finding.

#### Regression test

`TestLoginFlow/Concurrency/parallel_successful_logins_create_distinct_session_families` under the isolated regular-run API configuration.

#### Verification outcome

- Functional: PASS in acceptance; race phase reached completion in the final runner progression to `[4/4]`
- Security: NOT RUN for the lockout behavior in this regular-run configuration; two dedicated probes remain SKIP/DEFERRED
- Database: PASS in the acceptance Auditor
- Race: PASS by final runner progression, with the detailed successful phase output not retained; harness-only detector
- Coverage: 60.9% harness statement coverage in the supplied coverage output
- Stress: NOT RUN

#### Decision

Retain the test-only environment override for regular suite phases. Run lockout and forwarded-IP spoofing probes in isolated API processes with their dedicated probe modes and intended rate-limit settings. Do not infer production rate-limit correctness from the high-quota run.

---

## 6. Deferred verification items

These are known gaps in the verification record, not failures of the completed acceptance baseline.

### LF-DEFERRED-2026-001: Account-IP pair lockout probe

- **Date:** 2026-12-13
- **Status:** DEFERRED
- **Severity:** Medium
- **Perspective:** Attacker / Auditor
- **Reason:** The test output says to set `LOGIN_FLOW_RATE_LIMIT_PROBE_MODE=pair` on an isolated API process. The probe was skipped in the regular suite run.
- **Next verification:** Start a dedicated API process with the intended pair/IP rate-limit settings and `LOGIN_FLOW_RATE_LIMIT_PROBE_MODE=pair`, then run the targeted probe using the documented test runbook.

### LF-DEFERRED-2026-002: Forwarded-IP spoofing probe

- **Date:** 2026-12-13
- **Status:** DEFERRED
- **Severity:** Medium
- **Perspective:** Attacker / Auditor
- **Reason:** The test output says to set `LOGIN_FLOW_RATE_LIMIT_PROBE_MODE=ip` on an isolated API process. The probe was skipped in the regular suite run.
- **Next verification:** Start a dedicated API process with the intended IP rate-limit settings and `LOGIN_FLOW_RATE_LIMIT_PROBE_MODE=ip`, then run the targeted probe using the documented test runbook.

### LF-DEFERRED-2026-003: Stress and fuzz campaigns

- **Date:** 2026-12-13
- **Status:** DEFERRED
- **Severity:** Informational
- **Perspective:** Attacker / Performance
- **Reason:** The runner explicitly reports stress and fuzzing as opt-in. No stress or fuzz result was supplied for this completion record.
- **Next verification:** Execute the documented stress and fuzz commands in an isolated test environment and append their exact commands, parameters, duration, and outputs.

### LF-DEFERRED-2026-004: Backend-instrumented race and coverage

- **Date:** 2026-12-13
- **Status:** DEFERRED
- **Severity:** Informational
- **Perspective:** Auditor / Performance
- **Reason:** The runner explicitly states that its race detector does not instrument the already-running API process. The 60.9% coverage result measures the test harness only.
- **Next verification:** Add or run a separately instrumented in-process/backend test strategy where supported. Do not present the harness numbers as backend coverage or backend race verification.

---

## 7. Optimization ledger

No code optimization has been performed.

The benchmark results in §4 are the initial performance baseline only. This section must remain empty until measurements identify a real bottleneck and an optimization is implemented and re-tested under comparable conditions.

| Optimization ID | Target | Status | Before benchmark | After benchmark | Decision |
 --- ---|
| None | None | NOT STARTED | Baseline recorded in §4 | Not available | Do not optimize without a measured bottleneck |

---

## 8. Final status

**Login-flow implementation and primary universal acceptance baseline: COMPLETE for the current agreed scope.**

**Security verification: PARTIALLY DEFERRED.** The two lockout/IP probes, stress, fuzzing, and API-process-instrumented race/coverage are not included in the completed claim.

**Performance optimization: NOT STARTED.** The recorded Go benchmark output is a baseline, not evidence of an optimization or a before/after improvement.

Do not reopen completed findings without new contradictory evidence. Append new findings with new IDs and preserve this historical record.
