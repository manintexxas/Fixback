# FIXBACK SecureImage Layer

## Scope

This package adapts the public Go API of 03-SecureImage without changing the
upstream dependency. This is Layer 1 only. It does not create an upload
endpoint, persist files, run Quality Check, or call an AI model.

## Processing

The adapter receives original image bytes and:
1. Enforces the dependency's 32 MiB input limit.
2. Detects the source format from the binary signature.
3. Extracts all metadata exposed by the dependency, including additional EXIF
   raw tags and always-on GPS extraction.
4. Preserves the complete source metadata report and findings.
5. Re-encodes the pixels into a separate sanitized derivative.
6. Records distinct SHA-256 hashes for original and sanitized bytes.

The original byte slice is never modified. Sanitized bytes are returned
separately and are not automatically stored.

## Evidence retained for future correlation

The evidence snapshot contains:
- Original SHA-256, size, detected format, and dimensions.
- Sanitized SHA-256, size, format, and dimensions after successful processing.
- EXIF capture-time observations, including state and timezone-offset flag.
- UTC capture-time hint only when the source explicitly contains an offset.
- GPS coordinates, positioning error, DOP, GPS timestamp, measurement mode,
  satellites, status, and map datum where present.
- Camera make/model and software declaration.
- EXIF orientation, raw tags, parser findings, and sanitization report.

The exact hash detects byte-identical files only. It does not identify the
same scene after recompression, cropping, resizing, or re-photography.

A later nearby-damage correlation service should combine validated location,
location accuracy, capture-time windows, report category, perceptual image
similarity or embeddings, and human review. EXIF GPS and capture time are
user-controlled metadata and cannot be treated as tamper-proof evidence.
EXIF details should be considered supporting signals, not authoritative truth.

## Editing footprint

The adapter records EXIF Software declarations that match known image editors
or AI-generation tools. A match creates a WARNING indicator only.

A declared Photoshop or AI tool is not proof of manipulation or AI generation.
Missing metadata is not proof that the image is original. This layer does not
detect pixel-level edits, object removal, composites, or AI-generated pixels.

## Timezone policy

The adapter preserves DateTimeOriginal and HasOffset independently. When
HasOffset is false, the parsed source value is retained for audit but no UTC
value is derived. The later Gallery evidence validator must mark the image
SOFT_REJECTED if the required timezone offset is absent.

GPS timestamps are a separate GPS evidence field. They must not silently
replace DateTimeOriginal.

## Dependency boundary and limitations

The inspected public API currently exposes EXIF extraction and image
sanitization. Although source constants for XMP, IPTC, and C2PA exist, this
does not establish that extraction for those standards is implemented.
This integration relies only on the public API's actual returned report.

## Privacy

The full metadata report can contain precise GPS coordinates, raw metadata,
and device details. Keep it server-side with restricted access. Do not expose
raw EXIF tags or exact coordinates in ordinary client responses.
