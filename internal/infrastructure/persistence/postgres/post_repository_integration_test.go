package postgres

import (
	"errors"
	"testing"

	domainpost "FB/internal/domain/post"
)

func TestPostRepositoryCreateDraftAndIdempotency(t *testing.T) {
	fixture := newAuthPersistenceIntegrationFixture(t)
	userID, _, _ := fixture.createRegisteredUser(t)

	// Register this cleanup after the fixture cleanup so the post row is
	// removed before the fixture removes its author account.
	t.Cleanup(func() {
		_, err := fixture.pool.Exec(
			fixture.ctx,
			`DELETE FROM public.posts WHERE author_id = $1::uuid`,
			userID,
		)
		if err != nil {
			t.Errorf("delete integration post drafts: %v", err)
		}
	})

	repository := NewPostRepository(fixture.pool)
	body := "Street light is broken"

	first, err := repository.CreateDraft(
		fixture.ctx,
		userID,
		"post-request-001",
		&body,
	)
	if err != nil {
		t.Fatalf("create post draft: %v", err)
	}
	if first.ID == "" || first.AuthorID != userID {
		t.Fatalf("created post identity = %+v", first)
	}
	if first.Status != domainpost.StatusDraft {
		t.Fatalf("created post status = %q, want %q", first.Status, domainpost.StatusDraft)
	}
	if first.Body == nil || *first.Body != body {
		t.Fatalf("created post body = %#v, want %q", first.Body, body)
	}

	retried, err := repository.CreateDraft(
		fixture.ctx,
		userID,
		"post-request-001",
		&body,
	)
	if err != nil {
		t.Fatalf("retry post draft: %v", err)
	}
	if retried.ID != first.ID {
		t.Fatalf("retry created a second post: first=%q retry=%q", first.ID, retried.ID)
	}

	differentBody := "A different post body"
	_, err = repository.CreateDraft(
		fixture.ctx,
		userID,
		"post-request-001",
		&differentBody,
	)
	if !errors.Is(err, domainpost.ErrIdempotencyConflict) {
		t.Fatalf("conflicting retry error = %v, want ErrIdempotencyConflict", err)
	}

	imageOnly, err := repository.CreateDraft(
		fixture.ctx,
		userID,
		"post-request-002",
		nil,
	)
	if err != nil {
		t.Fatalf("create image-only post draft: %v", err)
	}
	if imageOnly.Body != nil {
		t.Fatalf("image-only draft body = %#v, want nil", imageOnly.Body)
	}
}
