# Maps MVP

## User flow

1. A user selects or captures a report photo in the existing Home composer.
2. Map location is optional. The user must explicitly choose **Add to Maps** before any coordinates are attached to the Post.
3. A camera photo can reuse the fresh GPS fix already acquired by the existing photo-capture flow. A gallery photo requests one foreground location fix only after the user chooses Add to Maps.
4. The user may add a place/area label. The location and label are sent with the existing Posts image-analysis request.
5. After the Post is published, the Post appears as a point on Maps. Selecting it opens the saved Post title, description, category, author, status, publication time, media, and location label.
6. Panning or zooming the map reloads the published, geolocated Posts for the visible map bounds. Search filters the loaded area and status filters re-query the same API.

## Existing resources reused

- MapLibre Flutter 0.4.1 and the existing OpenFreeMap Liberty/Dark styles.
- Existing `PhotoCapturePage`, `PhotoCaptureLocationService`, and foreground `LocationPermissionService`.
- Existing Home composer, Post image-analysis flow, Post publication lifecycle, media storage, authenticated API client, and Posts service.
- PostgreSQL/PostGIS extension established by the existing location-domain migration.

## Persistence and API

- New nullable columns on `public.posts`: `location_geog GEOGRAPHY(POINT, 4326)` and `location_label VARCHAR(160)`.
- Migration: `000031_post_report_map_location`.
- The location is stored on the same Post row in the analyzed-draft transaction. It is not a separate Post, fixture, or location-presence record.
- Location is optional. A Post without a location continues to work in Home/Feed but is omitted from Maps.
- The authenticated map endpoint is `GET /v1/posts/map` with required `west`, `south`, `east`, and `north` bounds, optional `status`, and capped `limit`.
- The PostGIS query returns only published Posts with media, an attached point, and an active non-deleted author. The map uses this endpoint and does not import or fall back to local map fixtures.

## Privacy and safety boundaries

- No background or continuous location tracking is added.
- Current location is requested only after the user explicitly attaches a point to a Post or enables Live GPS on the map.
- Enabling Live GPS on Maps is a foreground display aid. It does not write the user's location to the Post or database.
- A map pin becomes visible only after the Post is published.
- The location label is user-entered. No geocoding provider or map API key is introduced.

## MVP boundaries

- One map marker represents one published Post. Issue-cycle clustering/recurrence aggregation is not part of this MVP.
- Confirmation counts, repair-proof upload, automatic FIXED transitions, and EXP awards are not triggered by tapping a marker.
- Search covers Posts returned for the currently visible map bounds. It is not a global geocoder.
- Map data refreshes after map movement and when the Maps tab is opened. No WebSocket, polling loop, or OS push is added.
- The map endpoint caps each viewport response at 150 items from the Flutter client and 200 at the server.

## Verification

The branch includes:
- Post location and map-bounds domain validation tests.
- PostgreSQL integration coverage that persists a location on an analyzed Post and finds the published Post through a PostGIS viewport query.
- Flutter API tests for map response parsing, authenticated viewport requests, status filters, and invalid-bounds rejection.

The Chat integration branch currently owns migrations 000029 and 000030. Maps uses migration 000031 and must be integrated after those migrations so that the shared migration sequence remains monotonic.
