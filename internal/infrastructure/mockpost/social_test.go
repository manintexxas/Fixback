package mockpost

import (
	"context"
	"testing"
)

func TestMemorySocialRepositoryStoresIndependentPerUserActions(t *testing.T) {
	ctx := context.Background()
	repository := NewMemorySocialRepository()

	first, err := repository.SetLike(ctx, "user-a", "post-a", true)
	if err != nil || !first.Liked || first.LikeCount != 1 {
		t.Fatalf("first like = %+v, %v", first, err)
	}
	second, err := repository.SetLike(ctx, "user-b", "post-a", true)
	if err != nil || !second.Liked || second.LikeCount != 2 {
		t.Fatalf("second like = %+v, %v", second, err)
	}
	removed, err := repository.SetLike(ctx, "user-a", "post-a", false)
	if err != nil || removed.Liked || removed.LikeCount != 1 {
		t.Fatalf("unlike = %+v, %v", removed, err)
	}

	if _, err := repository.AddComment(ctx, "user-a", "post-a", "comment"); err != nil {
		t.Fatalf("AddComment() error = %v", err)
	}
	if _, err := repository.RecordShare(ctx, "user-a", "post-a"); err != nil {
		t.Fatalf("RecordShare() error = %v", err)
	}
	state, err := repository.GetInteractions(ctx, "user-b", "post-a")
	if err != nil || state.LikeCount != 1 || state.CommentCount != 1 || state.ShareCount != 1 {
		t.Fatalf("interaction snapshot = %+v, %v", state, err)
	}

	freshProcessState := NewMemorySocialRepository()
	resetState, err := freshProcessState.GetInteractions(ctx, "user-b", "post-a")
	if err != nil || resetState.LikeCount != 0 || resetState.CommentCount != 0 || resetState.ShareCount != 0 {
		t.Fatalf("fresh in-memory repository retained state: %+v, %v", resetState, err)
	}
}
