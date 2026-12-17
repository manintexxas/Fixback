package social

import (
	"context"
	"errors"
	"testing"

	domainsocial "FB/internal/domain/social"
	"FB/internal/infrastructure/mockpost"
)

type publishedPostStub bool

func (p publishedPostStub) IsPublished(context.Context, string) (bool, error) {
	return bool(p), nil
}

type publicProfileStub struct {
	username string
	self     bool
}

func (p publicProfileStub) FindPublicProfile(_ context.Context, _ string, username string) (domainsocial.PublicProfile, bool, error) {
	if username != p.username {
		return domainsocial.PublicProfile{}, false, domainsocial.ErrProfileNotFound
	}
	return domainsocial.PublicProfile{Username: username}, p.self, nil
}

func TestServiceSocialActionsUsePublishedPostsAndVolatileRepository(t *testing.T) {
	ctx := context.Background()
	repository := mockpost.NewMemorySocialRepository()
	service, err := NewService(repository, publishedPostStub(true), publicProfileStub{username: "maya"})
	if err != nil {
		t.Fatalf("NewService() error = %v", err)
	}

	liked, err := service.SetLike(ctx, "actor-id", "post-123", true)
	if err != nil {
		t.Fatalf("SetLike() error = %v", err)
	}
	if !liked.Liked || liked.LikeCount != 1 {
		t.Fatalf("SetLike() = %+v, want liked with count 1", liked)
	}

	comment, err := service.AddComment(ctx, "actor-id", "post-123", "  Perlu segera diperiksa.  ")
	if err != nil {
		t.Fatalf("AddComment() error = %v", err)
	}
	if comment.Message != "Perlu segera diperiksa." {
		t.Fatalf("comment message = %q", comment.Message)
	}

	shared, err := service.Share(ctx, "actor-id", "post-123")
	if err != nil {
		t.Fatalf("Share() error = %v", err)
	}
	if shared.ShareCount != 1 || shared.CommentCount != 1 || shared.LikeCount != 1 {
		t.Fatalf("updated interactions = %+v", shared)
	}

	comments, err := service.Comments(ctx, "actor-id", "post-123")
	if err != nil || len(comments) != 1 {
		t.Fatalf("Comments() = %d items, %v", len(comments), err)
	}
}

func TestServiceRejectsUnpublishedPosts(t *testing.T) {
	service, err := NewService(
		mockpost.NewMemorySocialRepository(),
		publishedPostStub(false),
		publicProfileStub{username: "maya"},
	)
	if err != nil {
		t.Fatalf("NewService() error = %v", err)
	}
	_, err = service.SetLike(context.Background(), "actor-id", "post-123", true)
	if !errors.Is(err, domainsocial.ErrPostNotFound) {
		t.Fatalf("SetLike() error = %v, want ErrPostNotFound", err)
	}
}

func TestServiceProfileAndConnectionStates(t *testing.T) {
	ctx := context.Background()
	repository := mockpost.NewMemorySocialRepository()
	service, err := NewService(repository, publishedPostStub(true), publicProfileStub{username: "maya"})
	if err != nil {
		t.Fatalf("NewService() error = %v", err)
	}

	state, err := service.SetConnection(ctx, "viewer-id", "Maya", true)
	if err != nil || state != domainsocial.ConnectionOutgoingPending {
		t.Fatalf("SetConnection() = %q, %v", state, err)
	}
	profile, err := service.Profile(ctx, "viewer-id", "maya")
	if err != nil {
		t.Fatalf("Profile() error = %v", err)
	}
	if profile.ConnectionState != domainsocial.ConnectionOutgoingPending {
		t.Fatalf("profile connection state = %q", profile.ConnectionState)
	}

	selfService, err := NewService(repository, publishedPostStub(true), publicProfileStub{username: "maya", self: true})
	if err != nil {
		t.Fatalf("NewService(self) error = %v", err)
	}
	selfProfile, err := selfService.Profile(ctx, "viewer-id", "maya")
	if err != nil || selfProfile.ConnectionState != domainsocial.ConnectionSelf {
		t.Fatalf("self profile state = %q, %v", selfProfile.ConnectionState, err)
	}
}
