package postgres

import (
	"context"
	"reflect"
	"testing"

	domainprofile "FB/internal/domain/profile"
)

func TestProfileRepositoryPostgreSQLIntegration(t *testing.T) {
	pool := openAuthPersistenceTestPool(t)
	ctx := authPersistenceTestContext(t)

	userID := newAuthPersistenceTestUUID(t)
	username := newAuthPersistenceTestUsername(t)

	_, err := pool.Exec(
		ctx,
		`
INSERT INTO public.users (id, username, password_hash, status)
VALUES ($1::uuid, $2, 'integration-test-hash', 'ACTIVE')
`,
		userID,
		username,
	)
	if err != nil {
		t.Fatalf("insert integration account: %v", err)
	}

	registerAuthPersistenceCleanup(t, func(cleanupCtx context.Context) error {
		_, cleanupErr := pool.Exec(
			cleanupCtx,
			`DELETE FROM public.users WHERE id = $1::uuid`,
			userID,
		)
		return cleanupErr
	})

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

	profile, err := NewProfileRepository(pool).FindActiveProfileByID(ctx, userID)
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
		t.Fatalf("identity = (%q, %q), want (%q, %q)", profile.UserID, profile.Username, userID, username)
	}

	want := domainprofile.Statistics{
		SeasonComparisonVisible: wantSeasonVisibility,
		Posts: domainprofile.StatisticSnapshot{
			DisplayCount: 120,
			SeasonActual: 12,
			SeasonBaseline: profileIntegrationFloatPointer(10.5),
		},
		Contributions: domainprofile.StatisticSnapshot{
			DisplayCount: 35,
			SeasonActual: 8,
			SeasonBaseline: profileIntegrationFloatPointer(9),
		},
		Connections: domainprofile.StatisticSnapshot{
			DisplayCount: 17,
			SeasonActual: 2,
			SeasonBaseline: profileIntegrationFloatPointer(2),
		},
		Impact: domainprofile.StatisticSnapshot{
			DisplayCount: 90,
			SeasonActual: 31,
			SeasonBaseline: profileIntegrationFloatPointer(25),
		},
	}
	if !reflect.DeepEqual(profile.Statistics, want) {
		t.Fatalf("statistics = %+v, want %+v", profile.Statistics, want)
	}
}

func profileIntegrationFloatPointer(value float64) *float64 {
	return &value
}
