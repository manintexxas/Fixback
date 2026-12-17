package postgres

import (
	"context"
	"testing"
	"time"

	appExperience "FB/internal/application/experience"
	domainExperience "FB/internal/domain/experience"
)

func TestExperienceRewardsPostgreSQLE2E(t *testing.T) {
	fixture := newAuthPersistenceIntegrationFixture(t)
	ctx := fixture.ctx

	userIDs := make([]string, 20)
	for i := range userIDs {
		userID, _, _ := fixture.createRegisteredUser(t)
		userIDs[i] = userID
	}

	now := time.Date(2026, 12, 17, 10, 0, 0, 0, time.FixedZone("WIB", 7*60*60))
	service, err := appExperience.NewServiceWithClock(
		NewExperienceRepository(fixture.pool),
		func() time.Time { return now },
	)
	if err != nil {
		t.Fatalf("create EXP service: %v", err)
	}

	ownerID := userIDs[0]
	runID, err := service.CreateFixtureRun(ctx, ownerID, "PHOTO_POST")
	if err != nil {
		t.Fatalf("create photo fixture run: %v", err)
	}

	// Invalid Photo Posts do not consume quota.
	invalid, err := service.AwardPhotoPost(ctx, ownerID, "invalid-photo", false, runID, ownerID)
	if err != nil {
		t.Fatalf("award invalid photo post: %v", err)
	}
	if len(invalid) != 1 || invalid[0].Status != domainExperience.RewardStatusNotEligible {
		t.Fatalf("invalid photo result = %+v", invalid)
	}

	for index, postID := range []string{"photo-1", "photo-2", "photo-3"} {
		results, err := service.AwardPhotoPost(ctx, ownerID, postID, true, runID, ownerID)
		if err != nil {
			t.Fatalf("award %s: %v", postID, err)
		}
		if len(results) != 1 {
			t.Fatalf("%s results = %d, want 1", postID, len(results))
		}
		if index < 2 && (results[0].Status != domainExperience.RewardStatusGranted || results[0].RewardEXP != 5) {
			t.Fatalf("%s result = %+v, want +5 GRANTED", postID, results[0])
		}
		if index == 2 && (results[0].Status != domainExperience.RewardStatusDailyCap || results[0].RewardEXP != 0) {
			t.Fatalf("%s result = %+v, want DAILY_CAP_REACHED", postID, results[0])
		}
	}

	replayed, err := service.AwardPhotoPost(ctx, ownerID, "photo-1", true, runID, ownerID)
	if err != nil {
		t.Fatalf("replay photo event: %v", err)
	}
	if !replayed[0].Duplicate || replayed[0].RewardEXP != 5 {
		t.Fatalf("replayed photo = %+v, want duplicate original reward", replayed[0])
	}

	connectRunID, err := service.CreateFixtureRun(ctx, ownerID, "CONNECT_POINT")
	if err != nil {
		t.Fatalf("create Connect Point fixture run: %v", err)
	}

	// Connect Point rewards both parties; the same canonical user pair is
	// idempotent even if a client retries or reconstructs the connection.
	for i, otherID := range userIDs[1:5] {
		results, err := service.AwardConnectPoint(ctx, ownerID, otherID, true, connectRunID, ownerID)
		if err != nil {
			t.Fatalf("award connection %d: %v", i+1, err)
		}
		if len(results) != 2 {
			t.Fatalf("connection results = %d, want 2", len(results))
		}
		ownerResult := resultForUser(t, results, ownerID)
		if i < 3 && (ownerResult.Status != domainExperience.RewardStatusGranted || ownerResult.RewardEXP != 2) {
			t.Fatalf("connection %d owner result = %+v, want +2", i+1, ownerResult)
		}
		if i == 3 && (ownerResult.Status != domainExperience.RewardStatusDailyCap || ownerResult.RewardEXP != 0) {
			t.Fatalf("connection %d owner result = %+v, want cap", i+1, ownerResult)
		}
	}
	duplicateConnection, err := service.AwardConnectPoint(ctx, ownerID, userIDs[1], true, connectRunID, ownerID)
	if err != nil {
		t.Fatalf("replay connection: %v", err)
	}
	for _, result := range duplicateConnection {
		if !result.Duplicate {
			t.Fatalf("connection retry was not duplicate: %+v", result)
		}
	}

	mapRunID, err := service.CreateFixtureRun(ctx, ownerID, "MAP_CONTRIBUTOR")
	if err != nil {
		t.Fatalf("create Map Contributor fixture run: %v", err)
	}
	if _, err := service.AwardMapContributorCompletion(
		ctx, "report-before-20", userIDs, 19, false, mapRunID, ownerID,
	); err != domainExperience.ErrReportNotComplete {
		t.Fatalf("19/20 error = %v, want ErrReportNotComplete", err)
	}

	mapRewards, err := service.AwardMapContributorCompletion(
		ctx, "report-complete", userIDs, 20, true, mapRunID, ownerID,
	)
	if err != nil {
		t.Fatalf("award completed 20/20 Map Contributor report: %v", err)
	}
	if len(mapRewards) != 20 {
		t.Fatalf("Map Contributor reward count = %d, want 20", len(mapRewards))
	}
	for _, result := range mapRewards {
		if result.Status != domainExperience.RewardStatusGranted || result.RewardEXP != 8 {
			t.Fatalf("Map Contributor result = %+v, want +8 GRANTED", result)
		}
	}

	mapReplay, err := service.AwardMapContributorCompletion(
		ctx, "report-complete", userIDs, 20, true, mapRunID, ownerID,
	)
	if err != nil {
		t.Fatalf("replay Map Contributor report: %v", err)
	}
	for _, result := range mapReplay {
		if !result.Duplicate || result.RewardEXP != 8 {
			t.Fatalf("Map Contributor replay = %+v, want duplicate +8", result)
		}
	}

	// One report per account per day. A second completed report is recorded
	// as capped and never pays on replay.
	secondMapRewards, err := service.AwardMapContributorCompletion(
		ctx, "report-second", userIDs, 20, true, mapRunID, ownerID,
	)
	if err != nil {
		t.Fatalf("process second completed report: %v", err)
	}
	for _, result := range secondMapRewards {
		if result.Status != domainExperience.RewardStatusDailyCap || result.RewardEXP != 0 {
			t.Fatalf("second report result = %+v, want cap", result)
		}
	}

	ownerSnapshot, err := service.FindSnapshot(ctx, ownerID)
	if err != nil {
		t.Fatalf("read owner EXP snapshot: %v", err)
	}
	if ownerSnapshot.Level != 2 {
		// Owner: +10 Photo Post, +6 Connect Point and +8 Map = 24 EXP.
		t.Fatalf("owner Level = %d, want Level 2 at 24 total EXP", ownerSnapshot.Level)
	}
	if ownerSnapshot.RecentReward == nil || ownerSnapshot.RecentReward.RewardEXP != 8 {
		t.Fatalf("recent reward = %+v, want +8 EXP", ownerSnapshot.RecentReward)
	}

	notifications, err := service.ListNotifications(ctx, ownerID, 50)
	if err != nil {
		t.Fatalf("list owner EXP notifications: %v", err)
	}
	if len(notifications) != 6 {
		// Two photos, three successful connections, and one map completion.
		t.Fatalf("owner notification count = %d, want 6", len(notifications))
	}

	var unifiedEXPNotifications int
	if err := fixture.pool.QueryRow(ctx, `
SELECT COUNT(*)
FROM public.user_notifications
WHERE recipient_user_id = $1::uuid
  AND event_type = 'EXP_REWARDED'
`, ownerID).Scan(&unifiedEXPNotifications); err != nil {
		t.Fatalf("count unified EXP Activity notifications: %v", err)
	}
	if unifiedEXPNotifications != 6 {
		t.Fatalf("unified EXP Activity notifications = %d, want 6", unifiedEXPNotifications)
	}

	// The daily bucket rolls at midnight Asia/Jakarta, but lifetime EXP remains.
	now = now.Add(24 * time.Hour)
	nextDay, err := service.AwardPhotoPost(ctx, ownerID, "next-day-photo", true, runID, ownerID)
	if err != nil {
		t.Fatalf("award next-day photo: %v", err)
	}
	if nextDay[0].Status != domainExperience.RewardStatusGranted || nextDay[0].RewardEXP != 5 {
		t.Fatalf("next-day reward = %+v, want +5 after reset", nextDay[0])
	}

	// A non-fixture reward survives fixture cleanup.
	persistent, err := service.AwardPhotoPost(ctx, ownerID, "real-photo", true, "", "")
	if err != nil {
		t.Fatalf("create non-fixture reward: %v", err)
	}
	if persistent[0].RewardEXP != 5 {
		t.Fatalf("non-fixture reward = %+v, want +5", persistent[0])
	}

	if err := service.CleanupFixtureRun(ctx, runID, ownerID); err != nil {
		t.Fatalf("clean photo fixture run: %v", err)
	}
	if err := service.CleanupFixtureRun(ctx, mapRunID, ownerID); err != nil {
		t.Fatalf("clean map fixture run: %v", err)
	}
	if err := service.CleanupFixtureRun(ctx, connectRunID, ownerID); err != nil {
		t.Fatalf("clean Connect Point fixture run: %v", err)
	}

	afterCleanup, err := service.FindSnapshot(ctx, ownerID)
	if err != nil {
		t.Fatalf("read snapshot after fixture cleanup: %v", err)
	}
	if afterCleanup.Level != 1 {
		t.Fatalf("Level after fixture cleanup = %d, want Level 1 with only +5 real EXP", afterCleanup.Level)
	}
	if afterCleanup.RecentReward == nil || afterCleanup.RecentReward.RewardEXP != 5 {
		t.Fatalf("recent reward after cleanup = %+v, want real +5", afterCleanup.RecentReward)
	}

	var remainingFixtureRows int
	if err := fixture.pool.QueryRow(ctx, `
SELECT COUNT(*)
FROM public.user_experience_rewards
WHERE fixture_run_id IN ($1::uuid, $2::uuid, $3::uuid)
`, runID, mapRunID, connectRunID).Scan(&remainingFixtureRows); err != nil {
		t.Fatalf("count remaining fixture rewards: %v", err)
	}
	if remainingFixtureRows != 0 {
		t.Fatalf("remaining fixture reward rows = %d, want 0", remainingFixtureRows)
	}

	// Ensure no EXP rows can be generated for the explicitly excluded social
	// interactions.
	for _, activity := range []string{"LIKE", "COMMENT", "SHARE"} {
		if _, err := domainExperience.PolicyFor(domainExperience.ActivityType(activity)); err != domainExperience.ErrUnsupportedActivity {
			t.Fatalf("social activity %s policy error = %v", activity, err)
		}
	}
}

