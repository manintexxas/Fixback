package social

import (
	"context"
	"errors"
	"strings"

	domainsocial "FB/internal/domain/social"
)

type Repository interface {
	GetInteractions(context.Context, string, string) (domainsocial.Interactions, error)
	SetLike(context.Context, string, string, bool) (domainsocial.Interactions, error)
	ListComments(context.Context, string) ([]domainsocial.Comment, error)
	AddComment(context.Context, string, string, string) (domainsocial.Comment, error)
	RecordShare(context.Context, string, string) (domainsocial.Interactions, error)
	GetConnection(context.Context, string, string) (domainsocial.ConnectionState, error)
	SetConnection(context.Context, string, string, bool) (domainsocial.ConnectionState, error)
}

type PublishedPostReader interface {
	IsPublished(context.Context, string) (bool, error)
}

type PublicProfileReader interface {
	FindPublicProfile(context.Context, string, string) (domainsocial.PublicProfile, bool, error)
}

type Service struct {
	repository Repository
	posts      PublishedPostReader
	profiles   PublicProfileReader
}

func NewService(repository Repository, posts PublishedPostReader, profiles PublicProfileReader) (*Service, error) {
	if repository == nil {
		return nil, errors.New("social repository is required")
	}
	if posts == nil {
		return nil, errors.New("published post reader is required")
	}
	if profiles == nil {
		return nil, errors.New("public profile reader is required")
	}
	return &Service{repository: repository, posts: posts, profiles: profiles}, nil
}

func (s *Service) Interactions(ctx context.Context, userID, postID string) (domainsocial.Interactions, error) {
	postID, err := s.validatePost(ctx, userID, postID)
	if err != nil { return domainsocial.Interactions{}, err }
	return s.repository.GetInteractions(ctx, userID, postID)
}

func (s *Service) SetLike(ctx context.Context, userID, postID string, liked bool) (domainsocial.Interactions, error) {
	postID, err := s.validatePost(ctx, userID, postID)
	if err != nil { return domainsocial.Interactions{}, err }
	return s.repository.SetLike(ctx, userID, postID, liked)
}

func (s *Service) Comments(ctx context.Context, userID, postID string) ([]domainsocial.Comment, error) {
	postID, err := s.validatePost(ctx, userID, postID)
	if err != nil { return nil, err }
	return s.repository.ListComments(ctx, postID)
}

func (s *Service) AddComment(ctx context.Context, userID, postID, message string) (domainsocial.Comment, error) {
	postID, err := s.validatePost(ctx, userID, postID)
	if err != nil { return domainsocial.Comment{}, err }
	if strings.TrimSpace(userID) == "" { return domainsocial.Comment{}, domainsocial.ErrInvalidComment }
	normalized, err := domainsocial.NormalizeComment(message)
	if err != nil { return domainsocial.Comment{}, err }
	return s.repository.AddComment(ctx, userID, postID, normalized)
}

func (s *Service) Share(ctx context.Context, userID, postID string) (domainsocial.Interactions, error) {
	postID, err := s.validatePost(ctx, userID, postID)
	if err != nil { return domainsocial.Interactions{}, err }
	return s.repository.RecordShare(ctx, userID, postID)
}

func (s *Service) Profile(ctx context.Context, viewerID, username string) (domainsocial.PublicProfile, error) {
	if strings.TrimSpace(viewerID) == "" { return domainsocial.PublicProfile{}, domainsocial.ErrInvalidUsername }
	normalized, err := domainsocial.NormalizeUsername(username)
	if err != nil { return domainsocial.PublicProfile{}, err }
	profile, isSelf, err := s.profiles.FindPublicProfile(ctx, viewerID, normalized)
	if err != nil { return domainsocial.PublicProfile{}, err }
	if isSelf {
		profile.ConnectionState = domainsocial.ConnectionSelf
		return profile, nil
	}
	profile.ConnectionState, err = s.repository.GetConnection(ctx, viewerID, normalized)
	if err != nil { return domainsocial.PublicProfile{}, err }
	return profile, nil
}

func (s *Service) SetConnection(ctx context.Context, viewerID, username string, connected bool) (domainsocial.ConnectionState, error) {
	if strings.TrimSpace(viewerID) == "" { return domainsocial.ConnectionNone, domainsocial.ErrInvalidUsername }
	normalized, err := domainsocial.NormalizeUsername(username)
	if err != nil { return domainsocial.ConnectionNone, err }
	_, isSelf, err := s.profiles.FindPublicProfile(ctx, viewerID, normalized)
	if err != nil { return domainsocial.ConnectionNone, err }
	if isSelf { return domainsocial.ConnectionSelf, nil }
	return s.repository.SetConnection(ctx, viewerID, normalized, connected)
}

func (s *Service) validatePost(ctx context.Context, userID, postID string) (string, error) {
	if strings.TrimSpace(userID) == "" { return "", domainsocial.ErrInvalidPostID }
	normalized, err := domainsocial.NormalizePostID(postID)
	if err != nil { return "", err }
	exists, err := s.posts.IsPublished(ctx, normalized)
	if err != nil { return "", err }
	if !exists { return "", domainsocial.ErrPostNotFound }
	return normalized, nil
}
