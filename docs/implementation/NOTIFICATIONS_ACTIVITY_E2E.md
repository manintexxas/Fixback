# FIXBACK Activity Notifications E2E

## Purpose

Activity is the user's unified in-app notification inbox. Social events and system events share one persistent recipient-owned notification model. This is not a second activity feed and it is not an operating-system push notification service.

The implementation is delivered in an isolated feature branch based on the current `main`. It keeps the existing Activity layout, FIXBACK theme tokens, segmented filters, and Activity header. The current EXP notification table and `GET /v1/experience/notifications` endpoint remain available for compatibility.

## Event categories

### Social events

| Event | Activity presentation | Producer status |
|---|---|---|
| `CONNECTION_REQUESTED` | A user sent a connection request | Contract ready; Connect workflow not present |
| `CONNECTION_ACCEPTED` | A user accepted a connection request | Contract ready; Connect workflow not present |
| `POST_LIKED` | A user liked a post | Contract ready; post-interaction API not present |
| `POST_COMMENTED` | A user commented on a post | Contract ready; comment API not present |
| `POST_SHARED` | A user shared a post | Contract ready; share API not present |
| `MENTIONED` | A user mentioned the recipient | Contract ready; mention API not present |

All social events require a different actor and recipient. The actor's stable user ID is stored, and the username is resolved when the inbox is read.

### System events

| Event | Activity presentation | Producer status |
|---|---|---|
| `POST_PUBLISHED` | Post published successfully | Integrated in the same PostgreSQL transaction as `DRAFT` → `PUBLISHED` |
| `POST_UPLOAD_FAILED` | Post processing/upload failed | Best-effort producer for server-side media, AI, timeout, and draft-persistence failures |
| `USERNAME_CHANGED` | Username changed successfully | Integrated transactionally |
| `USERNAME_CHANGE_AVAILABLE` | Username can be changed again after cooldown | Integrated as a lazy server-side reminder |
| `PASSWORD_CHANGED` | Password changed successfully | Integrated transactionally |
| `PROFILE_UPDATED` | Profile updated successfully | Contract ready for additional profile fields |
| `PROFILE_PHOTO_UPDATED` | Profile photo updated | Integrated with the existing profile-photo cooldown operation |
| `PROFILE_LOCATION_UPDATED` | Profile location updated | Integrated transactionally |
| `EXP_REWARDED` | EXP reward received | Integrated transactionally with the EXP ledger |

Like, comment, share, and Connect are not fabricated by the current implementation. Their event contracts are ready, but their originating business workflows still need to emit them when those workflows exist. Post publication is emitted only after the database commits the publish transition. Server-side submission failures emit a generic failure notification without storing internal error details. Client-side network failures that never reach the API cannot be persisted by the backend.

The current Posts API creates a private `DRAFT`. A draft is not treated as a successful publication notification.

## Backend design

### Persistence

Migration `000028_user_notifications` creates `public.user_notifications`.

Important properties:

- `recipient_user_id` is the authenticated inbox owner.
- `actor_user_id` is optional and used for social activity.
- `event_type` and `category` distinguish the notification intent.
- `resource_type` and `resource_id` are optional navigation references.
- `payload` contains a small JSON object of display-safe metadata.
- `idempotency_key` is unique per recipient, so a retried source event does not create a duplicate.
- `read_at` persists the read state.
- `fixture_run_id` links development notifications to the existing owner-scoped EXP fixture cleanup boundary.

System notifications are written inside the same PostgreSQL transaction as username/password/profile/reward changes. If the source operation rolls back, the notification rolls back too.

The old `user_experience_notifications` table is intentionally retained. EXP reward writes create both the legacy EXP notification and the unified Activity notification in the same transaction.

### HTTP contract

All routes require an authenticated FIXBACK access token.

| Method | Endpoint | Result |
|---|---|---|
| GET | `/v1/notifications?limit=30` | Inbox items and total unread count |
| PATCH | `/v1/notifications/:notificationID/read` | Marks one recipient-owned notification as read |
| PATCH | `/v1/notifications/read-all` | Marks all unread notifications for the authenticated recipient as read |

The list limit is 1–50 and defaults to 20. Read operations always derive the owner from the verified token. A user cannot mark another user's notification as read.

The service does not expose a client-controlled endpoint to publish arbitrary notification events. Feature modules call the internal `NotificationService.Publish` application boundary.

### Username cooldown reminder

The server uses the existing 14-day username cooldown and database clock. When an authenticated inbox read occurs after the deadline, the repository inserts one `USERNAME_CHANGE_AVAILABLE` notification, keyed by the original username-change timestamp.

This reminder is lazy: it is materialized on the next inbox read after the deadline. It is not a scheduled job, push notification, or background delivery.

## Flutter integration

- `NotificationApi` loads the inbox and marks one/all notifications as read.
- `AuthRepository` obtains the current access token and uses the existing `ApiClient`.
- `AuthController` exposes the authenticated notification operations.
- `AppEntryPoint` supplies those operations to `AppShell`.
- `AppShell` loads Activity notifications at authenticated startup and refreshes when Activity is selected.
- `ActivityPage` maps backend events to the existing visual rows and updates the navigation unread indicator.
- The existing All / Actions / Posts filter is retained. Post-related interactions and post system updates appear under Posts; connection and account actions remain under Actions.

Activity is refreshed on app entry and when the Activity tab is selected. There is no WebSocket or periodic background polling yet. The UI does not show static preview notifications when the live API is wired but unavailable; it shows a retry state instead. The static fixtures remain available for isolated widget tests.

## Contract for future event producers

Feature services should publish events only after their business operation is known to have succeeded. For business writes in PostgreSQL, prefer inserting the notification in the same transaction.

A social event should include:

- The recipient account ID.
- A different actor account ID.
- The event type and `SOCIAL` category.
- A stable source idempotency key such as `post-liked:<post-id>:<actor-id>`.
- Optional resource type/ID and display-safe payload fields.

A system event should include:

- The recipient account ID.
- No actor account ID.
- The event type and `SYSTEM` category.
- A stable source-event idempotency key.
- Only display-safe metadata. Never include passwords, tokens, raw image metadata, private coordinates, or internal exception details.

The domain validator rejects unsupported event types, self-social events, mismatched categories, malformed payloads, and oversized payloads.

## Verification

Apply all migrations through `000028` to a dedicated local test database whose name ends in `_test`, then set `LOGIN_FLOW_TEST_DATABASE_URL`.

Backend:

```powershell
go test ./internal/domain/notification ./internal/application/notification -count=1
go test ./internal/transport/http/handler -run "^TestNotification" -count=1
go test ./internal/infrastructure/persistence/postgres -run "^TestNotification" -count=1
go test -race ./internal/domain/notification ./internal/application/notification ./internal/infrastructure/persistence/postgres -count=1
```

Flutter:

```powershell
cd mobile/user
flutter test test/notification_models_test.dart test/notification_api_test.dart test/activity_notification_e2e_test.dart
flutter analyze --no-fatal-infos
```

The PostgreSQL integration tests use the existing safe test-database helper. They do not create, migrate, truncate, or reset a database.

## Deliberate boundaries

- No OS push notifications.
- No WebSocket/live delivery.
- No notification preferences or per-event mute settings.
- No destructive notification deletion.
- No pagination cursor yet; the list uses a bounded limit.
- No Post or Connect business logic is introduced by this module. It only adds notification hooks at the existing Post publish and server-side failure boundaries.
- No Chat or Post media pipeline changes are required for this contract.