func resultForUser(t *testing.T, results []domainExperience.RewardResult, userID string) domainExperience.RewardResult {
	t.Helper()
	for _, result := range results {
		if result.UserID == userID {
			return result
		}
	}
	t.Fatalf("missing reward result for user %s: %+v", userID, results)
	return domainExperience.RewardResult{}
}

func TestExperienceLevelFixtureOverridesAndCleansUpWithoutTouchingRewards(t *testing.T) {
	fixture := newAuthPersistenceIntegrationFixture(t)
	userID, _, _ := fixture.createRegisteredUser(t)
	service, err := appExperience.NewService(NewExperienceRepository(fixture.pool))
	if err != nil { t.Fatal(err) }
	if _, err := service.AwardPhotoPost(fixture.ctx, userID, "real-before-fixture", true, "", ""); err != nil {
		t.Fatalf("create real reward: %v", err)
	}
	runID, err := service.CreateFixtureRun(fixture.ctx, userID, "SET_LEVEL")
	if err != nil { t.Fatalf("create Level fixture run: %v", err) }
	result, err := service.SetLevelFixture(fixture.ctx, runID, userID, 100, 500)
	if err != nil { t.Fatalf("set Level fixture: %v", err) }
	if result.Level != 100 || result.TotalEXP != 50000 || result.ProgressEXP != 500 {
		t.Fatalf("fixture result = %+v, want Level 100 with 500 progress EXP", result)
	}
	snapshot, err := service.FindSnapshot(fixture.ctx, userID)
	if err != nil { t.Fatal(err) }
	if snapshot.Level != 100 || snapshot.TotalEXP != 50000 || snapshot.ProgressEXP != 500 ||
		snapshot.RequiredEXP != 1000 || snapshot.NextLevelTotalEXP != 50500 || snapshot.RecentReward != nil {
		t.Fatalf("fixture snapshot = %+v", snapshot)
	}
	if err := service.CleanupFixtureRun(fixture.ctx, runID, userID); err != nil { t.Fatal(err) }
	after, err := service.FindSnapshot(fixture.ctx, userID)
	if err != nil { t.Fatal(err) }
	if after.Level != 1 || after.TotalEXP != 5 || after.RecentReward == nil || after.RecentReward.RewardEXP != 5 {
		t.Fatalf("snapshot after fixture cleanup = %+v, want original +5 real EXP", after)
	}
}

