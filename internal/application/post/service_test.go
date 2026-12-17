package post

import (
	"context"
	"errors"
	"strings"
	"testing"
	"time"

	domainpost "FB/internal/domain/post"
)

type postRepositoryStub struct {
	authorID        string
	clientRequestID string
	body            *string
	result          domainpost.Post
	err             error
	calls           int
}

func (r *postRepositoryStub) CreateDraft(
	_ context.Context,
	authorID string,
	clientRequestID string,
	body *string,
) (domainpost.Post, error) {
	r.calls++
	r.authorID = authorID
	r.clientRequestID = clientRequestID
	r.body = body
	if r.err != nil {
		return domainpost.Post{}, r.err
	}
	return r.result, nil
}

func TestCreateDraftNormalizesBodyAndRequestID(t *testing.T) {
	repository := &postRepositoryStub{
		result: domainpost.Post{
			ID:        "post-id",
			Status:    domainpost.StatusDraft,
			CreatedAt: time.Now().UTC(),
		},
	}
	service, err := NewService(repository)
	if err != nil {
		t.Fatalf("NewService() error = %v", err)
	}

	body := "  A report from the neighborhood  "
	_, err = service.CreateDraft(context.Background(), "user-id", "  request-123  ", body)
	if err != nil {
		t.Fatalf("CreateDraft() error = %v", err)
	}

	if repository.calls != 1 {
		t.Fatalf("repository calls = %d, want 1", repository.calls)
	}
	if repository.clientRequestID != "request-123" {
		t.Fatalf("client request ID = %q", repository.clientRequestID)
	}
	if repository.body == nil || *repository.body != "A report from the neighborhood" {
		t.Fatalf("normalized body = %#v", repository.body)
	}
}

func TestCreateDraftRejectsLongBody(t *testing.T) {
	repository := &postRepositoryStub{}
	service, _ := NewService(repository)
	body := strings.Repeat("x", domainpost.MaximumBodyRunes+1)

	_, err := service.CreateDraft(context.Background(), "user-id", "request-123", body)
	if !errors.Is(err, domainpost.ErrBodyTooLong) {
		t.Fatalf("error = %v, want ErrBodyTooLong", err)
	}
	if repository.calls != 0 {
		t.Fatalf("repository calls = %d, want 0", repository.calls)
	}
}

func TestCreateDraftRejectsInvalidIdempotencyKey(t *testing.T) {
	repository := &postRepositoryStub{}
	service, _ := NewService(repository)

	_, err := service.CreateDraft(context.Background(), "user-id", "bad key", "")
	if !errors.Is(err, domainpost.ErrInvalidRequestID) {
		t.Fatalf("error = %v, want ErrInvalidRequestID", err)
	}
}
