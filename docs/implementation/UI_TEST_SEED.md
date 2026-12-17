# FIXBACK UI Test Accounts and Posts

## Purpose

This command seeds six development-only user accounts and one published Post per account so Home, Profile, Activity, Message, Social, and Maps can be exercised with distinct user statistics.

The command bypasses the AI post-analysis endpoint and pipeline. It does not bypass the persistence contract:

1. Validate the username and password with the existing Sanitizer package.
2. Hash each account password with the existing Argon2id implementation.
3. Process each source image through the existing SecureImage adapter.
4. Save only the sanitized derivative through the local media store.
5. Build the duplicate signature using the Post domain contract.
6. Create a normal Post draft through `PostRepository.CreateAnalyzedDraft`.
7. Publish through `PostRepository.Publish`.
8. Persist connected relationships and the Profile lifetime / Season statistics.

No raw image, EXIF data, or source GPS metadata is inserted. The map point is an explicit seed value labelled as a test point.

## Safety and scope

The command is reachable using `DEV_SEED_MODE=ui` and refuses to run unless all checks pass:

- `APP_ENV=development`.
- `DEV_SEED_ENABLED=true`.
- `DEV_SEED_PASSWORD` is provided and passes the existing password policy.
- `DEV_SEED_CONFIRM_DATABASE` exactly matches PostgreSQL's `current_database()`.
- `DATABASE_URL` points to `localhost`, `127.0.0.1`, or `::1`.

The command will not connect to a remote database. Existing users are accepted only when the reserved UI-seed username and `.local` email match. A rerun is idempotent for the fixed UI-seed Post request ID. It refuses an account that already owns any other Post, so the expected `posts_count = 1` cannot conceal existing content.

The six photos, titles, descriptions, bodies, and map points are illustrative data for UI testing. They are not verified reports and must not be used as real-world civic evidence.

## Seed accounts

All accounts use the password value supplied through `DEV_SEED_PASSWORD`. The command generates a separate Argon2id hash and salt per account.

| Username | Posts | Contributions | Connections | Impact |
|---|---:|---:|---:|---:|
| `ui.maya` | 1 | 12 | 4 | 23 |
| `ui.dimas` | 1 | 8 | 3 | 17 |
| `ui.alya` | 1 | 5 | 3 | 11 |
| `ui.rina` | 1 | 9 | 2 | 19 |
| `ui.bayu` | 1 | 3 | 1 | 6 |
| `ui.sarah` | 1 | 15 | 1 | 31 |

Connection counts are derived from seven actual `user_connections` rows in the seed graph. The script separately writes the cumulative values and the current Jakarta Season actuals. It does not reset counters on later Seasons and does not populate Season baselines.

## Images

Extract the supplied `fixback_ui_seed_assets.zip` archive at the FIXBACK repository root. It creates:

```text
cmd/dev/ui_seed_assets/
  road_pothole.jpg
  streetlight.jpg
  blocked_sidewalk.jpg
  broken_pedestrian_path.jpg
  waste_drain.jpg
  fallen_tree_branch.jpg
```

Alternatively, set `DEV_SEED_ASSET_DIR` to the absolute directory containing those six files.

## Run on Windows PowerShell

Run from the FIXBACK repository root. Keep the database URL from the existing local `.env` or process environment. The local development database name used in this project has been `fixback_app`; change the confirmation value if `SELECT current_database()` returns a different name.

```powershell
Expand-Archive -Path .\fixback_ui_seed_assets.zip -DestinationPath . -Force

$env:APP_ENV = "development"
$env:DEV_SEED_MODE = "ui"
$env:DEV_SEED_ENABLED = "true"
$env:DEV_SEED_PASSWORD = "Choose-A-Strong-Dev-Password!"
$env:DEV_SEED_CONFIRM_DATABASE = "fixback_app"
$env:DEV_SEED_ASSET_DIR = (Resolve-Path .\cmd\dev\ui_seed_assets).Path

go run ./cmd/dev
```

Use a password that passes the active FIXBACK password policy. The example above is a placeholder. Do not commit it to `.env` or source control.

Before starting the API for app testing, use the real PostgreSQL Posts mode (`POSTS_MODE=live`). If the API remains in mock Posts mode, the seeded PostgreSQL feed and map records will not be the source used by the app.

## Verification queries

After the command completes, this query checks the six accounts and their four public cumulative counters:

```sql
SELECT
    u.username,
    s.posts_count,
    s.contributions_count,
    s.connections_count,
    s.impact_count
FROM public.users AS u
JOIN public.user_profile_statistics AS s ON s.user_id = u.id
WHERE u.username IN (
    'ui.maya', 'ui.dimas', 'ui.alya',
    'ui.rina', 'ui.bayu', 'ui.sarah'
)
ORDER BY u.username;
```

This query checks exactly one Post for each account and confirms it is published with a media record and map point:

```sql
SELECT
    u.username,
    COUNT(p.id) AS posts_total,
    COUNT(*) FILTER (WHERE p.status = 'PUBLISHED') AS published_posts,
    COUNT(m.post_id) AS media_records,
    COUNT(*) FILTER (WHERE p.location_geog IS NOT NULL) AS map_points
FROM public.users AS u
LEFT JOIN public.posts AS p ON p.author_id = u.id
LEFT JOIN public.post_media AS m ON m.post_id = p.id
WHERE u.username IN (
    'ui.maya', 'ui.dimas', 'ui.alya',
    'ui.rina', 'ui.bayu', 'ui.sarah'
)
GROUP BY u.username
ORDER BY u.username;
```

Expected for every account: `posts_total = 1`, `published_posts = 1`, `media_records = 1`, and `map_points = 1`.

## Important limitation

The repository changes and asset bundle are prepared, but a GitHub-connected session cannot execute SQL against the developer's local PostgreSQL instance or copy files into that machine. The seed rows are created only when the command above is run against the explicitly confirmed local development database.
