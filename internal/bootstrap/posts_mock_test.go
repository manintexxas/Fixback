package bootstrap

import (
	"context"
	"errors"
	"io"
	"os"
	"path/filepath"
	"testing"

	domainpost "FB/internal/domain/post"
	"FB/internal/platform/config"
)

func TestNewPostServiceMockDoesNotUsePostgresOrLocalStorage(t *testing.T) {
	root := filepath.Join(t.TempDir(), "must-not-be-created")
	service, err := NewPostService(
		nil,
		config.StorageConfig{LocalRoot: root},
		config.PostsConfig{
			Mode:         config.PostsModeMock,
			MockScenario: config.PostsMockAccept,
		},
	)
	if err != nil {
		t.Fatalf("NewPostService(mock) error = %v", err)
	}

	if _, err := os.Stat(root); !errors.Is(err, os.ErrNotExist) {
		t.Fatalf("local storage root stat error = %v, want os.ErrNotExist", err)
	}

	input := domainpost.AnalyzedDraftInput{
		AuthorID:        "mock-user-id",
		ClientRequestID: "mock-request-001",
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
		Media: domainpost.MediaAsset{ContentType: "image/jpeg", Width: 120, Height: 90},
	}

	ctx := context.Background()
	draft, err := service.CreateAnalyzedDraft(ctx, input, []byte("sanitized-image"), ".jpg")
	if err != nil {
		t.Fatalf("create in-memory draft: %v", err)
	}
	if draft.Status != domainpost.StatusDraft {
		t.Fatalf("draft status = %q, want %q", draft.Status, domainpost.StatusDraft)
	}

	reader, _, err := service.OpenPostMedia(ctx, input.AuthorID, draft.ID)
	if err != nil {
		t.Fatalf("open in-memory draft media: %v", err)
	}
	media, err := io.ReadAll(reader)
	_ = reader.Close()
	if err != nil {
		t.Fatalf("read in-memory draft media: %v", err)
	}
	if string(media) != "sanitized-image" {
		t.Fatalf("media bytes = %q, want sanitized-image", media)
	}

	published, err := service.Publish(ctx, input.AuthorID, draft.ID)
	if err != nil {
		t.Fatalf("publish in-memory draft: %v", err)
	}
	if published.Status != domainpost.StatusPublished {
		t.Fatalf("published status = %q, want %q", published.Status, domainpost.StatusPublished)
	}

	feed, err := service.ListFeed(ctx, 20, 0)
	if err != nil {
		t.Fatalf("list in-memory feed: %v", err)
	}
	if len(feed) != 1 || feed[0].ID != draft.ID {
		t.Fatalf("feed = %+v, want the single published mock post", feed)
	}
	if _, err := os.Stat(root); !errors.Is(err, os.ErrNotExist) {
		t.Fatalf("local storage root was unexpectedly created: %v", err)
	}
}
