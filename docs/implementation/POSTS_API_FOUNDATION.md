# Posts API Foundation

## Scope

The first Posts API increment creates a private post draft for the authenticated user. It is the lifecycle entry point for future post creation, not a media-upload or publication endpoint.

A newly created row has status `DRAFT`. Drafts are not returned in the public feed, do not award EXP, and do not increment Profile post statistics.

## Create a draft

```http
POST /v1/posts
Authorization: Bearer <access-token>
Content-Type: application/json
```

Request:

```json
{
  "client_request_id": "client-generated-unique-key",
  "body": "Optional post text"
}
```

- `client_request_id` is required, 8–128 characters, and scoped to the authenticated author.
- Repeating the same key with the same body returns the same draft.
- Reusing the same key with different text returns `409 idempotency_conflict`.
- `body` is optional to allow image-only drafts in a later media increment. Maximum length is 4,000 Unicode code points.
- The author ID is derived only from the verified access-token principal. It is never accepted from the request body.

Successful response (`201 Created`):

```json
{
  "data": {
    "id": "post-uuid",
    "body": null,
    "status": "DRAFT",
    "created_at": "2026-12-17T06:00:00Z",
    "updated_at": "2026-12-17T06:00:00Z"
  }
}
```

Supported errors include `unauthorized`, `invalid_request`, `invalid_client_request_id`, `invalid_post_body`, `post_body_too_long`, `idempotency_conflict`, `account_not_found`, `request_timeout`, and `posts_unavailable`.

## Lifecycle extension points

The database state constraint reserves the following lifecycle states for later increments:

```text
DRAFT
  -> MEDIA_PENDING
  -> PROCESSING
      -> PUBLISHED
      -> SOFT_REJECTED
      -> REJECTED
PUBLISHED
  -> ARCHIVED
```

Future increments should add, in order:

1. A media-asset registry and authenticated media intake route.
2. SecureImage validation/sanitization, capture-time and location evidence checks, and private object storage.
3. A post-media relationship that attaches only a successfully validated media asset to its owning draft.
4. An explicit publish transition. Feed reads and EXP/Profile statistics should consume only published posts.

The current endpoint deliberately does not accept base64, multipart image bytes, GPS coordinates, or client-supplied author IDs. Do not persist raw image binaries in the Posts table.

## Photo adjustment and evidence preservation

The mobile flow is:

`pick photo -> adjust (crop/reposition/zoom) -> preview -> upload confirmation`.

The crop output is a local PNG preview using the feed's 16:10 ratio. The original selected bytes remain unchanged in a separate state value. The later media-intake request must use the original bytes as the source evidence; the adjusted preview must not replace the source file before SecureImage extracts the source metadata. Camera-captured GPS evidence remains separate from gallery EXIF evidence.

The current mobile confirmation is UI-only. It does not send image bytes or create a published post until the media-intake pipeline is implemented.