func TestExperienceRepositoryFixtureCleanupIsOwnerScoped(t *testing.T) {
	fixture := newAuthPersistenceIntegrationFixture(t)
	ownerID, _, _ := fixture.createRegisteredUser(t)
	otherID, _, _ := fixture.createRegisteredUser(t)

	service, err := appExperience.NewService(NewExperienceRepository(fixture.pool))
	if err != nil { t.Fatal(err) }
	runID, err := service.CreateFixtureRun(fixture.ctx, ownerID, "PHOTO_POST")
	if err != nil { t.Fatal(err) }

	err = service.CleanupFixtureRun(fixture.ctx, runID, otherID)
	if err != domainExperience.ErrFixtureRunNotFound {
		t.Fatalf("non-owner cleanup error = %v, want ErrFixtureRunNotFound", err)
	}

	if err := service.CleanupFixtureRun(fixture.ctx, runID, ownerID); err != nil {
		t.Fatalf("owner cleanup: %v", err)
	}
}

func TestExperienceRepositoryConcurrentSameEventGrantsOnce(t *testing.T) {
	fixture := newAuthPersistenceIntegrationFixture(t)
	userID, _, _ := fixture.createRegisteredUser(t)

	service, err := appExperience.NewService(NewExperienceRepository(fixture.pool))
	if err != nil { t.Fatal(err) }

	const attempts = 12
	start := make(chan struct{})
	errs := make(chan error, attempts)
	results := make(chan []domainExperience.RewardResult, attempts)
	for i := 0; i < attempts; i++ {
		go func() {
			<-start
			reward, awardErr := service.AwardPhotoPost(context.Background(), userID, "one-photo", true, "", "")
			if awardErr != nil { errs <- awardErr; return }
			results <- reward
		}()
	}
	close(start)

	granted := 0
	duplicates := 0
	for i := 0; i < attempts; i++ {
		select {
		case err := <-errs:
			t.Fatalf("concurrent award error: %v", err)
		case result := <-results:
			if len(result) != 1 { t.Fatalf("concurrent result length = %d", len(result)) }
			if result[0].Status == domainExperience.RewardStatusGranted { granted++ }
			if result[0].Duplicate { duplicates++ }
		}
	}
	if granted != attempts {
		// All callers receive the original result; the unique event is stored once.
		t.Fatalf("call results with granted status = %d, want %d", granted, attempts)
	}
	if duplicates != attempts-1 {
		t.Fatalf("duplicate responses = %d, want %d", duplicates, attempts-1)
	}

	var rows, total int
	if err := fixture.pool.QueryRow(fixture.ctx, `
SELECT COUNT(*), COALESCE(SUM(reward_exp), 0)
FROM public.user_experience_rewards
WHERE user_id = $1::uuid AND activity_type = 'PHOTO_POST' AND source_key = 'photo-post:one-photo'
`, userID).Scan(&rows, &total); err != nil {
		t.Fatal(err)
	}
	if rows != 1 || total != 5 { t.Fatalf("stored rewards = rows:%d total:%d, want rows:1 total:5", rows, total) }
}

func TestExperienceNotificationsRemainOwnedByRecipient(t *testing.T) {
	fixture := newAuthPersistenceIntegrationFixture(t)
	recipientID, _, _ := fixture.createRegisteredUser(t)
	otherID, _, _ := fixture.createRegisteredUser(t)
	service, err := appExperience.NewService(NewExperienceRepository(fixture.pool))
	if err != nil { t.Fatal(err) }

	if _, err := service.AwardPhotoPost(context.Background(), recipientID, "recipient-photo", true, "", ""); err != nil {
		t.Fatal(err)
	}
	recipientItems, err := service.ListNotifications(context.Background(), recipientID, 20)
	if err != nil { t.Fatal(err) }
	otherItems, err := service.ListNotifications(context.Background(), otherID, 20)
	if err != nil { t.Fatal(err) }
	if len(recipientItems) != 1 || len(otherItems) != 0 {
		t.Fatalf("recipient notifications=%d other notifications=%d, want 1 and 0", len(recipientItems), len(otherItems))
	}
}
