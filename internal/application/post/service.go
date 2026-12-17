package post

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"strings"
	"unicode/utf8"

	domainpost "FB/internal/domain/post"
)

type Repository interface {
	CreateDraft(ctx context.Context, authorID, clientRequestID string, body *string) (domainpost.Post, error)
}

type analyzedPostRepository interface {
	IsPublished(ctx context.Context, postID string) (bool, error)
	CreateAnalyzedDraft(ctx context.Context, input domainpost.AnalyzedDraftInput) (domainpost.Post, bool, error)
	Publish(ctx context.Context, authorID, postID string) (domainpost.Post, error)
	ListFeed(ctx context.Context, limit, offset int) ([]domainpost.FeedPost, error)
	GetPublishedMedia(ctx context.Context, postID string) (domainpost.MediaAsset, error)
	GetAccessibleMedia(ctx context.Context, authorID, postID string) (domainpost.MediaAsset, error)
	DeleteDraft(ctx context.Context, authorID, postID string) (domainpost.MediaAsset, error)
}

type mapPostRepository interface {
	ListMapPosts(ctx context.Context, bounds domainpost.MapBounds, status domainpost.ReportStatus, limit int) ([]domainpost.MapPost, error)
}

type MediaStore interface {
	Save(ctx context.Context, content []byte, extension string) (string, error)
	Open(ctx context.Context, key string) (io.ReadCloser, error)
	Delete(ctx context.Context, key string) error
}

type Service struct {
	repository Repository
	lifecycle analyzedPostRepository
	mapPosts mapPostRepository
	mediaStore MediaStore
}

func NewService(repository Repository, stores ...MediaStore) (*Service, error) {
	if repository == nil { return nil, errors.New("post repository is required") }
	if len(stores) > 1 { return nil, errors.New("only one post media store may be configured") }
	service := &Service{repository: repository}
	if lifecycle, ok := repository.(analyzedPostRepository); ok { service.lifecycle = lifecycle }
	if mapPosts, ok := repository.(mapPostRepository); ok { service.mapPosts = mapPosts }
	if len(stores) == 1 { service.mediaStore = stores[0] }
	return service, nil
}

func (s *Service) CreateDraft(ctx context.Context, authorID, clientRequestID, body string) (domainpost.Post, error) {
	if strings.TrimSpace(authorID) == "" { return domainpost.Post{}, domainpost.ErrInvalidBody }
	requestID, err := domainpost.NormalizeClientRequestID(clientRequestID)
	if err != nil { return domainpost.Post{}, err }
	normalizedBody, err := domainpost.NormalizeBody(body)
	if err != nil { return domainpost.Post{}, err }
	return s.repository.CreateDraft(ctx, authorID, requestID, normalizedBody)
}

