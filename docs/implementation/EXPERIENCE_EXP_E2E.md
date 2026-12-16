# FIXBACK EXP Reward E2E

## Policy

| Activity | Reward | Daily cap per account |
|---|---:|---:|
| Validated Photo Post | 5 EXP | 2 |
| Confirmed Connect Point | 2 EXP per participant | 3 |
| Map Contributor at exactly 20/20 | 8 EXP per accepted contributor | 1 |
| Like, Comment, Share | 0 EXP | No reward |

Daily buckets use the trusted backend clock in Asia/Jakarta. A reward that hits a cap is stored as `DAILY_CAP_REACHED` for that source event. Replaying the same event cannot make it payable on a later day.

Level thresholds are cumulative: total EXP to reach Level N is `5 * (N - 1) * N`. Therefore Level 1 -> 2 costs 10 EXP, Level 2 -> 3 costs 20 additional EXP, etc. Public/other-user Profile views do not expose total EXP.

## Database

Apply migration `000020_user_experience_rewards.up.sql` after 000019, then `000021_user_profile_photo_cooldown.up.sql` and `000022_user_experience_level_fixtures.up.sql`.

The EXP system uses four tables:

- `user_experience_rewards`: authoritative, idempotent reward ledger.
- `user_experience_notifications`: persistent in-app system notifications.
- `user_experience_fixture_runs`: owner-scoped cleanup boundary for development simulations.
- `user_experience_level_fixtures`: reversible Level/EXP snapshot override, separate from the reward ledger.

Normal lifetime EXP and Level are derived from `GRANTED` reward-ledger entries. The authenticated `GET /v1/experience/me` snapshot additionally returns the account owner's total EXP and current-Level progress. This endpoint resolves the account from the verified access token. Other-user Profile views never receive total EXP or progress data.

Fixture cleanup removes fixture-tagged rewards and their notifications through FK cascade. It also removes a Level override created by that fixture run, restoring the snapshot derived from actual reward-ledger entries.

## API

- `GET /v1/experience/me`: authenticated Level, total EXP, progress within the current Level, required EXP for the next Level, next-Level total EXP, and recent reward.
- `GET /v1/experience/notifications`: authenticated reward notifications.
- Fixture routes below are registered only when `APP_ENV=development` and also require authentication.

Create an activity fixture run:

```http
POST /v1/dev/experience/fixture-runs
Authorization: Bearer <access-token>
Content-Type: application/json

{"scenario":"PHOTO_POST"}
```

Use the returned `fixture_run_id` with the matching scenario route:

```http
POST /v1/dev/experience/fixture-runs/<run-id>/photo-post
{"post_id":"demo-photo-1","validated":true}

POST /v1/dev/experience/fixture-runs/<run-id>/connect-point
{"other_user_id":"<another-active-user-id>","connected":true}

POST /v1/dev/experience/fixture-runs/<run-id>/map-contributor
{"report_id":"demo-report-1","contributor_user_ids":["<20-active-user-ids>"],"confirmation_count":20,"report_completed":true}
```

The Map Contributor fixture requires 20 distinct active account IDs because all accepted contributors receive the reward. The integration test creates 20 temporary accounts through the verified-email + Registration Grant pathway and exercises the full 20/20 path.

### Reversible Level fixture

Create a Level fixture run for your own authenticated development account:

```http
POST /v1/dev/experience/fixture-runs
Authorization: Bearer <access-token>
Content-Type: application/json

{"scenario":"SET_LEVEL"}
```

Use the returned run ID to set the target Level:

```http
POST /v1/dev/experience/fixture-runs/<run-id>/set-level
Authorization: Bearer <access-token>
Content-Type: application/json

{"target_level":100,"progress_exp":500}
```

`progress_exp` is optional and defaults to `0`. It sets the account's progress within the requested Level without crossing into the next Level. For Level 100, the exact threshold is 49,500 EXP and the next-Level requirement is 1,000 EXP. Setting `progress_exp` to `500` therefore produces 50,000 total EXP, 500/1,000 progress, and a next-Level total of 50,500 EXP. The fixture changes only the authenticated account's private EXP snapshot. It does not create a fabricated reward-ledger entry, consume a daily activity cap, or create a reward notification. A new `SET_LEVEL` fixture replaces the existing Level override for that account.

Delete the fixture run to roll the account back:

```http
DELETE /v1/dev/experience/fixture-runs/<run-id>
Authorization: Bearer <access-token>
```

Only the account that created the run can clean it up. Deleting the run removes its Level override and restores the real reward-derived snapshot.

## Automated E2E

Set `LOGIN_FLOW_TEST_DATABASE_URL` to a local database whose name ends in `_test` and which has all migrations applied. The integration helper refuses non-loopback hosts and never creates, migrates, truncates, or resets a database.

Run:

```powershell
go test ./internal/domain/experience ./internal/application/experience -count=1
go test ./internal/transport/http/handler -run TestExperience -count=1
go test ./internal/infrastructure/persistence/postgres -run '^TestExperience' -count=1
```
