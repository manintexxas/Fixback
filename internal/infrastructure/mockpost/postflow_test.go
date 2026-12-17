package mockpost

import (
	"context"
	"errors"
	"io"
	"os"
	"testing"

	appPost "FB/internal/application/post"
	domainpost "FB/internal/domain/post"
)

func newTestService(t *testing.T) (*appPost.Service, *MemoryRepository, *MemoryMediaStore) {
	t.Helper()
	repository := NewMemoryRepository()
	mediaStore := NewMemoryMediaStore()
	service, err := appPost.NewService(repository, mediaStore)
	if err != nil {
		t.Fatal(err)
	}
	return service, repository, mediaStore
}

func analyzedInput(authorID, requestID string) domainpost.AnalyzedDraftInput {
	return domainpost.AnalyzedDraftInput{
		AuthorID:        authorID,
		ClientRequestID: requestID,
		TitleDisplay:    "Kerusakan Permukaan Jalan",
		DescDisplay:     "Terlihat kerusakan pada permukaan jalan.",
		CivicCategory:   "ROAD_DAMAGE",
		Identity: domainpost.DuplicateIdentity{
			ObjectClass:     "ROAD",
			ObjectType:      "ROAD_SURFACE",
			EventType:       "DAMAGE",
			ObjectCondition: "DAMAGED",
			Material:        "ASPHALT",
			SceneContext:    "URBAN_ROAD",
			VisualFeatures:  []string{"CRACKED_SURFACE"},
		},
		Media: domainpost.MediaAsset{ContentType: "image/jpeg", Width: 80, Height: 60},
	}
}

func TestMemoryPostFlowAnalyzePreviewPublishFeed(t *testing.T) {
	ctx := context.Background()
	service, _, _ := newTestService(t)

	draft, err := service.CreateAnalyzedDraft(ctx, analyzedInput("user-1", "request-001"), []byte("sanitized-image"), ".jpg")
	if err != nil {
		t.Fatal(err)
	}
	if draft.Status != domainpost.StatusDraft || draft.MediaURL == "" {
		t.Fatalf("draft = %+v, want DRAFT with media URL", draft)
	}

	reader, media, err := service.OpenPostMedia(ctx, "user-1", draft.ID)
	if err != nil {
		t.Fatal(err)
	}
	previewBytes, err := io.ReadAll(reader)
	_ = reader.Close()
	if err != nil {
		t.Fatal(err)
	}
	if string(previewBytes) != "sanitized-image" || media.ContentType != "image/jpeg" {
		t.Fatalf("preview bytes=%q media=%+v", previewBytes, media)
	}

	if _, _, err := service.OpenPostMedia(ctx, "another-user", draft.ID); !errors.Is(err, domainpost.ErrPostNotFound) {
		t.Fatalf("foreign draft media error = %v, want post not found", err)
	}

	published, err := service.Publish(ctx, "user-1", draft.ID)
	if err != nil {
		t.Fatal(err)
	}
	if published.Status != domainpost.StatusPublished || published.PublishedAt == nil {
		t.Fatalf("published post = %+v", published)
	}

	feed, err := service.ListFeed(ctx, 20, 0)
	if err != nil {
		t.Fatal(err)
	}
	if len(feed) != 1 || feed[0].ID != draft.ID {
		t.Fatalf("feed = %+v, want one published post", feed)
	}
	if _, _, err := service.OpenPostMedia(ctx, "another-user", draft.ID); err != nil {
		t.Fatalf("published media should be visible to authenticated users: %v", err)
	}
}

