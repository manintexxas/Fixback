# FIXBACK Unified AI Post Flow

## Scope and output

All posts submitted through the current composer use one AI pipeline. There is no separate GENERAL path. A post requires one image; the user's accompanying text is optional context.

Model 2 generates `titleDisplay` and `descDisplay`. Those values are the card title and description. They are read-only in this implementation. No edit-title or edit-description UI or endpoint is introduced.

## Lifecycle

1. Flutter sends the selected image, optional body, and a stable `client_request_id`.
2. The API validates the request and sends the original image through SecureImage.
3. Media quality inspection is advisory and does not independently accept or reject a post.
4. Model 1 performs the initial visual relevance check. `EARLY_EXIT` stops the pipeline before Model 2.
5. Model 2 checks the image description, optional user text, relevance and consistency. `REJECT` and `REVIEW` do not create a publishable post.
6. Only `ACCEPT` proceeds to the Duplicate Active Report Guard.
7. If no duplicate is found, the backend stores a private `DRAFT`, Model 2 card fields, and the SecureImage-sanitized media derivative.
8. Flutter retrieves that sanitized derivative through the owner-authorized media endpoint and displays a read-only preview using the existing anchored dialog/card assets.
9. Cancel discards the private draft. Publish asks the backend to transition the draft to `PUBLISHED`.
10. Feed API returns only published posts. Flutter maps the response to the existing `HomePreviewPostCard`.

The database is the source of truth for publication. A draft is not visible in Feed, and an AI `ACCEPT` is not the same as a published post.

## AI decisions

| Pipeline result | Persistence | Next action |
|---|---|---|
| Model 1 `EARLY_EXIT` | None | Stop before Model 2 |
| Model 2 `REJECT` | None | Stop |
| Model 2 `REVIEW` | None | Stop publication |
| Model 2 `ACCEPT` | Private draft after duplicate guard | Preview, then user confirmation |
| Provider/validation error | None | Return safe error; Flutter uses floating notification |

Model 2 receives the Model 1 visual description and optional user text, not the raw image bytes. The original image is processed transiently by SecureImage and the media-quality checker. Only the sanitized derivative is persisted and served.

## Duplicate Active Report Guard

The guard is scoped to the authenticated owner ID (`author_id` / `user_id`), never username. It considers only an existing published report whose status is `CYCLE` or `CONFIRMED`. Reports marked `FIXED` or `ARCHIVED` do not block a new report. An identical report from another user does not block the current user.

For this first implementation, "identical" is intentionally strict. The signature combines the SHA-256 fingerprint of the SecureImage-sanitized image with normalized structured Model 2 identity fields: civic category, primary object class/type, event type, condition, material, scene context and visual features. Display title/description, GPS, location and radius are excluded.

This detects a repeat submission of the same sanitized visual evidence with the same structured issue identity. It does not prove that two different photos depict different incidents. Without location/radius or a separate stable incident-identity signal, treating different photos in the same category as identical could block unrelated reports from the same user. The agreed radius check is therefore not implemented here.

The application checks for a duplicate before it creates a draft. A partial unique PostgreSQL index on owner plus signature enforces the same rule during publication, so concurrent publish requests cannot create two active copies. A conflict returns `409 duplicate_active_report` and the existing report ID.

## HTTP contract

### Analyze and create a draft

```http
POST /v1/posts/analyze
Authorization: Bearer <access-token>
Content-Type: multipart/form-data
```

| Multipart field | Required | Rule |
|---|---|---|
| `image` | Yes | One image; maximum 32 MiB input |
| `body` | No | Maximum 4,000 Unicode code points |
| `client_request_id` | Yes | 8–128 safe characters; reused when retrying the same selected photo |

For an accepted post, the response includes `status: ISSUE_ELIGIBLE`, `persisted: true`, and a `post` whose status is `DRAFT`. Here `persisted` means a private draft and its media metadata were saved, not that the post has been published.

The draft response contains `id`, `title_display`, `desc_display`, `civic_category`, and `media_url`. The client cannot submit owner ID, AI-generated title/description, category, duplicate signature, GPS or EXIF.

### Preview media

```http
GET /v1/posts/{post_id}/media
Authorization: Bearer <access-token>
```

Published media can be read by an authenticated user. A `DRAFT` media asset can only be read by its owner. The endpoint serves only the sanitized derivative and uses the stored content type plus `X-Content-Type-Options: nosniff`.

### Publish

```http
POST /v1/posts/{post_id}/publish
Authorization: Bearer <access-token>
```

The backend verifies ownership, active account state, AI-generated card content, duplicate signature and media metadata in a database transaction. Publication is idempotent for an already-published post. A concurrent duplicate conflict returns HTTP 409.

### Discard

```http
DELETE /v1/posts/{post_id}
Authorization: Bearer <access-token>
```

Only the authenticated owner's `DRAFT` can be discarded. Published posts cannot be removed through this draft endpoint.

### Feed

```http
GET /v1/posts/feed?limit=20&offset=0
Authorization: Bearer <access-token>
```

The feed returns only `PUBLISHED` posts joined to an active account and its media. It is ordered newest-first. Limit is 1–50; default is 20.

## Persistence and storage

Migration `000027_post_analysis_media` adds `title_display`, `desc_display`, `civic_category`, `duplicate_signature` and `report_status` to `posts`, plus a `post_media` table. Ownership remains tied to the stable user ID. Username is read only as feed display data.

The local media adapter stores only sanitized files below `STORAGE_LOCAL_ROOT/posts` (default `./storage/posts`). Random storage keys are used, files are written with private permissions, and the root storage directory is ignored by Git. PostgreSQL stores the storage key, content type, byte size, SHA-256 and image dimensions, not the file contents or original EXIF.

The local filesystem adapter is for local development and a single API instance. A multi-instance production deployment needs a shared persistent volume or object-storage adapter before horizontal scaling.

## Existing assets reused

- Existing home composer and photo picker.
- Existing authenticated `ApiClient` for multipart, JSON, GET, DELETE and byte responses.
- Existing anchored dialog for preview and blocked outcomes.
- Existing floating notification for AI/network/server failures.
- Existing `HomePreviewPostCard` for Feed display.
- Model 2 `titleDisplay` and `descDisplay` are read-only. No text editing is included.
