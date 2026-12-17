// Package mockpost provides volatile post-flow adapters for explicit local testing.
// No database or filesystem access is performed by this package.
package mockpost

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"os"
	"sort"
	"strings"
	"sync"
	"time"

	domainpost "FB/internal/domain/post"
)

var (
	ErrInvalidMediaKey = errors.New("invalid in-memory media key")
	ErrEmptyMedia      = errors.New("media content is empty")
)

type MemoryMediaStore struct {
	mu     sync.RWMutex
	media  map[string][]byte
}

func NewMemoryMediaStore() *MemoryMediaStore {
	return &MemoryMediaStore{media: make(map[string][]byte)}
}

func (s *MemoryMediaStore) Save(ctx context.Context, content []byte, extension string) (string, error) {
	if s == nil {
		return "", errors.New("in-memory media store is nil")
	}
	if err := ctx.Err(); err != nil {
		return "", err
	}
	if len(content) == 0 {
		return "", ErrEmptyMedia
	}

	extension = strings.ToLower(strings.TrimSpace(extension))
	switch extension {
	case ".jpg", ".jpeg", ".png", ".webp":
	default:
		return "", ErrInvalidMediaKey
	}

	var random [24]byte
	if _, err := rand.Read(random[:]); err != nil {
		return "", fmt.Errorf("generate in-memory media key: %w", err)
	}
	key := "mock/posts/" + hex.EncodeToString(random[:]) + extension

	copyOfContent := append([]byte(nil), content...)
	s.mu.Lock()
	s.media[key] = copyOfContent
	s.mu.Unlock()
	return key, nil
}

func (s *MemoryMediaStore) Open(ctx context.Context, key string) (io.ReadCloser, error) {
	if s == nil {
		return nil, errors.New("in-memory media store is nil")
	}
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	if !validMemoryMediaKey(key) {
		return nil, ErrInvalidMediaKey
	}

	s.mu.RLock()
	content, exists := s.media[key]
	if exists {
		content = append([]byte(nil), content...)
	}
	s.mu.RUnlock()
	if !exists {
		return nil, os.ErrNotExist
	}
	return io.NopCloser(bytes.NewReader(content)), nil
}

func (s *MemoryMediaStore) Delete(ctx context.Context, key string) error {
	if s == nil {
		return errors.New("in-memory media store is nil")
	}
	if err := ctx.Err(); err != nil {
		return err
	}
	if !validMemoryMediaKey(key) {
		return ErrInvalidMediaKey
	}

	s.mu.Lock()
	delete(s.media, key)
	s.mu.Unlock()
	return nil
}

func validMemoryMediaKey(key string) bool {
	key = strings.TrimSpace(key)
	if !strings.HasPrefix(key, "mock/posts/") {
		return false
	}
	name := strings.TrimPrefix(key, "mock/posts/")
	if name == "" || strings.Contains(name, "/") || strings.Contains(name, "..") {
		return false
	}
	return true
}

type memoryPostRecord struct {
	post               domainpost.Post
	duplicateSignature string
	media              domainpost.MediaAsset
}

type MemoryRepository struct {
	mu              sync.RWMutex
	posts           map[string]memoryPostRecord
	requestIndex    map[string]string
	usernameResolver func(context.Context, string) (string, error)
}

func NewMemoryRepository() *MemoryRepository {
	return &MemoryRepository{
		posts:        make(map[string]memoryPostRecord),
		requestIndex: make(map[string]string),
	}
}

// SetAuthorUsernameResolver enriches volatile mock feed cards with the
// authoritative display username. The resolver is read-only and is never
// called while the repository lock is held.
func (r *MemoryRepository) SetAuthorUsernameResolver(resolve func(context.Context, string) (string, error)) {
	r.mu.Lock()
	r.usernameResolver = resolve
	r.mu.Unlock()
}