func TestMemoryPostFlowPublishesOnlyLocatedPostsToMap(t *testing.T) {
	ctx := context.Background()
	service, repository, _ := newTestService(t)
	repository.SetAuthorUsernameResolver(func(context.Context, string) (string, error) {
		return "map-author", nil
	})

	input := analyzedInput("user-1", "map-request-001")
	input.Location = &domainpost.PostLocation{
		Latitude: -6.2,
		Longitude: 106.8,
		Label: "Jalan Sudirman",
	}
	draft, err := service.CreateAnalyzedDraft(ctx, input, []byte("map-image"), ".jpg")
	if err != nil {
		t.Fatal(err)
	}

	bounds := domainpost.MapBounds{
		West: 106.7, South: -6.3, East: 106.9, North: -6.1,
	}
	beforePublish, err := service.ListMapPosts(ctx, bounds, "", 100)
	if err != nil {
		t.Fatal(err)
	}
	if len(beforePublish) != 0 {
		t.Fatalf("drafts must not appear on the map: %+v", beforePublish)
	}

	if _, err := service.Publish(ctx, "user-1", draft.ID); err != nil {
		t.Fatal(err)
	}
	items, err := service.ListMapPosts(ctx, bounds, domainpost.ReportStatusCycle, 100)
	if err != nil {
		t.Fatal(err)
	}
	if len(items) != 1 {
		t.Fatalf("map posts = %d, want one published located Post", len(items))
	}
	item := items[0]
	if item.ID != draft.ID || item.Username != "map-author" ||
		item.Location.Latitude != -6.2 ||
		item.Location.Longitude != 106.8 ||
		item.Location.Label != "Jalan Sudirman" {
		t.Fatalf("map post = %+v, want persisted Post location and author", item)
	}

	outside, err := service.ListMapPosts(ctx, domainpost.MapBounds{
		West: 107, South: -6.3, East: 107.1, North: -6.1,
	}, "", 100)
	if err != nil {
		t.Fatal(err)
	}
	if len(outside) != 0 {
		t.Fatalf("out-of-viewport posts = %+v, want none", outside)
	}
}

func TestMemoryPostFlowIdempotencyAndDuplicateGuard(t *testing.T) {
	ctx := context.Background()
	service, _, _ := newTestService(t)

	input := analyzedInput("user-1", "request-001")
	first, err := service.CreateAnalyzedDraft(ctx, input, []byte("same-image"), ".jpg")
	if err != nil {
		t.Fatal(err)
	}
	retry, err := service.CreateAnalyzedDraft(ctx, input, []byte("same-image"), ".jpg")
	if err != nil {
		t.Fatal(err)
	}
	if retry.ID != first.ID {
		t.Fatalf("retry ID = %q, want original %q", retry.ID, first.ID)
	}

	if _, err := service.Publish(ctx, "user-1", first.ID); err != nil {
		t.Fatal(err)
	}
	duplicateInput := analyzedInput("user-1", "request-002")
	_, err = service.CreateAnalyzedDraft(ctx, duplicateInput, []byte("same-image"), ".jpg")
	var duplicate *domainpost.DuplicateActiveReportError
	if !errors.As(err, &duplicate) {
		t.Fatalf("duplicate error = %v, want DuplicateActiveReportError", err)
	}
	if duplicate.PostID != first.ID {
		t.Fatalf("duplicate post ID = %q, want %q", duplicate.PostID, first.ID)
	}

	otherUserInput := analyzedInput("user-2", "request-003")
	if _, err := service.CreateAnalyzedDraft(ctx, otherUserInput, []byte("same-image"), ".jpg"); err != nil {
		t.Fatalf("duplicate guard must be scoped to author: %v", err)
	}
}

func TestDiscardDraftDeletesVolatileMedia(t *testing.T) {
	ctx := context.Background()
	service, _, mediaStore := newTestService(t)
	draft, err := service.CreateAnalyzedDraft(ctx, analyzedInput("user-1", "request-004"), []byte("sanitized-image"), ".jpg")
	if err != nil {
		t.Fatal(err)
	}
	_, media, err := service.OpenPostMedia(ctx, "user-1", draft.ID)
	if err != nil {
		t.Fatal(err)
	}
	if err := service.DiscardDraft(ctx, "user-1", draft.ID); err != nil {
		t.Fatal(err)
	}
	if _, err := mediaStore.Open(ctx, media.StorageKey); !errors.Is(err, os.ErrNotExist) {
		t.Fatalf("media open after discard error = %v, want os.ErrNotExist", err)
	}
	if _, err := service.ListFeed(ctx, 20, 0); err != nil {
		t.Fatal(err)
	}
}

func TestMemoryStoreIsVolatileAndRejectsTraversal(t *testing.T) {
	ctx := context.Background()
	first := NewMemoryMediaStore()
	key, err := first.Save(ctx, []byte("image"), ".png")
	if err != nil {
		t.Fatal(err)
	}
	second := NewMemoryMediaStore()
	if _, err := second.Open(ctx, key); err == nil {
		t.Fatal("a new memory store must not retain media from the previous instance")
	}
	if _, err := first.Open(ctx, "mock/posts/../../secrets"); !errors.Is(err, ErrInvalidMediaKey) {
		t.Fatalf("traversal error = %v", err)
	}
}
