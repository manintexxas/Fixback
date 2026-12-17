# FIXBACK Social Card Actions (Development Mock)

## Scope

This implementation connects the existing Home post-card actions to a social API only when all of the following are true:

- `APP_ENV=development`
- `POSTS_MODE=mock`
- The Posts feed response reports `meta.posts_mode = MOCK`

The existing Home card, profile overlay, and bottom sheet are retained. No new card design is introduced.

## Available actions

| UI action | API behavior |
|---|---|
| Like / Unlike | Per-user idempotent reaction state |
| Comment | Create and list comments, with input capped at 1,000 Unicode characters |
| Share | Opens the native share sheet; records a share only when the platform reports a successful share |
| Connect | Creates or cancels an outgoing connection request |
| View profile | Reads public account identity, location label, and four cumulative statistic values |

## Endpoints

All endpoints require a verified FIXBACK access token.

| Method | Endpoint |
|---|---|
| GET | `/v1/posts/:id/interactions` |
| POST | `/v1/posts/:id/like` |
| DELETE | `/v1/posts/:id/like` |
| GET | `/v1/posts/:id/comments` |
| POST | `/v1/posts/:id/comments` |
| POST | `/v1/posts/:id/share` |
| GET | `/v1/users/:username/profile` |
| POST | `/v1/users/:username/connections` |
| DELETE | `/v1/users/:username/connections` |

Social post actions reject IDs that do not resolve to currently published posts. Connect rejects self-connections. Comment bodies are strictly decoded, size-limited at HTTP, normalized, and length-limited in the domain layer.

## Data isolation

Like, comment, share, and outgoing connection-request state is held in a process-local in-memory repository. It is not written to PostgreSQL and disappears when the API process restarts.

The public profile adapter performs read-only PostgreSQL queries for active account identity, the user-selected location label, and the four existing cumulative statistics. It does not select credentials, email, coordinates, cooldown metadata, or Season baselines. The Flutter profile preview hides Season comparison values and continues to show the cumulative main counts.

The Activity notification system is intentionally not emitted by these mock social actions. Unified Activity notifications are persistent. Emitting notifications from volatile interactions would create durable records for actions that disappear on restart and would give mock interactions a misleading lifetime.

## Production boundary

This is an isolated end-to-end test implementation, not a production social persistence layer. Production Like, Comment, Share, Connect acceptance/decline, abuse controls, idempotent notification fan-out, and durable social statistics require their own repository and transaction design. In LIVE Posts mode these mock social routes are not registered and the UI does not present local state changes as successful server actions.