func (r *MemoryRepository) CreateDraft(
	ctx context.Context,
	authorID string,
	clientRequestID string,
	body *string,
) (domainpost.Post, error) {
	if err := ctx.Err(); err != nil {
		return domainpost.Post{}, err
	}
	r.mu.Lock()
	defer r.mu.Unlock()

	requestKey := postRequestKey(authorID, clientRequestID)
	if existingID, exists := r.requestIndex[requestKey]; exists {
		existing := r.posts[existingID].post
		if !sameBody(existing.Body, body) {
			return domainpost.Post{}, domainpost.ErrIdempotencyConflict
		}
		return clonePost(existing), nil
	}

	id, err := newPostID()
	if err != nil {
		return domainpost.Post{}, fmt.Errorf("generate mock post ID: %w", err)
	}
	now := time.Now().UTC()
	post := domainpost.Post{
		ID:        id,
		AuthorID:  authorID,
		Body:      cloneText(body),
		Status:    domainpost.StatusDraft,
		CreatedAt: now,
		UpdatedAt: now,
	}
	r.posts[post.ID] = memoryPostRecord{post: post}
	r.requestIndex[requestKey] = post.ID
	return clonePost(post), nil
}

func (r *MemoryRepository) CreateAnalyzedDraft(
	ctx context.Context,
	input domainpost.AnalyzedDraftInput,
) (domainpost.Post, bool, error) {
	if err := ctx.Err(); err != nil {
		return domainpost.Post{}, false, err
	}
	r.mu.Lock()
	defer r.mu.Unlock()

	requestKey := postRequestKey(input.AuthorID, input.ClientRequestID)
	if existingID, exists := r.requestIndex[requestKey]; exists {
		existing := r.posts[existingID]
		if !sameBody(existing.post.Body, input.Body) ||
			!samePostLocation(existing.post.Location, input.Location) ||
			existing.media.SHA256 == "" ||
			existing.media.SHA256 != input.Media.SHA256 {
			return domainpost.Post{}, false, domainpost.ErrIdempotencyConflict
		}
		return clonePost(existing.post), false, nil
	}

	if duplicateID := r.findActiveDuplicateLocked(input.AuthorID, "", input.DuplicateSignature); duplicateID != "" {
		return domainpost.Post{}, false, &domainpost.DuplicateActiveReportError{PostID: duplicateID}
	}

	if input.DuplicateSignature == "" || input.Media.StorageKey == "" || input.Media.SHA256 == "" {
		return domainpost.Post{}, false, domainpost.ErrInvalidAnalyzedContent
	}

	id, err := newPostID()
	if err != nil {
		return domainpost.Post{}, false, fmt.Errorf("generate mock post ID: %w", err)
	}
	now := time.Now().UTC()
	post := domainpost.Post{
		ID:            id,
		AuthorID:      input.AuthorID,
		Body:          cloneText(input.Body),
		TitleDisplay:  input.TitleDisplay,
		DescDisplay:   input.DescDisplay,
		CivicCategory: input.CivicCategory,
		Status:        domainpost.StatusDraft,
		ReportStatus:  domainpost.ReportStatusCycle,
		CreatedAt:     now,
		UpdatedAt:     now,
		MediaURL:      "",
		Location:      cloneLocation(input.Location),
	}
	media := input.Media
	media.PostID = post.ID
	r.posts[post.ID] = memoryPostRecord{
		post:               post,
		duplicateSignature: input.DuplicateSignature,
		media:              media,
	}
	r.requestIndex[requestKey] = post.ID
	return clonePost(post), true, nil
}

func (r *MemoryRepository) Publish(ctx context.Context, authorID, postID string) (domainpost.Post, error) {
	if err := ctx.Err(); err != nil {
		return domainpost.Post{}, err
	}
	r.mu.Lock()
	defer r.mu.Unlock()

	record, exists := r.posts[postID]
	if !exists || record.post.AuthorID != authorID {
		return domainpost.Post{}, domainpost.ErrPostNotFound
	}
	if record.post.Status == domainpost.StatusPublished {
		return clonePost(record.post), nil
	}
	if record.post.Status != domainpost.StatusDraft ||
		record.post.TitleDisplay == "" ||
		record.post.DescDisplay == "" ||
		record.post.CivicCategory == "" ||
		record.duplicateSignature == "" ||
		record.media.StorageKey == "" {
		return domainpost.Post{}, domainpost.ErrPostNotPublishable
	}

	if duplicateID := r.findActiveDuplicateLocked(authorID, postID, record.duplicateSignature); duplicateID != "" {
		return domainpost.Post{}, &domainpost.DuplicateActiveReportError{PostID: duplicateID}
	}

	now := time.Now().UTC()
	record.post.Status = domainpost.StatusPublished
	record.post.UpdatedAt = now
	record.post.PublishedAt = &now
	record.post.MediaURL = "/v1/posts/" + record.post.ID + "/media"
	r.posts[postID] = record
	return clonePost(record.post), nil
}

