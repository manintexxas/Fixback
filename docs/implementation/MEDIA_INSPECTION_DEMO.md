# Media Inspection Demo

## Purpose

`POST /v1/media/inspect` is a temporary test endpoint used by the Home photo
composer to determine whether the selected original image can be processed by
03-SecureImage.

This endpoint is not a post upload endpoint and does not publish content.

## Request

- Method: `POST`
- Path: `/v1/media/inspect`
- Authentication: existing FIXBACK user access token
- Content type: `multipart/form-data`
- Required file field: `image`
- Maximum image size: 32 MiB

The server accepts exactly one image part. It detects the real image format
from the binary signature rather than trusting the filename or declared MIME.

## Processing behavior

The request passes original image bytes to the FIXBACK SecureImage adapter.
SecureImage extracts the source EXIF report, builds an evidence snapshot, and
creates a sanitized derivative. The HTTP handler returns only a small summary:
source format and size, sanitized format and dimensions, verification state,
and the number of editing-footprint indicators.

Precise GPS coordinates, raw EXIF tags, and the complete metadata report are
not returned to the mobile client.

## In-memory-only guarantee

The handler uses a streaming multipart reader and does not call
`ParseMultipartForm`, create temporary upload files, or write to the media
storage folder. It does not call PostgreSQL or the Posts API. Request bytes,
the evidence report, and the sanitized derivative are held in memory for the
request and become eligible for garbage collection when the handler returns.

This is a demo/testing path, not a permanent media-ingestion contract.

## Successful response

```json
{
  "data": {
    "status": "PROCESSABLE",
    "original": {
      "format": "jpeg",
      "size_bytes": 2457600,
      "width": 4032,
      "height": 3024,
      "sha256": "..."
    },
    "sanitized": {
      "format": "jpeg",
      "size_bytes": 1835000,
      "width": 4032,
      "height": 3024,
      "sha256": "...",
      "sanitization_state": "passed",
      "verification_state": "passed"
    },
    "editing_footprint": {
      "status": "INDICATOR_OBSERVED",
      "indicator_count": 1
    }
  }
}
```

The values above are illustrative.

## Failure responses

| HTTP | Error | Meaning |
|---|---|---|
| 400 | `image_required` | No image was supplied. |
| 400 | `multipart_image_required` | Request is not multipart form data. |
| 400 | `image_field_required` | Required field `image` is missing. |
| 400 | `unexpected_multipart_field` | More than one multipart part was supplied. |
| 413 | `image_too_large` | Image exceeds 32 MiB or request limit. |
| 415 | `unsupported_image_format` | Image signature is not supported. |
| 422 | `image_unprocessable` | Image structure or decoding failed. |
| 504 | `request_timeout` | Processing exceeded the handler timeout. |

The mobile UI displays a success dialog for `PROCESSABLE` and a failure dialog
for unsupported, oversized, or unprocessable images. No file or post is saved
in either case.