func (s *Service) CreateAnalyzedDraft(
	ctx context.Context,
	input domainpost.AnalyzedDraftInput,
	sanitizedBytes []byte,
	extension string,
) (domainpost.Post, error) {
	if s.lifecycle == nil || s.mediaStore == nil {
		return domainpost.Post{}, errors.New("analyzed post lifecycle is not configured")
	}
	if strings.TrimSpace(input.AuthorID) == "" {
		return domainpost.Post{}, domainpost.ErrInvalidAnalyzedContent
	}
	requestID, err := domainpost.NormalizeClientRequestID(input.ClientRequestID)
	if err != nil { return domainpost.Post{}, err }
	if input.Body != nil {
		normalized, normalizeErr := domainpost.NormalizeBody(*input.Body)
		if normalizeErr != nil { return domainpost.Post{}, normalizeErr }
		input.Body = normalized
	}
	if !utf8.ValidString(input.TitleDisplay) || !utf8.ValidString(input.DescDisplay) ||
		utf8.RuneCountInString(input.TitleDisplay) < 1 || utf8.RuneCountInString(input.TitleDisplay) > 100 ||
		utf8.RuneCountInString(input.DescDisplay) < 1 || utf8.RuneCountInString(input.DescDisplay) > 500 ||
		strings.TrimSpace(input.TitleDisplay) == "" || strings.TrimSpace(input.DescDisplay) == "" ||
		strings.TrimSpace(input.CivicCategory) == "" || len(sanitizedBytes) == 0 {
		return domainpost.Post{}, domainpost.ErrInvalidAnalyzedContent
	}
	if input.Location != nil {
		location := *input.Location
		location.Label = strings.TrimSpace(location.Label)
		if err := location.Validate(); err != nil {
			return domainpost.Post{}, err
		}
		input.Location = &location
	}
	input.ClientRequestID = requestID

	sum := sha256.Sum256(sanitizedBytes)
	sanitizedHash := hex.EncodeToString(sum[:])
	if input.Media.SHA256 != "" && !strings.EqualFold(input.Media.SHA256, sanitizedHash) {
		return domainpost.Post{}, domainpost.ErrInvalidAnalyzedContent
	}
	input.Media.SHA256 = sanitizedHash
	input.Identity.SanitizedSHA256 = sanitizedHash
	input.Identity.CivicCategory = input.CivicCategory
	input.DuplicateSignature, err = domainpost.BuildDuplicateSignature(input.Identity)
	if err != nil { return domainpost.Post{}, err }
	input.Media.ByteSize = int64(len(sanitizedBytes))

	storageKey, err := s.mediaStore.Save(ctx, sanitizedBytes, extension)
	if err != nil { return domainpost.Post{}, fmt.Errorf("store sanitized post media: %w", err) }
	input.Media.StorageKey = storageKey

	post, created, err := s.lifecycle.CreateAnalyzedDraft(ctx, input)
	if err != nil || !created {
		_ = s.mediaStore.Delete(context.WithoutCancel(ctx), storageKey)
		if err != nil { return domainpost.Post{}, err }
	}
	post.MediaURL = "/v1/posts/" + post.ID + "/media"
	return post, nil
}

func (s *Service) Publish(ctx context.Context, authorID, postID string) (domainpost.Post, error) {
	if s.lifecycle == nil { return domainpost.Post{}, errors.New("post lifecycle is not configured") }
	return s.lifecycle.Publish(ctx, authorID, postID)
}
func (s *Service) ListFeed(ctx context.Context, limit, offset int) ([]domainpost.FeedPost, error) {
	if s.lifecycle == nil { return nil, errors.New("post lifecycle is not configured") }
	if limit < 1 || limit > 50 { limit = 20 }
	if offset < 0 { offset = 0 }
	return s.lifecycle.ListFeed(ctx, limit, offset)
}
func (s *Service) IsPublished(ctx context.Context, postID string) (bool, error) {
	if s.lifecycle == nil {
		return false, errors.New("post lifecycle is not configured")
	}
	return s.lifecycle.IsPublished(ctx, postID)
}

func (s *Service) ListMapPosts(ctx context.Context, bounds domainpost.MapBounds, status domainpost.ReportStatus, limit int) ([]domainpost.MapPost, error) {
	if s.mapPosts == nil {
		return nil, errors.New("post map reader is not configured")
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
	return s.mapPosts.ListMapPosts(ctx, bounds, status, limit)
}

func (s *Service) OpenPostMedia(ctx context.Context, authorID, postID string) (io.ReadCloser, domainpost.MediaAsset, error) {
	if s.lifecycle == nil || s.mediaStore == nil {
		return nil, domainpost.MediaAsset{}, errors.New("post media is not configured")
	}
	media, err := s.lifecycle.GetAccessibleMedia(ctx, authorID, postID)
	if err != nil {
		return nil, domainpost.MediaAsset{}, err
	}
	reader, err := s.mediaStore.Open(ctx, media.StorageKey)
	if err != nil {
		return nil, domainpost.MediaAsset{}, fmt.Errorf("open post media: %w", err)
	}
	return reader, media, nil
}

func (s *Service) DiscardDraft(ctx context.Context, authorID, postID string) error {
	if s.lifecycle == nil || s.mediaStore == nil { return errors.New("post lifecycle is not configured") }
	media, err := s.lifecycle.DeleteDraft(ctx, authorID, postID)
	if err != nil { return err }
	if media.StorageKey == "" { return nil }
	if err := s.mediaStore.Delete(ctx, media.StorageKey); err != nil {
		return fmt.Errorf("remove discarded post media: %w", err)
	}
	return nil
}