func (r *MemoryRepository) ListFeed(ctx context.Context, limit, offset int) ([]domainpost.FeedPost, error) {
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	r.mu.RLock()
	records := make([]memoryPostRecord, 0, len(r.posts))
	for _, record := range r.posts {
		if record.post.Status == domainpost.StatusPublished && record.post.PublishedAt != nil {
			records = append(records, record)
		}
	}
	resolveUsername := r.usernameResolver
	r.mu.RUnlock()

	feed := make([]domainpost.FeedPost, 0, len(records))
	for _, record := range records {
		username := "mock-user"
		if resolveUsername != nil {
			resolved, err := resolveUsername(ctx, record.post.AuthorID)
			if err != nil {
				return nil, fmt.Errorf("resolve mock feed author username: %w", err)
			}
			username = resolved
		}
		feed = append(feed, domainpost.FeedPost{
			ID:            record.post.ID,
			Username:      username,
			TitleDisplay:  record.post.TitleDisplay,
			DescDisplay:   record.post.DescDisplay,
			CivicCategory: record.post.CivicCategory,
			ReportStatus:  record.post.ReportStatus,
			PublishedAt:   *record.post.PublishedAt,
			MediaURL:      "/v1/posts/" + record.post.ID + "/media",
		})
	}

	sort.Slice(feed, func(i, j int) bool {
		if feed[i].PublishedAt.Equal(feed[j].PublishedAt) {
			return feed[i].ID > feed[j].ID
		}
		return feed[i].PublishedAt.After(feed[j].PublishedAt)
	})
	if offset >= len(feed) {
		return []domainpost.FeedPost{}, nil
	}
	end := offset + limit
	if end > len(feed) {
		end = len(feed)
	}
	return feed[offset:end], nil
}

func (r *MemoryRepository) ListMapPosts(
	ctx context.Context,
	bounds domainpost.MapBounds,
	status domainpost.ReportStatus,
	limit int,
) ([]domainpost.MapPost, error) {
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	if err := bounds.Validate(); err != nil {
		return nil, err
	}
	if limit < 1 || limit > 200 {
		return nil, domainpost.ErrInvalidMapBounds
	}
	switch status {
	case "", domainpost.ReportStatusCycle, domainpost.ReportStatusConfirmed,
		domainpost.ReportStatusFixed, domainpost.ReportStatusArchived:
	default:
		return nil, domainpost.ErrInvalidMapBounds
	}

	r.mu.RLock()
	records := make([]memoryPostRecord, 0, len(r.posts))
	for _, record := range r.posts {
		if record.post.Status != domainpost.StatusPublished ||
			record.post.PublishedAt == nil ||
			record.post.Location == nil ||
			record.media.StorageKey == "" ||
			(status != "" && record.post.ReportStatus != status) {
			continue
		}
		location := record.post.Location
		if location.Longitude < bounds.West ||
			location.Longitude > bounds.East ||
			location.Latitude < bounds.South ||
			location.Latitude > bounds.North {
			continue
		}
		records = append(records, record)
	}
	resolveUsername := r.usernameResolver
	r.mu.RUnlock()

	items := make([]domainpost.MapPost, 0, len(records))
	for _, record := range records {
		username := "mock-user"
		if resolveUsername != nil {
			resolved, err := resolveUsername(ctx, record.post.AuthorID)
			if err != nil {
				return nil, fmt.Errorf("resolve mock map author username: %w", err)
			}
			username = resolved
		}
		post := record.post
		items = append(items, domainpost.MapPost{
			ID:            post.ID,
			Username:      username,
			TitleDisplay:  post.TitleDisplay,
			DescDisplay:   post.DescDisplay,
			CivicCategory: post.CivicCategory,
			ReportStatus:  post.ReportStatus,
			PublishedAt:   *post.PublishedAt,
			MediaURL:      "/v1/posts/" + post.ID + "/media",
			Location:      *cloneLocation(post.Location),
		})
	}

	sort.Slice(items, func(i, j int) bool {
		if items[i].PublishedAt.Equal(items[j].PublishedAt) {
			return items[i].ID > items[j].ID
		}
		return items[i].PublishedAt.After(items[j].PublishedAt)
	})
	if len(items) > limit {
		items = items[:limit]
	}
	return items, nil
}

func samePostLocation(left, right *domainpost.PostLocation) bool {
	if left == nil || right == nil {
		return left == nil && right == nil
	}
	return left.Latitude == right.Latitude &&
		left.Longitude == right.Longitude &&
		strings.TrimSpace(left.Label) == strings.TrimSpace(right.Label)
}

