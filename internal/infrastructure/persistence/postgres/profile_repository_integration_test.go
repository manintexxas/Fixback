package postgres

import (
	"reflect"
	"strings"
	"testing"
	"time"

	domainprofile "FB/internal/domain/profile"
)

func TestProfileRepositoryPostgreSQLIntegration(t *testing.T) {
	fixture := newAuthPersistenceIntegrationFixture(t)
	pool := fixture.pool
	ctx := fixture.ctx

	// Use the same verified-email + Registration Grant pathway as real
	// account creation. The database must not bypass the registration guard.
	userID, _, username := fixture.createRegisteredUser(t)

	var lifetimeRows, seasonRows int
	if err := pool.QueryRow(
		ctx,
		`SELECT COUNT(*) FROM public.user_profile_statistics WHERE user_id = $1::uuid`,
		userID,
	).Scan(&lifetimeRows); err != nil {
		t.Fatalf("check profile statistics trigger: %v", err)
	}
	if lifetimeRows != 1 {
		t.Fatalf("cumulative statistics rows = %d, want 1", lifetimeRows)
	}

	if err := pool.QueryRow(
		ctx,
		`SELECT COUNT(*) FROM public.user_profile_season_statistics WHERE user_id = $1::uuid`,
		userID,
	).Scan(&seasonRows); err != nil {
		t.Fatalf("check Season statistics trigger: %v", err)
	}
	if seasonRows != 1 {
		t.Fatalf("Season statistics rows = %d, want 1", seasonRows)
	}

	if _, err := pool.Exec(ctx, `
UPDATE public.user_profile_statistics
SET posts_count = 120,
    contributions_count = 35,
    connections_count = 17,
    impact_count = 90,
    updated_at = CURRENT_TIMESTAMP
WHERE user_id = $1::uuid
`, userID); err != nil {
		t.Fatalf("write cumulative statistics: %v", err)
	}

	if _, err := pool.Exec(ctx, `
UPDATE public.user_profile_season_statistics
SET posts_actual = 12,
    posts_baseline = 10.5,
    contributions_actual = 8,
    contributions_baseline = 9,
    connections_actual = 2,
    connections_baseline = 2,
    impact_actual = 31,
    impact_baseline = 25,
    updated_at = CURRENT_TIMESTAMP
WHERE user_id = $1::uuid
  AND season_start = DATE_TRUNC('month', CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Jakarta')::date
`, userID); err != nil {
		t.Fatalf("write Season statistics: %v", err)
	}

	repository := NewProfileRepository(pool)
	profile, err := repository.FindActiveProfileByID(ctx, userID)
	if err != nil {
		t.Fatalf("read Profile by authenticated user ID: %v", err)
	}

	var wantSeasonVisibility bool
	if err := pool.QueryRow(
		ctx,
		`SELECT EXTRACT(DAY FROM CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Jakarta') >= 8`,
	).Scan(&wantSeasonVisibility); err != nil {
		t.Fatalf("read Jakarta Season visibility expectation: %v", err)
	}

	if profile.UserID != userID || profile.Username != username {
		t.Fatalf(
			"identity = (%q, %q), want (%q, %q)",
			profile.UserID,
			profile.Username,
			userID,
			username,
		)
	}

	want := domainprofile.Statistics{
		SeasonComparisonVisible: wantSeasonVisibility,
		Posts: domainprofile.StatisticSnapshot{
			DisplayCount:   120,
			SeasonActual:   12,
			SeasonBaseline: profileIntegrationFloatPointer(10.5),
		},
		Contributions: domainprofile.StatisticSnapshot{
			DisplayCount:   35,
			SeasonActual:   8,
			SeasonBaseline: profileIntegrationFloatPointer(9),
		},
		Connections: domainprofile.StatisticSnapshot{
			DisplayCount:   17,
			SeasonActual:   2,
			SeasonBaseline: profileIntegrationFloatPointer(2),
		},
		Impact: domainprofile.StatisticSnapshot{
			DisplayCount:   90,
			SeasonActual:   31,
			SeasonBaseline: profileIntegrationFloatPointer(25),
		},
	}
	if !reflect.DeepEqual(profile.Statistics, want) {
		t.Fatalf("statistics = %+v, want %+v", profile.Statistics, want)
	}
	if !profile.PhotoCooldown.CanChange || profile.PhotoCooldown.LastChangedAt != nil {
		t.Fatalf(
			"new account photo cooldown = %+v, want change allowed and no previous timestamp",
			profile.PhotoCooldown,
		)
	}

	changed, err := repository.ChangeProfilePhoto(ctx, userID)
	if err != nil {
		t.Fatalf("consume profile photo cooldown: %v", err)
	}
	if changed.CanChange || changed.LastChangedAt == nil || changed.NextAvailableAt == nil {
		t.Fatalf("changed photo cooldown state = %+v, want active cooldown timestamps", changed)
	}
	if wantNext := changed.LastChangedAt.Add(14 * 24 * time.Hour); !changed.NextAvailableAt.Equal(wantNext) {
		t.Fatalf("next available at = %v, want %v", changed.NextAvailableAt, wantNext)
	}

	blocked, err := repository.ChangeProfilePhoto(ctx, userID)
	if err == nil || !strings.Contains(strings.ToLower(err.Error()), "cooldown") {
		t.Fatalf("second photo change error = %v, want cooldown active", err)
	}
	if blocked.CanChange || blocked.NextAvailableAt == nil {
		t.Fatalf("blocked cooldown state = %+v, want active cooldown deadline", blocked)
	}
}

