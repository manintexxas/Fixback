
# FIXBACK - Batch 4 Rate Limiting & Username Canonicalization

## Scope

Batch 4 mencakup:

1. Integrasi canonical username ke login.
2. PostgreSQL lowercase enforcement yang telah diverifikasi terpisah.
3. IP + username rate limiting.
4. Aggregate IP rate limiting.
5. Progressive IP lockdown.
6. HTTP 429 dan Retry-After.
7. Structured logging.
8. Authentication metrics dan latency histograms.
9. Unit, HTTP, concurrency, dan resource testing.

Google Sign-In, Apple Sign-In, registration, dan password recovery tidak termasuk scope.

## 1. Rate Limit Policy

### IP + Username

| Parameter | Value |
| --- | ---: |
| Failed attempts | 5 |
| Rolling window | 60 seconds |
| Cooldown | 30 seconds |

Pair key uses the server-observed IP and canonical username. Username capitalization cannot create a separate bucket.

### Aggregate IP

| Parameter | Value |
| --- | ---: |
| Failed attempts | 20 |
| Rolling window | 60 seconds |
| Initial cooldown | 30 seconds |
| Maximum cooldown | 30 minutes |
| Escalation reset | 24 hours |

### Progressive Lockdown

| Level | Cooldown |
| ---: | ---: |
| 1 | 30 seconds |
| 2 | 1 minute |
| 3 | 2 minutes |
| 4 | 4 minutes |
| 5 | 8 minutes |
| 6 | 16 minutes |
| 7 | 30 minutes |

The level increases only when a new aggregate IP failure threshold is reached after the previous lockdown expires.

Requests received during an active lockdown do not increase the level.

The aggregate IP failure window is cleared when a lockdown begins. A new window starts after cooldown expiration.

## 2. Authentication Outcomes

| Authentication outcome | Rate limiter action |
| --- | --- |
| Invalid credentials | Commit failure |
| Successful authentication | Release reservation and reset pair bucket |
| Repository failure | Release reservation |
| Password verification internal error | Release reservation |
| Context cancellation | Release reservation |
| Session creation failure after successful authentication | Does not count as invalid credentials |

Successful authentication does not erase aggregate IP history or progressive lockdown history.

There is no global username lockout.

## 3. HTTP Behavior

| Condition | Status |
| --- | ---: |
| Invalid credentials below threshold | 401 |
| Pair threshold reached | 429 |
| Aggregate IP threshold reached | 429 |
| Active cooldown | 429 |
| Rate limiter capacity unavailable | 503 |
| Authentication dependency unavailable | 503 |

HTTP 429 includes:

```http
Retry-After: 30
```

The value is rounded up to the next whole second.

The login client must use this response header as the source of truth for cooldown display.

## 4. Configuration

| Variable | Default |
| --- | ---: |
| AUTH_LOGIN_PAIR_LIMIT | 5 |
| AUTH_LOGIN_PAIR_WINDOW | 60s |
| AUTH_LOGIN_PAIR_COOLDOWN | 30s |
| AUTH_LOGIN_IP_LIMIT | 20 |
| AUTH_LOGIN_IP_WINDOW | 60s |
| AUTH_LOGIN_IP_BASE_COOLDOWN | 30s |
| AUTH_LOGIN_IP_MAX_COOLDOWN | 30m |
| AUTH_LOGIN_IP_ESCALATION_RESET | 24h |
| AUTH_LOGIN_RATE_LIMIT_CLEANUP_INTERVAL | 1m |
| AUTH_LOGIN_RATE_LIMIT_MAX_ENTRIES | 100000 |

Invalid configuration prevents API startup.

## 5. Observability

Structured logs include:

- Pair lockdown.
- IP lockdown.
- Lockdown level.
- Cooldown duration.
- Rate limiter capacity errors.
- Cleanup events.

Raw usernames, passwords, password hashes, access tokens, refresh tokens, and raw IP addresses must not appear in these logs.

Metrics include:

- Authentication outcomes.
- Username normalization latency.
- Username validation latency.
- PostgreSQL lookup latency.
- Password verification latency.
- Rate limiter allowed and blocked counters.
- Pair and IP lockdown counters.
- Current limiter state and active IP lockdown count.
- Cooldown duration histograms.
- HTTP login status and duration.

Metrics are collected in process memory and can be inspected through `AuthMetrics.Snapshot()`.

No public metrics endpoint is introduced in this batch.

## 6. Tests

Format the changed Batch 4 Go files:

```powershell
gofmt -w internal\application\auth\login_rate_limiter.go `
         internal\platform\config\login_rate_limit.go `
         internal\platform\observability\auth.go `
         internal\transport\http\handler\auth.go `
         cmd\api\main.go `
         tests\internal\batch_2_api.go `
         tests\internal\batch_2_api_test.go `
         tests\internal\batch_4_rate_limit.go `
         tests\internal\batch_4_rate_limit_test.go `
         tests\internal\batch_4_rate_limit_resource_test.go
```

Batch 4 tests:

```powershell
go test ./tests/internal -run "^TestBatch4" -v
```

Concurrency and race detector:

```powershell
go test -race ./tests/internal -run "^TestBatch4"
```

Batch 1 and Batch 2 regression:

```powershell
go test ./tests/internal -run "^TestBatch[12]" -v
```

Full Go test suite:

```powershell
go test ./...
```

These commands are acceptance gates. PASS must only be recorded after the actual command output is checked.

## 7. Architectural Limitations

### In-memory state

The limiter is local to one API process.

Consequences:

- Restarting the API resets rate-limit state.
- Multiple API instances do not share counters.
- A multi-instance deployment requires shared storage such as Redis or another atomic shared limiter.

Redis is outside Batch 4.

### Proxy handling

Client IP is derived from `RemoteAddr`.

`X-Forwarded-For` is intentionally not trusted.

Before deployment behind a reverse proxy, trusted proxy ranges must be explicitly configured. Without that, all traffic arriving through the same proxy could share one IP bucket.

### Shared public IP

Several users behind one public IP can share the aggregate limit.

This creates temporary collateral-blocking risk for office networks, carrier NAT, and public Wi-Fi.

The maximum lockdown remains 30 minutes. There is no permanent IP ban.

### Memory capacity

The default state capacity is 100,000 entries.

New entries are rejected with a service-unavailable error when capacity cannot be made available safely. The limiter must never bypass its checks to accommodate additional entries.

---

## 8. Completion Criteria

Batch 4 is PASS only after:

- [ ] Canonical username integration is consistent.
- [ ] Database lowercase constraint is confirmed.
- [ ] Pair rate limit is enforced.
- [ ] Aggregate IP rate limit is enforced.
- [ ] Progressive lockdown levels are correct.
- [ ] Cooldown expiration creates a fresh failure window.
- [ ] Escalation resets after 24 hours.
- [ ] Internal errors do not increase failure counters.
- [ ] HTTP 429 and Retry-After are correct.
- [ ] Concurrent reservations respect configured thresholds.
- [ ] Memory capacity and cleanup tests pass.
- [ ] Logger does not leak sensitive identifiers.
- [ ] Metrics and latency snapshots are correct.
- [ ] Batch 1, 2, and 3 regression tests pass.
- [ ] Race detector passes.
- [ ] `go test ./...` passes.

No runtime test result is implied by this document.