func cloneLocation(value *domainpost.PostLocation) *domainpost.PostLocation {
	if value == nil {
		return nil
	}
	cloned := *value
	return &cloned
}

func (r *MemoryRepository) GetPublishedMedia(ctx context.Context, postID string) (domainpost.MediaAsset, error) {
	if err := ctx.Err(); err != nil {
		return domainpost.MediaAsset{}, err
	}
	r.mu.RLock()
	record, exists := r.posts[postID]
	r.mu.RUnlock()
	if !exists || record.post.Status != domainpost.StatusPublished {
		return domainpost.MediaAsset{}, domainpost.ErrPostNotFound
	}
	return record.media, nil
}

func (r *MemoryRepository) GetAccessibleMedia(ctx context.Context, authorID, postID string) (domainpost.MediaAsset, error) {
	if err := ctx.Err(); err != nil {
		return domainpost.MediaAsset{}, err
	}
	r.mu.RLock()
	record, exists := r.posts[postID]
	r.mu.RUnlock()
	if !exists {
		return domainpost.MediaAsset{}, domainpost.ErrPostNotFound
	}
	if record.post.Status != domainpost.StatusPublished &&
		!(record.post.Status == domainpost.StatusDraft && record.post.AuthorID == authorID) {
		return domainpost.MediaAsset{}, domainpost.ErrPostNotFound
	}
	return record.media, nil
}

func (r *MemoryRepository) DeleteDraft(ctx context.Context, authorID, postID string) (domainpost.MediaAsset, error) {
	if err := ctx.Err(); err != nil {
		return domainpost.MediaAsset{}, err
	}
	r.mu.Lock()
	defer r.mu.Unlock()

	record, exists := r.posts[postID]
	if !exists || record.post.AuthorID != authorID || record.post.Status != domainpost.StatusDraft {
		return domainpost.MediaAsset{}, domainpost.ErrPostNotFound
	}
	delete(r.posts, postID)
	for requestKey, indexedPostID := range r.requestIndex {
		if indexedPostID == postID {
			delete(r.requestIndex, requestKey)
		}
	}
	return record.media, nil
}

func (r *MemoryRepository) findActiveDuplicateLocked(authorID, exceptPostID, signature string) string {
	if signature == "" {
		return ""
	}
	for postID, record := range r.posts {
		if postID == exceptPostID ||
			record.post.AuthorID != authorID ||
			record.post.Status != domainpost.StatusPublished ||
			(record.post.ReportStatus != domainpost.ReportStatusCycle && record.post.ReportStatus != domainpost.ReportStatusConfirmed) {
			continue
		}
		if record.duplicateSignature == signature {
			return postID
		}
	}
	return ""
}

func postRequestKey(authorID, requestID string) string {
	return authorID + "\x00" + requestID
}

func sameBody(left, right *string) bool {
	if left == nil || right == nil {
		return left == nil && right == nil
	}
	return *left == *right
}

func cloneText(value *string) *string {
	if value == nil {
		return nil
	}
	cloned := *value
	return &cloned
}

func clonePost(value domainpost.Post) domainpost.Post {
	value.Body = cloneText(value.Body)
	value.Location = cloneLocation(value.Location)
	if value.PublishedAt != nil {
		publishedAt := *value.PublishedAt
		value.PublishedAt = &publishedAt
	}
	return value
}

func newPostID() (string, error) {
	var value [16]byte
	if _, err := rand.Read(value[:]); err != nil {
		return "", fmt.Errorf("read random source: %w", err)
	}
	value[6] = (value[6] & 0x0f) | 0x40
	value[8] = (value[8] & 0x3f) | 0x80
	raw := hex.EncodeToString(value[:])
	return raw[:8] + "-" + raw[8:12] + "-" + raw[12:16] + "-" + raw[16:20] + "-" + raw[20:], nil
}


// IsPublished reports whether a post is currently visible in the in-memory feed.
func (r *MemoryRepository) IsPublished(ctx context.Context, postID string) (bool, error) {
	if err := ctx.Err(); err != nil {
		return false, err
	}
	r.mu.RLock()
	defer r.mu.RUnlock()
	record, exists := r.posts[postID]
	return exists && record.post.Status == domainpost.StatusPublished && record.post.PublishedAt != nil, nil
}