func TestProfileRepositoryPhotoCooldownConcurrentRequests(t *testing.T) {
	fixture := newAuthPersistenceIntegrationFixture(t)
	pool := fixture.pool
	ctx := fixture.ctx
	userID, _, _ := fixture.createRegisteredUser(t)

	// Start every request from the same eligible state. The fixture is unique
	// to this test, so resetting this one timestamp cannot affect other data.
	if _, err := pool.Exec(ctx, `
UPDATE public.users
SET profile_photo_changed_at = NULL
WHERE id = $1::uuid
`, userID); err != nil {
		t.Fatalf("reset fixture cooldown: %v", err)
	}

	repository := NewProfileRepository(pool)
	const requestCount = 8

	type result struct {
		canChange       bool
		nextAvailableAt *time.Time
		err             error
	}

	start := make(chan struct{})
	results := make(chan result, requestCount)
	for index := 0; index < requestCount; index++ {
		go func() {
			<-start
			state, err := repository.ChangeProfilePhoto(ctx, userID)
			results <- result{
				canChange:       state.CanChange,
				nextAvailableAt: state.NextAvailableAt,
				err:             err,
			}
		}()
	}
	close(start)

	successCount := 0
	blockedCount := 0
	for index := 0; index < requestCount; index++ {
		outcome := <-results
		switch {
		case outcome.err == nil:
			successCount++
			if outcome.canChange || outcome.nextAvailableAt == nil {
				t.Fatalf("successful request returned invalid cooldown state: %+v", outcome)
			}
		case outcome.err != nil && strings.Contains(strings.ToLower(outcome.err.Error()), "cooldown"):
			blockedCount++
			if outcome.canChange || outcome.nextAvailableAt == nil {
				t.Fatalf("blocked request returned invalid cooldown state: %+v", outcome)
			}
		default:
			t.Fatalf("unexpected concurrent photo-change error: %v", outcome.err)
		}
	}

	if successCount != 1 || blockedCount != requestCount-1 {
		t.Fatalf(
			"concurrent outcomes = %d success, %d blocked; want 1 success and %d blocked",
			successCount,
			blockedCount,
			requestCount-1,
		)
	}

	var changedAt time.Time
	if err := pool.QueryRow(
		ctx,
		`SELECT profile_photo_changed_at FROM public.users WHERE id = $1::uuid`,
		userID,
	).Scan(&changedAt); err != nil {
		t.Fatalf("read final profile photo timestamp: %v", err)
	}
	if changedAt.IsZero() {
		t.Fatal("concurrent requests did not persist a profile photo timestamp")
	}
}

func profileIntegrationFloatPointer(value float64) *float64 {
	return &value
}