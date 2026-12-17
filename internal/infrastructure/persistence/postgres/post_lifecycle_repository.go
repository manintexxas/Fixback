package postgres

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"time"

	domainNotification "FB/internal/domain/notification"
	domainpost "FB/internal/domain/post"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgtype"
)

func (r *PostRepository) CreateAnalyzedDraft(
	ctx context.Context,
	input domainpost.AnalyzedDraftInput,
) (domainpost.Post, bool, error) {
	if r == nil || r.pool == nil {
		return domainpost.Post{}, false, errors.New("post repository database pool is nil")
	}

	tx, err := r.pool.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return domainpost.Post{}, false, fmt.Errorf("begin analyzed post transaction: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()

	existing, existingHash, existingErr := scanAnalyzedPost(tx.QueryRow(ctx, `
SELECT p.id::text, p.author_id::text, p.body, p.title_display, p.desc_display,
       p.civic_category, p.status, p.report_status, p.created_at, p.updated_at,
       p.published_at, p.location_label,
       ST_Y(p.location_geog::geometry), ST_X(p.location_geog::geometry), m.sha256
FROM public.posts p
LEFT JOIN public.post_media m ON m.post_id = p.id
JOIN public.users u ON u.id = p.author_id
WHERE p.author_id = $1::uuid
  AND p.client_request_id = $2
  AND u.deleted_at IS NULL AND u.status = 'ACTIVE'
FOR UPDATE OF p
`, input.AuthorID, input.ClientRequestID))
	if existingErr == nil {
		if !sameAnalyzedPost(existing, existingHash, input) {
			return domainpost.Post{}, false, domainpost.ErrIdempotencyConflict
		}
		if err := tx.Commit(ctx); err != nil {
			return domainpost.Post{}, false, fmt.Errorf("commit idempotent post read: %w", err)
		}
		existing.MediaURL = "/v1/posts/" + existing.ID + "/media"
		return existing, false, nil
	}
	if !errors.Is(existingErr, pgx.ErrNoRows) {
		return domainpost.Post{}, false, fmt.Errorf("read existing analyzed post: %w", existingErr)
	}

	var duplicateID string
	err = tx.QueryRow(ctx, `
SELECT p.id::text
FROM public.posts p
JOIN public.users u ON u.id = p.author_id
WHERE p.author_id = $1::uuid
  AND p.duplicate_signature = $2
  AND p.status = 'PUBLISHED'
  AND p.report_status IN ('CYCLE', 'CONFIRMED')
  AND u.deleted_at IS NULL AND u.status = 'ACTIVE'
LIMIT 1
`, input.AuthorID, input.DuplicateSignature).Scan(&duplicateID)
	if err == nil {
		return domainpost.Post{}, false, &domainpost.DuplicateActiveReportError{PostID: duplicateID}
	}
	if !errors.Is(err, pgx.ErrNoRows) {
		return domainpost.Post{}, false, fmt.Errorf("check duplicate active report: %w", err)
	}

	var (
		post         domainpost.Post
		body         pgtype.Text
		status       string
		reportStatus string
		publishedAt  pgtype.Timestamptz
	)
	var latitude, longitude, locationLabel any
	if input.Location != nil {
		latitude = input.Location.Latitude
		longitude = input.Location.Longitude
		locationLabel = strings.TrimSpace(input.Location.Label)
	}
	err = tx.QueryRow(ctx, `
INSERT INTO public.posts (
    author_id, client_request_id, body, title_display, desc_display,
    civic_category, duplicate_signature, status, report_status,
    location_geog, location_label
)
SELECT u.id, $2, $3, $4, $5, $6, $7, 'DRAFT', 'CYCLE',
       CASE
           WHEN $8::double precision IS NULL THEN NULL
           ELSE ST_SetSRID(ST_MakePoint($9, $8), 4326)::geography
       END,
       NULLIF($10::text, '')
FROM public.users u
WHERE u.id = $1::uuid AND u.deleted_at IS NULL AND u.status = 'ACTIVE'
ON CONFLICT (author_id, client_request_id) DO NOTHING
RETURNING id::text, author_id::text, body, title_display, desc_display,
          civic_category, status, report_status, created_at, updated_at, published_at
`, input.AuthorID, input.ClientRequestID, nullableAnalyzedPostText(input.Body),
		input.TitleDisplay, input.DescDisplay, input.CivicCategory, input.DuplicateSignature,
		latitude, longitude, locationLabel).
		Scan(&post.ID, &post.AuthorID, &body, &post.TitleDisplay, &post.DescDisplay,
			&post.CivicCategory, &status, &reportStatus, &post.CreatedAt, &post.UpdatedAt, &publishedAt)

	if errors.Is(err, pgx.ErrNoRows) {
		existing, existingHash, readErr := scanAnalyzedPost(tx.QueryRow(ctx, `
SELECT p.id::text, p.author_id::text, p.body, p.title_display, p.desc_display,
       p.civic_category, p.status, p.report_status, p.created_at, p.updated_at,
       p.published_at, p.location_label,
       ST_Y(p.location_geog::geometry), ST_X(p.location_geog::geometry), m.sha256
FROM public.posts p
LEFT JOIN public.post_media m ON m.post_id = p.id
WHERE p.author_id = $1::uuid AND p.client_request_id = $2
FOR UPDATE OF p
`, input.AuthorID, input.ClientRequestID))
		if readErr != nil {
			return domainpost.Post{}, false, fmt.Errorf("resolve concurrent post retry: %w", readErr)
		}
		if !sameAnalyzedPost(existing, existingHash, input) {
			return domainpost.Post{}, false, domainpost.ErrIdempotencyConflict
		}
		if err := tx.Commit(ctx); err != nil {
			return domainpost.Post{}, false, fmt.Errorf("commit concurrent idempotent post read: %w", err)
		}
		existing.MediaURL = "/v1/posts/" + existing.ID + "/media"
		return existing, false, nil
	}
	if err != nil {
		return domainpost.Post{}, false, fmt.Errorf("insert analyzed post draft: %w", err)
	}
	post.Status = domainpost.Status(status)
	post.ReportStatus = domainpost.ReportStatus(reportStatus)
	if input.Location != nil {
		location := *input.Location
		location.Label = strings.TrimSpace(location.Label)
		post.Location = &location
	}
	if body.Valid {
		value := body.String
		post.Body = &value
	}
	if publishedAt.Valid {
		value := publishedAt.Time.UTC()
		post.PublishedAt = &value
	}

	_, err = tx.Exec(ctx, `
INSERT INTO public.post_media (post_id, storage_key, content_type, byte_size, sha256, width, height)
VALUES ($1::uuid, $2, $3, $4, $5, $6, $7)
`, post.ID, input.Media.StorageKey, input.Media.ContentType, input.Media.ByteSize,
		input.Media.SHA256, input.Media.Width, input.Media.Height)
	if err != nil {
		return domainpost.Post{}, false, fmt.Errorf("insert analyzed post media: %w", err)
	}
	if err := tx.Commit(ctx); err != nil {
		return domainpost.Post{}, false, fmt.Errorf("commit analyzed post draft: %w", err)
	}
	post.CreatedAt = post.CreatedAt.UTC()
	post.UpdatedAt = post.UpdatedAt.UTC()
	post.MediaURL = "/v1/posts/" + post.ID + "/media"
	return post, true, nil
}

func sameAnalyzedPost(existing domainpost.Post, existingMediaHash string, input domainpost.AnalyzedDraftInput) bool {
	return samePostBodyForAnalyzed(existing.Body, input.Body) &&
		samePostLocation(existing.Location, input.Location) &&
		existingMediaHash != "" &&
		existingMediaHash == input.Media.SHA256
}

func samePostLocation(existing, requested *domainpost.PostLocation) bool {
	if existing == nil || requested == nil {
		return existing == nil && requested == nil
	}
	return existing.Latitude == requested.Latitude &&
		existing.Longitude == requested.Longitude &&
		strings.TrimSpace(existing.Label) == strings.TrimSpace(requested.Label)
}

func samePostBodyForAnalyzed(existing, requested *string) bool {
	if existing == nil || requested == nil {
		return existing == nil && requested == nil
	}
	return *existing == *requested
}

type analyzedPostScanner interface {
	Scan(dest ...any) error
}

func scanAnalyzedPost(row analyzedPostScanner) (domainpost.Post, string, error) {
	var (
		post         domainpost.Post
		body         pgtype.Text
		status       string
		reportStatus string
		publishedAt  pgtype.Timestamptz
		mediaHash     pgtype.Text
		locationLabel pgtype.Text
		latitude      pgtype.Float8
		longitude     pgtype.Float8
	)
	err := row.Scan(&post.ID, &post.AuthorID, &body, &post.TitleDisplay, &post.DescDisplay,
		&post.CivicCategory, &status, &reportStatus, &post.CreatedAt, &post.UpdatedAt,
		&publishedAt, &locationLabel, &latitude, &longitude, &mediaHash)
	if err != nil {
		return domainpost.Post{}, "", err
	}
	post.Status = domainpost.Status(status)
	post.ReportStatus = domainpost.ReportStatus(reportStatus)
	if body.Valid {
		value := body.String
		post.Body = &value
	}
	if publishedAt.Valid {
		value := publishedAt.Time.UTC()
		post.PublishedAt = &value
	}
	post.CreatedAt = post.CreatedAt.UTC()
	post.UpdatedAt = post.UpdatedAt.UTC()
	if latitude.Valid && longitude.Valid {
		label := ""
		if locationLabel.Valid {
			label = locationLabel.String
		}
		post.Location = &domainpost.PostLocation{
			Latitude: latitude.Float64,
			Longitude: longitude.Float64,
			Label: label,
		}
	}
	hash := ""
	if mediaHash.Valid {
		hash = mediaHash.String
	}
	return post, hash, nil
}

func nullableAnalyzedPostText(value *string) any {
	if value == nil {
		return nil
	}
	return *value
}

func (r *PostRepository) Publish(ctx context.Context, authorID, postID string) (domainpost.Post, error) {
	if r == nil || r.pool == nil {
		return domainpost.Post{}, errors.New("post repository database pool is nil")
	}
	tx, err := r.pool.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return domainpost.Post{}, fmt.Errorf("begin publish transaction: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()

	var (
		post               domainpost.Post
		body               pgtype.Text
		status             string
		reportStatus       string
		duplicateSignature string
		publishedAt        pgtype.Timestamptz
	)
	err = tx.QueryRow(ctx, `
SELECT p.id::text, p.author_id::text, p.body, p.title_display, p.desc_display,
       p.civic_category, p.status, p.report_status, p.created_at, p.updated_at,
       p.published_at, p.duplicate_signature
FROM public.posts p
JOIN public.users u ON u.id = p.author_id
WHERE p.id = $2::uuid AND p.author_id = $1::uuid
  AND u.deleted_at IS NULL AND u.status = 'ACTIVE'
FOR UPDATE OF p
`, authorID, postID).Scan(&post.ID, &post.AuthorID, &body, &post.TitleDisplay,
		&post.DescDisplay, &post.CivicCategory, &status, &reportStatus,
		&post.CreatedAt, &post.UpdatedAt, &publishedAt, &duplicateSignature)
	if errors.Is(err, pgx.ErrNoRows) {
		return domainpost.Post{}, domainpost.ErrPostNotFound
	}
	if err != nil {
		return domainpost.Post{}, fmt.Errorf("load post for publish: %w", err)
	}
	post.Status = domainpost.Status(status)
	post.ReportStatus = domainpost.ReportStatus(reportStatus)
	if body.Valid {
		value := body.String
		post.Body = &value
	}
	if publishedAt.Valid {
		value := publishedAt.Time.UTC()
		post.PublishedAt = &value
	}

	if post.Status == domainpost.StatusPublished {
		if err := tx.Commit(ctx); err != nil {
			return domainpost.Post{}, fmt.Errorf("commit idempotent publish: %w", err)
		}
		post.MediaURL = "/v1/posts/" + post.ID + "/media"
		return post, nil
	}
	if post.Status != domainpost.StatusDraft ||
		post.TitleDisplay == "" || post.DescDisplay == "" ||
		post.CivicCategory == "" || duplicateSignature == "" {
		return domainpost.Post{}, domainpost.ErrPostNotPublishable
	}

	var hasMedia bool
	if err := tx.QueryRow(ctx, `
SELECT EXISTS(SELECT 1 FROM public.post_media WHERE post_id = $1::uuid)
`, postID).Scan(&hasMedia); err != nil {
		return domainpost.Post{}, fmt.Errorf("verify post media: %w", err)
	}
	if !hasMedia {
		return domainpost.Post{}, domainpost.ErrPostNotPublishable
	}

	var publishedStatus, publishedReportStatus string
	var publishedCreatedAt, publishedUpdatedAt, publishedTime time.Time
	err = tx.QueryRow(ctx, `
UPDATE public.posts
SET status = 'PUBLISHED',
    published_at = clock_timestamp(),
    updated_at = clock_timestamp()
WHERE id = $1::uuid AND author_id = $2::uuid AND status = 'DRAFT'
RETURNING status, report_status, created_at, updated_at, published_at
`, postID, authorID).Scan(
		&publishedStatus, &publishedReportStatus, &publishedCreatedAt,
		&publishedUpdatedAt, &publishedTime,
	)
	if err != nil {
		var pgErr *pgconn.PgError
		if errors.As(err, &pgErr) && pgErr.Code == "23505" &&
			pgErr.ConstraintName == "posts_one_active_identical_report_uq" {
			_ = tx.Rollback(ctx)
			return domainpost.Post{}, r.duplicateActiveReport(ctx, authorID, postID, duplicateSignature)
		}
		return domainpost.Post{}, fmt.Errorf("publish post: %w", err)
	}
	if err := recordSystemNotification(
		ctx,
		tx,
		authorID,
		domainNotification.EventPostPublished,
		"post-published:"+post.ID,
		"POST",
		post.ID,
		map[string]string{"post_title": post.TitleDisplay},
		"",
	); err != nil {
		return domainpost.Post{}, err
	}

	if err := tx.Commit(ctx); err != nil {
		var pgErr *pgconn.PgError
		if errors.As(err, &pgErr) && pgErr.Code == "23505" &&
			pgErr.ConstraintName == "posts_one_active_identical_report_uq" {
			return domainpost.Post{}, r.duplicateActiveReport(ctx, authorID, postID, duplicateSignature)
		}
		return domainpost.Post{}, fmt.Errorf("commit published post: %w", err)
	}

	post.Status = domainpost.Status(publishedStatus)
	post.ReportStatus = domainpost.ReportStatus(publishedReportStatus)
	post.CreatedAt = publishedCreatedAt.UTC()
	post.UpdatedAt = publishedUpdatedAt.UTC()
	publishedTime = publishedTime.UTC()
	post.PublishedAt = &publishedTime
	post.MediaURL = "/v1/posts/" + post.ID + "/media"
	return post, nil
}

func (r *PostRepository) duplicateActiveReport(ctx context.Context, authorID, exceptPostID, signature string) error {
	var postID string
	err := r.pool.QueryRow(ctx, `
SELECT id::text
FROM public.posts
WHERE author_id = $1::uuid
  AND duplicate_signature = $3
  AND status = 'PUBLISHED'
  AND report_status IN ('CYCLE', 'CONFIRMED')
  AND id <> $2::uuid
ORDER BY published_at DESC
LIMIT 1
`, authorID, exceptPostID, signature).Scan(&postID)
	if err != nil {
		return fmt.Errorf("resolve concurrent duplicate report: %w", err)
	}
	return &domainpost.DuplicateActiveReportError{PostID: postID}
}

func (r *PostRepository) ListFeed(ctx context.Context, limit, offset int) ([]domainpost.FeedPost, error) {
	if r == nil || r.pool == nil {
		return nil, errors.New("post repository database pool is nil")
	}
	rows, err := r.pool.Query(ctx, `
SELECT p.id::text, u.username, p.title_display, p.desc_display, p.civic_category,
       p.report_status, p.published_at
FROM public.posts p
JOIN public.users u ON u.id = p.author_id
JOIN public.post_media m ON m.post_id = p.id
WHERE p.status = 'PUBLISHED'
  AND p.published_at IS NOT NULL
  AND u.deleted_at IS NULL
  AND u.status = 'ACTIVE'
ORDER BY p.published_at DESC, p.id DESC
LIMIT $1 OFFSET $2
`, limit, offset)
	if err != nil {
		return nil, fmt.Errorf("query published feed: %w", err)
	}
	defer rows.Close()

	posts := make([]domainpost.FeedPost, 0)
	for rows.Next() {
		var (
			item         domainpost.FeedPost
			reportStatus string
		)
		if err := rows.Scan(&item.ID, &item.Username, &item.TitleDisplay, &item.DescDisplay,
			&item.CivicCategory, &reportStatus, &item.PublishedAt); err != nil {
			return nil, fmt.Errorf("scan published feed: %w", err)
		}
		item.ReportStatus = domainpost.ReportStatus(reportStatus)
		item.PublishedAt = item.PublishedAt.UTC()
		item.MediaURL = "/v1/posts/" + item.ID + "/media"
		posts = append(posts, item)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate published feed: %w", err)
	}
	return posts, nil
}

func (r *PostRepository) ListMapPosts(
	ctx context.Context,
	bounds domainpost.MapBounds,
	status domainpost.ReportStatus,
	limit int,
) ([]domainpost.MapPost, error) {
	if r == nil || r.pool == nil {
		return nil, errors.New("post repository database pool is nil")
	}
	if err := bounds.Validate(); err != nil {
		return nil, err
	}
	if limit < 1 || limit > 200 {
		return nil, domainpost.ErrInvalidMapBounds
	}
	rows, err := r.pool.Query(ctx, `
SELECT p.id::text, u.username, p.title_display, p.desc_display,
       p.civic_category, p.report_status, p.published_at,
       COALESCE(p.location_label, ''),
       ST_Y(p.location_geog::geometry), ST_X(p.location_geog::geometry)
FROM public.posts p
JOIN public.users u ON u.id = p.author_id
JOIN public.post_media m ON m.post_id = p.id
WHERE p.status = 'PUBLISHED'
  AND p.published_at IS NOT NULL
  AND p.location_geog IS NOT NULL
  AND u.deleted_at IS NULL
  AND u.status = 'ACTIVE'
  AND ST_Intersects(
      p.location_geog,
      ST_MakeEnvelope($1, $2, $3, $4, 4326)::geography
  )
  AND ($5::text IS NULL OR p.report_status = $5)
ORDER BY p.published_at DESC, p.id DESC
LIMIT $6
`, bounds.West, bounds.South, bounds.East, bounds.North, nullableReportStatus(status), limit)
	if err != nil {
		return nil, fmt.Errorf("query published map posts: %w", err)
	}
	defer rows.Close()

	items := make([]domainpost.MapPost, 0)
	for rows.Next() {
		var item domainpost.MapPost
		var reportStatus string
		if err := rows.Scan(
			&item.ID, &item.Username, &item.TitleDisplay, &item.DescDisplay,
			&item.CivicCategory, &reportStatus, &item.PublishedAt,
			&item.Location.Label, &item.Location.Latitude, &item.Location.Longitude,
		); err != nil {
			return nil, fmt.Errorf("scan published map post: %w", err)
		}
		item.ReportStatus = domainpost.ReportStatus(reportStatus)
		item.PublishedAt = item.PublishedAt.UTC()
		item.MediaURL = "/v1/posts/" + item.ID + "/media"
		items = append(items, item)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate published map posts: %w", err)
	}
	return items, nil
}

func nullableReportStatus(status domainpost.ReportStatus) any {
	if status == "" {
		return nil
	}
	return string(status)
}

func (r *PostRepository) GetPublishedMedia(ctx context.Context, postID string) (domainpost.MediaAsset, error) {
	if r == nil || r.pool == nil {
		return domainpost.MediaAsset{}, errors.New("post repository database pool is nil")
	}
	var media domainpost.MediaAsset
	media.PostID = postID
	err := r.pool.QueryRow(ctx, `
SELECT m.storage_key, m.content_type, m.byte_size, m.sha256, m.width, m.height
FROM public.post_media m
JOIN public.posts p ON p.id = m.post_id
JOIN public.users u ON u.id = p.author_id
WHERE p.id = $1::uuid AND p.status = 'PUBLISHED'
  AND u.deleted_at IS NULL AND u.status = 'ACTIVE'
`, postID).Scan(&media.StorageKey, &media.ContentType, &media.ByteSize, &media.SHA256, &media.Width, &media.Height)
	if errors.Is(err, pgx.ErrNoRows) {
		return domainpost.MediaAsset{}, domainpost.ErrPostNotFound
	}
	if err != nil {
		return domainpost.MediaAsset{}, fmt.Errorf("read published post media: %w", err)
	}
	return media, nil
}


func (r *PostRepository) GetAccessibleMedia(ctx context.Context, authorID, postID string) (domainpost.MediaAsset, error) {
	if r == nil || r.pool == nil {
		return domainpost.MediaAsset{}, errors.New("post repository database pool is nil")
	}
	var media domainpost.MediaAsset
	media.PostID = postID
	err := r.pool.QueryRow(ctx, `
SELECT m.storage_key, m.content_type, m.byte_size, m.sha256, m.width, m.height
FROM public.post_media m
JOIN public.posts p ON p.id = m.post_id
JOIN public.users u ON u.id = p.author_id
WHERE p.id = $1::uuid
  AND u.deleted_at IS NULL
  AND u.status = 'ACTIVE'
  AND (
      p.status = 'PUBLISHED'
      OR (p.status = 'DRAFT' AND p.author_id = $2::uuid)
  )
`, postID, authorID).Scan(
		&media.StorageKey, &media.ContentType, &media.ByteSize,
		&media.SHA256, &media.Width, &media.Height,
	)
	if errors.Is(err, pgx.ErrNoRows) {
		return domainpost.MediaAsset{}, domainpost.ErrPostNotFound
	}
	if err != nil {
		return domainpost.MediaAsset{}, fmt.Errorf("read accessible post media: %w", err)
	}
	return media, nil
}

func (r *PostRepository) DeleteDraft(ctx context.Context, authorID, postID string) (domainpost.MediaAsset, error) {
	if r == nil || r.pool == nil {
		return domainpost.MediaAsset{}, errors.New("post repository database pool is nil")
	}
	tx, err := r.pool.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return domainpost.MediaAsset{}, fmt.Errorf("begin delete draft transaction: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()

	var (
		media       domainpost.MediaAsset
		storageKey  pgtype.Text
		contentType pgtype.Text
		sha         pgtype.Text
		byteSize    pgtype.Int8
		width       pgtype.Int4
		height      pgtype.Int4
	)
	media.PostID = postID
	err = tx.QueryRow(ctx, `
SELECT m.storage_key, m.content_type, m.sha256, m.byte_size, m.width, m.height
FROM public.posts p
LEFT JOIN public.post_media m ON m.post_id = p.id
WHERE p.id = $2::uuid AND p.author_id = $1::uuid AND p.status = 'DRAFT'
FOR UPDATE OF p
`, authorID, postID).Scan(&storageKey, &contentType, &sha, &byteSize, &width, &height)
	if errors.Is(err, pgx.ErrNoRows) {
		return domainpost.MediaAsset{}, domainpost.ErrPostNotFound
	}
	if err != nil {
		return domainpost.MediaAsset{}, fmt.Errorf("load draft media for deletion: %w", err)
	}
	if storageKey.Valid {
		media.StorageKey = storageKey.String
	}
	if contentType.Valid {
		media.ContentType = contentType.String
	}
	if sha.Valid {
		media.SHA256 = sha.String
	}
	if byteSize.Valid {
		media.ByteSize = byteSize.Int64
	}
	if width.Valid {
		media.Width = int(width.Int32)
	}
	if height.Valid {
		media.Height = int(height.Int32)
	}

	if _, err := tx.Exec(ctx, `
DELETE FROM public.posts
WHERE id = $1::uuid AND author_id = $2::uuid AND status = 'DRAFT'
`, postID, authorID); err != nil {
		return domainpost.MediaAsset{}, fmt.Errorf("delete post draft: %w", err)
	}
	if err := tx.Commit(ctx); err != nil {
		return domainpost.MediaAsset{}, fmt.Errorf("commit draft deletion: %w", err)
	}
	return media, nil
}


// IsPublished reports whether a post and its author are both publicly active.
func (r *PostRepository) IsPublished(ctx context.Context, postID string) (bool, error) {
	if r == nil || r.pool == nil {
		return false, errors.New("post repository database pool is nil")
	}
	var exists bool
	err := r.pool.QueryRow(ctx, `
SELECT EXISTS (
    SELECT 1
    FROM public.posts p
    JOIN public.users u ON u.id = p.author_id
    JOIN public.post_media m ON m.post_id = p.id
    WHERE p.id = $1::uuid
      AND p.status = 'PUBLISHED'
      AND p.published_at IS NOT NULL
      AND u.deleted_at IS NULL
      AND u.status = 'ACTIVE'
)`, postID).Scan(&exists)
	if err != nil {
		return false, fmt.Errorf("check published post: %w", err)
	}
	return exists, nil
}
