package experience

import (
	"context"
	"testing"
	"time"

	domainExperience "FB/internal/domain/experience"
)

type repositoryStub struct {
	activity domainExperience.ActivityType
	source string
	recipients []string
	earningDay time.Time
	fixtureRunID string
	fixtureOwnerID string
}
func (r *repositoryStub) GrantBatch(_ context.Context, activity domainExperience.ActivityType, source string, recipients []string, _ domainExperience.Policy, day time.Time, runID, ownerID string) ([]domainExperience.RewardResult, error) {
	r.activity, r.source, r.recipients, r.earningDay, r.fixtureRunID, r.fixtureOwnerID = activity, source, recipients, day, runID, ownerID
	return nil, nil
}
func (*repositoryStub) FindSnapshot(context.Context, string) (domainExperience.Snapshot, error) { return domainExperience.Snapshot{Level:1}, nil }
func (*repositoryStub) ListNotifications(context.Context, string, int) ([]domainExperience.Notification, error) { return nil, nil }
func (*repositoryStub) CreateFixtureRun(context.Context, string, string) (string, error) { return "fixture", nil }
func (*repositoryStub) ApplyLevelFixture(context.Context, string, string, int64, int64) error { return nil }
func (*repositoryStub) CleanupFixtureRun(context.Context, string, string) error { return nil }

func TestServiceUsesJakartaDayAndPhotoPolicy(t *testing.T) {
	repo := &repositoryStub{}
	now := time.Date(2026, 12, 16, 17, 30, 0, 0, time.UTC) // 00:30 Jakarta, next day.
	service, err := NewServiceWithClock(repo, func() time.Time { return now })
	if err != nil { t.Fatal(err) }
	_, err = service.AwardPhotoPost(context.Background(), "user", "post-1", true, "", "")
	if err != nil { t.Fatal(err) }
	if repo.activity != domainExperience.ActivityPhotoPost { t.Fatalf("activity = %s", repo.activity) }
	if repo.source != "photo-post:post-1" { t.Fatalf("source = %q", repo.source) }
	want := time.Date(2026, 12, 17, 0, 0, 0, 0, time.FixedZone("WIB", 7*60*60))
	if !repo.earningDay.Equal(want) { t.Fatalf("earning day = %v, want %v", repo.earningDay, want) }
}

func TestServiceRequiresExactlyTwentyUniqueMapContributors(t *testing.T) {
	repo := &repositoryStub{}
	service, err := NewServiceWithClock(repo, time.Now)
	if err != nil { t.Fatal(err) }
	ids := make([]string, 20)
	for i := range ids { ids[i] = string(rune('a'+i)) }
	ids[19] = ids[18]
	_, err = service.AwardMapContributorCompletion(context.Background(), "report", ids, 20, true, "", "")
	if err != domainExperience.ErrInvalidRecipient { t.Fatalf("duplicate contributor error = %v", err) }
	ids[19] = "twentieth"
	_, err = service.AwardMapContributorCompletion(context.Background(), "report", ids, 19, false, "", "")
	if err != domainExperience.ErrReportNotComplete { t.Fatalf("19/20 error = %v", err) }
}

func TestServiceFixturesNamespaceSyntheticSourceKeys(t *testing.T) {
	repo := &repositoryStub{}
	service, err := NewServiceWithClock(repo, time.Now)
	if err != nil { t.Fatal(err) }
	_, err = service.AwardPhotoPost(context.Background(), "user", "post-1", true, "run-id", "owner-id")
	if err != nil { t.Fatal(err) }
	if repo.source != "fixture:run-id:photo-post:post-1" { t.Fatalf("fixture source = %q", repo.source) }
	if repo.fixtureOwnerID != "owner-id" { t.Fatalf("fixture owner = %q", repo.fixtureOwnerID) }
}

func TestServiceSetLevelFixtureSupportsProgressWithoutCrossingLevel(t *testing.T) {
	repo := &repositoryStub{}
	service, err := NewServiceWithClock(repo, time.Now)
	if err != nil { t.Fatal(err) }

	result, err := service.SetLevelFixture(context.Background(), "fixture-run", "owner", 100, 500)
	if err != nil { t.Fatal(err) }
	if result.Level != 100 || result.TotalEXP != 50000 || result.ProgressEXP != 500 ||
		result.RequiredEXP != 1000 || result.NextLevelTotalEXP != 50500 || result.FixtureRunID != "fixture-run" {
		t.Fatalf("fixture result = %+v, want Level 100 / 50,000 EXP / 500 of 1,000 progress", result)
	}

	zeroProgress, err := service.SetLevelFixture(context.Background(), "fixture-run", "owner", 100, 0)
	if err != nil { t.Fatal(err) }
	if zeroProgress.TotalEXP != 49500 || zeroProgress.ProgressEXP != 0 {
		t.Fatalf("default progress result = %+v, want exactly 49,500 EXP and zero progress", zeroProgress)
	}

	if _, err := service.SetLevelFixture(context.Background(), "fixture-run", "owner", 100, 1000); err != domainExperience.ErrInvalidLevel {
		t.Fatalf("progress crossing next level error = %v, want ErrInvalidLevel", err)
	}
	if _, err := service.SetLevelFixture(context.Background(), "fixture-run", "owner", 101, 0); err != domainExperience.ErrInvalidLevel {
		t.Fatalf("Level 101 error = %v, want ErrInvalidLevel", err)
	}
}
