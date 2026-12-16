# FIXBACK EXP Reward E2E

## Policy

| Activity | Reward | Daily cap per account |
|---|---:|---:|
| Validated Photo Post | 5 EXP | 2 |
| Confirmed Connect Point | 2 EXP per participant | 3 |
| Map Contributor at exactly 20/20 | 8 EXP per accepted contributor | 1 |
| Like, Comment, Share | 0 EXP | No reward |

Daily buckets use the trusted backend clock in Asia/Jakarta. A reward that hits a cap is stored as `DAILY_CAP_REACHED` for that source event. Replaying the same event cannot make it payable on a later day.

Level thresholds are cumulative: total EXP to reach Level N is `5 * (N - 1) * N`. Therefore Level 1 -> 2 costs 10 EXP, Level 2 -> 3 costs 20 additional EXP, etc. The public profile does not expose the total EXP balance.

## Database

Apply migration `000020_user_experience_rewards.up.sql` after 000019. The three tables are:

- `user_experience_rewards`: authoritative, idempotent ledger.
- `user_experience_notifications`: persistent in-app system notifications.
- `user_experience_fixture_runs`: ownership and cleanup boundary for development simulations.

The EXP total and Level are derived from `GRANTED` ledger entries. Fixture cleanup removes fixture-tagged ledger records and their notifications through FK cascade, so real rewards remain.

## API

- `GET /v1/experience/me`: authenticated Level and recent reward.
- `GET /v1/experience/notifications`: authenticated reward notifications.
- Fixture routes below are registered only when `APP_ENV=development` and also require authentication.

Create a fixture run:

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

Clean up a run:

```http
DELETE /v1/dev/experience/fixture-runs/<run-id>
Authorization: Bearer <access-token>
```

Only the account that created the run can clean it up. It deletes fixture rewards and notifications, never non-fixture reward records.

## Automated E2E

Set `LOGIN_FLOW_TEST_DATABASE_URL` to a local database whose name ends in `_test` and which has all migrations applied. The integration helper refuses non-loopback hosts and never creates, migrates, truncates, or resets a database.

Run:

```powershell
go test ./internal/domain/experience ./internal/application/experience -count=1
go test ./internal/transport/http/handler -run TestExperience -count=1
go test ./internal/infrastructure/persistence/postgres -run '^TestExperience' -count=1
```
