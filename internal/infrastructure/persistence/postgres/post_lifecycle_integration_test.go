package postgres

import (
	"errors"
	"strings"
	"testing"

	domainpost "FB/internal/domain/post"
)

func TestPostRepositoryAnalyzedLifecycleDuplicateGuardAndFeed(t *testing.T) {
	fixture := newAuthPersistenceIntegrationFixture(t)
	userID, _, _ := fixture.createRegisteredUser(t)
	otherUserID, _, _ := fixture.createRegisteredUser(t)

	t.Cleanup(func() {
		for _, ownerID := range []string{userID, otherUserID} {
			_, err := fixture.pool.Exec(
				fixture.ctx,
				`DELETE FROM public.posts WHERE author_id = $1::uuid`,
				ownerID,
			)
			if err != nil {
				t.Errorf("delete analyzed post lifecycle fixtures: %v", err)
			}
		}
	})

	repository := NewPostRepository(fixture.pool)
	signature := strings.Repeat("a", 64)
	mediaHash := strings.Repeat("b", 64)

	firstInput := domainpost.AnalyzedDraftInput{
		AuthorID: userID,
		ClientRequestID: "analysis-request-001",
		TitleDisplay: "Damaged road surface",
		DescDisplay: "A damaged section is visible on the road surface.",
		CivicCategory: "ROAD_DAMAGE",
		DuplicateSignature: signature,
		Location: &domainpost.PostLocation{
			Latitude: -6.2,
			Longitude: 106.8,
			Label: "Test Street",
		},
		Media: domainpost.MediaAsset{
			StorageKey: "posts/integration-first.jpg",
			ContentType: "image/jpeg",
			ByteSize: 128,
			SHA256: mediaHash,
			Width: 640,
			Height: 480,
		},
	}

	first, created, err := repository.CreateAnalyzedDraft(fixture.ctx, firstInput)
	if err != nil {
		t.Fatalf("create analyzed draft: %v", err)
	}
	if !created || first.Status != domainpost.StatusDraft {
		t.Fatalf("first draft = %+v created=%v", first, created)
	}

	retried, created, err := repository.CreateAnalyzedDraft(fixture.ctx, firstInput)
	if err != nil {
		t.Fatalf("retry analyzed draft: %v", err)
	}
	if created || retried.ID != first.ID {
		t.Fatalf("idempotent retry = %+v created=%v, want existing %s", retried, created, first.ID)
	}

	published, err := repository.Publish(fixture.ctx, userID, first.ID)
	if err != nil {
		t.Fatalf("publish first analyzed post: %v", err)
	}
	if published.Status != domainpost.StatusPublished || published.PublishedAt == nil {
		t.Fatalf("published post = %+v", published)
	}
	mapPosts, err := repository.ListMapPosts(
		fixture.ctx,
		domainpost.MapBounds{West: 106.7, South: -6.3, East: 106.9, North: -6.1},
		domainpost.ReportStatusCycle,
		100,
	)
	if err != nil {
		t.Fatalf("list map posts: %v", err)
	}
	if len(mapPosts) != 1 || mapPosts[0].ID != first.ID ||
		mapPosts[0].Location.Latitude != -6.2 ||
		mapPosts[0].Location.Longitude != 106.8 ||
		mapPosts[0].Location.Label != "Test Street" {
		t.Fatalf("map posts = %+v, want the first published report and its stored location", mapPosts)
	}

	var publishedNotifications int
	if err := fixture.pool.QueryRow(fixture.ctx, `
SELECT COUNT(*)
FROM public.user_notifications
WHERE recipient_user_id = $1::uuid
  AND event_type = 'POST_PUBLISHED'
  AND resource_id = $2
  AND idempotency_key = $3
`, userID, first.ID, "post-published:"+first.ID).Scan(&publishedNotifications); err != nil {
		t.Fatalf("count post publication notifications: %v", err)
	}
	if publishedNotifications != 1 {
		t.Fatalf("post publication notifications = %d, want 1", publishedNotifications)
	}

	// Publishing an already-published post is idempotent and must not
	// generate a second Activity notification.
	if _, err := repository.Publish(fixture.ctx, userID, first.ID); err != nil {
		t.Fatalf("retry publish first analyzed post: %v", err)
	}
	if err := fixture.pool.QueryRow(fixture.ctx, `
SELECT COUNT(*)
FROM public.user_notifications
WHERE recipient_user_id = $1::uuid
  AND event_type = 'POST_PUBLISHED'
  AND resource_id = $2
`, userID, first.ID).Scan(&publishedNotifications); err != nil {
		t.Fatalf("count publication notification after retry: %v", err)
	}
	if publishedNotifications != 1 {
		t.Fatalf("publication notification count after retry = %d, want 1", publishedNotifications)
	}

	// An identical active issue owned by another user must not block this account.
	otherInput := firstInput
	otherInput.AuthorID = otherUserID
	otherInput.ClientRequestID = "other-user-request-001"
	otherInput.Media.StorageKey = "posts/integration-other-user.jpg"
	otherDraft, created, err := repository.CreateAnalyzedDraft(fixture.ctx, otherInput)
	if err != nil || !created {
		t.Fatalf("other user identical report draft = %+v created=%v err=%v", otherDraft, created, err)
	}
	if _, err := repository.Publish(fixture.ctx, otherUserID, otherDraft.ID); err != nil {
		t.Fatalf("publish other user's identical report: %v", err)
	}

	secondInput := firstInput
	secondInput.ClientRequestID = "analysis-request-002"
	secondInput.Media.StorageKey = "posts/integration-second.jpg"
	_, _, err = repository.CreateAnalyzedDraft(fixture.ctx, secondInput)
	var duplicate *domainpost.DuplicateActiveReportError
	if !errors.As(err, &duplicate) || duplicate.PostID != first.ID {
		t.Fatalf("duplicate create error = %v, want active report %s", err, first.ID)
	}

	// A FIXED report is no longer active and must not prevent a new report.
	_, err = fixture.pool.Exec(
		fixture.ctx,
		`UPDATE public.posts SET report_status = 'FIXED' WHERE id = $1::uuid AND author_id = $2::uuid`,
		first.ID,
		userID,
	)
	if err != nil {
		t.Fatalf("mark first report fixed: %v", err)
	}

	second, created, err := repository.CreateAnalyzedDraft(fixture.ctx, secondInput)
	if err != nil {
		t.Fatalf("create report after prior report was fixed: %v", err)
	}
	if !created || second.ID == first.ID {
		t.Fatalf("second draft = %+v created=%v", second, created)
	}

	secondPublished, err := repository.Publish(fixture.ctx, userID, second.ID)
	if err != nil {
		t.Fatalf("publish second report after first was fixed: %v", err)
	}
	if secondPublished.Status != domainpost.StatusPublished {
		t.Fatalf("second published status = %q", secondPublished.Status)
	}

	feed, err := repository.ListFeed(fixture.ctx, 50, 0)
	if err != nil {
		t.Fatalf("list feed: %v", err)
	}
	foundFirst, foundSecond := false, false
	for _, item := range feed {
		switch item.ID {
		case first.ID:
			foundFirst = item.ReportStatus == domainpost.ReportStatusFixed
		case second.ID:
			foundSecond = item.ReportStatus == domainpost.ReportStatusCycle
		}
	}
	if !foundFirst || !foundSecond {
		t.Fatalf("feed missing expected published posts: first=%v second=%v", foundFirst, foundSecond)
	}

	if _, err := repository.GetPublishedMedia(fixture.ctx, second.ID); err != nil {
		t.Fatalf("get published media metadata: %v", err)
	}
	if _, err := repository.GetPublishedMedia(fixture.ctx, "00000000-0000-4000-8000-000000000001"); !errors.Is(err, domainpost.ErrPostNotFound) {
		t.Fatalf("missing media error = %v, want ErrPostNotFound", err)
	}
}
