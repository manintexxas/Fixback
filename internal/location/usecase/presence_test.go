package usecase

import (
	"context"
	"errors"
	"testing"
	"time"

	"FB/internal/location/domain"
	"FB/internal/location/domain/policy"
)

const (
	testPrincipalID = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"
	testLocationID  = "11111111-1111-4111-8111-111111111111"
	testGeofenceID  = "22222222-2222-4222-8222-222222222222"
)

type fakePresenceRepository struct {
	grant     domain.PresenceGrant
	getErr    error
	saveErr   error
	getCalls  int
	saveCalls int
}

func (f *fakePresenceRepository) GetPresenceGrant(
	_ context.Context,
	principalID string,
	locationID string,
) (domain.PresenceGrant, error) {
	f.getCalls++

	if f.getErr != nil {
		return domain.PresenceGrant{}, f.getErr
	}

	if f.grant.ID == "" {
		return domain.PresenceGrant{}, domain.ErrNotFound
	}

	if f.grant.PrincipalID != principalID ||
		f.grant.LocationID != locationID {
		return domain.PresenceGrant{}, domain.ErrNotFound
	}

	return f.grant, nil
}

func (f *fakePresenceRepository) SavePresenceGrant(
	_ context.Context,
	grant domain.PresenceGrant,
) (domain.PresenceGrant, error) {
	f.saveCalls++

	if f.saveErr != nil {
		return domain.PresenceGrant{}, f.saveErr
	}

	if grant.ID == "" {
		grant.ID = "33333333-3333-4333-8333-333333333333"
	}

	f.grant = grant

	return grant, nil
}

type fakePresenceTargetRepository struct {
	target domain.PresenceTarget
	err    error
	calls  int
}

func (f *fakePresenceTargetRepository) GetPresenceTargets(
	_ context.Context,
	locationID string,
	_ time.Time,
) (domain.PresenceTarget, error) {
	f.calls++

	if f.err != nil {
		return domain.PresenceTarget{}, f.err
	}

	return f.target, nil
}

type fakeGeofenceEvaluator struct {
	distance  float64
	distances map[string]float64
	err       error
	calls     int
}

func (f *fakeGeofenceEvaluator) SignedDistance(
	_ context.Context,
	geofenceID string,
	_ domain.Coordinate,
) (float64, error) {
	f.calls++

	if f.err != nil {
		return 0, f.err
	}

	if distance, ok := f.distances[geofenceID]; ok {
		return distance, nil
	}

	return f.distance, nil
}

func newPresenceTestService(
	repository *fakePresenceRepository,
	targets *fakePresenceTargetRepository,
	evaluator *fakeGeofenceEvaluator,
	now time.Time,
) *PresenceService {
	service, err := NewPresenceService(
		repository,
		targets,
		evaluator,
		PresenceServiceConfig{
			Observation: policy.ObservationPolicy{
				MaxAge:        time.Minute,
				MaxFutureSkew: 5 * time.Second,
			},
			Geofence: policy.GeofencePolicy{
				EnterMarginMeters: 5,
				ExitMarginMeters:  10,
				MaxAccuracyMeters: 50,
			},
			Presence: policy.PresencePolicy{
				GrantTTL: 5 * time.Minute,
			},

			PolicyVersion: "presence-v1",
		},
	)
	if err != nil {
		panic(err)
	}

	service.now = func() time.Time {
		return now
	}

	return service
}

func validPresenceInput(now time.Time) EvaluatePresenceInput {
	return EvaluatePresenceInput{
		PrincipalID: testPrincipalID,
		LocationID:  testLocationID,
		Observation: policy.LocationObservation{
			Latitude:       -6.2,
			Longitude:      106.8,
			AccuracyMeters: 5,
			ObservedAt:     now.Add(-time.Second),
			Source:         policy.ObservationSourceDeviceGPS,
		},
	}
}

func newPresenceFakes(distance float64) (
	*fakePresenceRepository,
	*fakePresenceTargetRepository,
	*fakeGeofenceEvaluator,
) {
	return &fakePresenceRepository{},
		&fakePresenceTargetRepository{
			target: domain.PresenceTarget{
				LocationID:  testLocationID,
				GeofenceIDs: []string{testGeofenceID},
			},
		},
		&fakeGeofenceEvaluator{
			distance: distance,
		}
}

func TestEvaluatePresenceConfirmedInRange(t *testing.T) {
	now := time.Date(2026, time.December, 7, 10, 0, 0, 0, time.UTC)

	repo, targets, evaluator := newPresenceFakes(20)
	service := newPresenceTestService(repo, targets, evaluator, now)

	result, err := service.EvaluatePresence(
		context.Background(),
		validPresenceInput(now),
	)
	if err != nil {
		t.Fatal(err)
	}

	if result.Outcome != policy.EvaluationConfirmedInRange {
		t.Fatalf("outcome = %q, want CONFIRMED_IN_RANGE", result.Outcome)
	}

	if result.Grant.Status != domain.PresenceInRange {
		t.Fatalf("grant status = %q, want IN_RANGE", result.Grant.Status)
	}

	if result.ClientStatus != policy.ClientPresenceActive {
		t.Fatalf("client status = %q, want ACTIVE", result.ClientStatus)
	}

	if !result.Grant.ExpiresAt.Equal(now.Add(5 * time.Minute)) {
		t.Fatalf("unexpected expiration: %v", result.Grant.ExpiresAt)
	}

	if repo.saveCalls != 1 {
		t.Fatalf("save calls = %d, want 1", repo.saveCalls)
	}
}

func TestEvaluatePresenceConfirmedOutOfRange(t *testing.T) {
	now := time.Date(2026, time.December, 7, 10, 0, 0, 0, time.UTC)

	repo, targets, evaluator := newPresenceFakes(-30)
	service := newPresenceTestService(repo, targets, evaluator, now)

	result, err := service.EvaluatePresence(
		context.Background(),
		validPresenceInput(now),
	)
	if err != nil {
		t.Fatal(err)
	}

	if result.Outcome != policy.EvaluationConfirmedOutOfRange {
		t.Fatalf("outcome = %q, want CONFIRMED_OUT_OF_RANGE", result.Outcome)
	}

	if result.Grant.Status != domain.PresenceOutOfRange {
		t.Fatalf("grant status = %q, want OUT_OF_RANGE", result.Grant.Status)
	}

	if result.ClientStatus != policy.ClientPresenceInactive {
		t.Fatalf("client status = %q, want INACTIVE", result.ClientStatus)
	}

	if !result.Grant.ExpiresAt.IsZero() {
		t.Fatal("out-of-range grant must not have an expiration")
	}
}

func TestEvaluatePresenceUncertainDoesNotExtendGrant(t *testing.T) {
	now := time.Date(2026, time.December, 7, 10, 0, 0, 0, time.UTC)

	expiresAt := now.Add(3 * time.Minute)
	verifiedAt := now.Add(-2 * time.Minute)

	repo, targets, evaluator := newPresenceFakes(8)

	repo.grant = domain.PresenceGrant{
		ID:              "33333333-3333-4333-8333-333333333333",
		PrincipalID:     testPrincipalID,
		LocationID:      testLocationID,
		Status:          domain.PresenceInRange,
		VerifiedAt:      verifiedAt,
		ExpiresAt:       expiresAt,
		LastEvaluatedAt: verifiedAt,
	}

	service := newPresenceTestService(repo, targets, evaluator, now)

	result, err := service.EvaluatePresence(
		context.Background(),
		validPresenceInput(now),
	)
	if err != nil {
		t.Fatal(err)
	}

	if result.Outcome != policy.EvaluationUncertain {
		t.Fatalf("outcome = %q, want UNCERTAIN", result.Outcome)
	}

	if result.Grant.Status != domain.PresenceInRange {
		t.Fatalf("grant status = %q, want IN_RANGE", result.Grant.Status)
	}

	if !result.Grant.ExpiresAt.Equal(expiresAt) {
		t.Fatal("uncertain evaluation extended the grant")
	}

	if !result.Grant.VerifiedAt.Equal(verifiedAt) {
		t.Fatal("uncertain evaluation changed verification time")
	}

	if result.ClientStatus != policy.ClientPresenceActive {
		t.Fatalf("client status = %q, want ACTIVE", result.ClientStatus)
	}
}

func TestEvaluatePresenceUncertainInitialGrant(t *testing.T) {
	now := time.Date(2026, time.December, 7, 10, 0, 0, 0, time.UTC)

	repo, targets, evaluator := newPresenceFakes(8)
	service := newPresenceTestService(repo, targets, evaluator, now)

	result, err := service.EvaluatePresence(
		context.Background(),
		validPresenceInput(now),
	)
	if err != nil {
		t.Fatal(err)
	}

	if result.Grant.Status != domain.PresenceUnverified {
		t.Fatalf("grant status = %q, want UNVERIFIED", result.Grant.Status)
	}

	if result.ClientStatus != policy.ClientPresenceInactive {
		t.Fatalf("client status = %q, want INACTIVE", result.ClientStatus)
	}
}

func TestEvaluatePresenceExpiredGrantBecomesUnverified(t *testing.T) {
	now := time.Date(2026, time.December, 7, 10, 0, 0, 0, time.UTC)

	repo, targets, evaluator := newPresenceFakes(8)

	repo.grant = domain.PresenceGrant{
		ID:              "33333333-3333-4333-8333-333333333333",
		PrincipalID:     testPrincipalID,
		LocationID:      testLocationID,
		Status:          domain.PresenceInRange,
		VerifiedAt:      now.Add(-10 * time.Minute),
		ExpiresAt:       now.Add(-time.Second),
		LastEvaluatedAt: now.Add(-10 * time.Minute),
	}

	service := newPresenceTestService(repo, targets, evaluator, now)

	result, err := service.EvaluatePresence(
		context.Background(),
		validPresenceInput(now),
	)
	if err != nil {
		t.Fatal(err)
	}

	if result.Grant.Status != domain.PresenceUnverified {
		t.Fatalf("grant status = %q, want UNVERIFIED", result.Grant.Status)
	}

	if result.ClientStatus != policy.ClientPresenceInactive {
		t.Fatalf("client status = %q, want INACTIVE", result.ClientStatus)
	}
}

func TestEvaluatePresenceRejectsInvalidObservationBeforeDependencies(t *testing.T) {
	now := time.Date(2026, time.December, 7, 10, 0, 0, 0, time.UTC)

	repo, targets, evaluator := newPresenceFakes(20)
	service := newPresenceTestService(repo, targets, evaluator, now)

	input := validPresenceInput(now)
	input.Observation.Latitude = 100

	_, err := service.EvaluatePresence(context.Background(), input)

	if !errors.Is(err, domain.ErrInvalid) {
		t.Fatalf("error = %v, want domain.ErrInvalid", err)
	}

	if targets.calls != 0 || evaluator.calls != 0 || repo.saveCalls != 0 {
		t.Fatal("invalid observation reached downstream dependencies")
	}
}

func TestEvaluatePresenceRejectsTargetMismatch(t *testing.T) {
	now := time.Date(2026, time.December, 7, 10, 0, 0, 0, time.UTC)

	repo, targets, evaluator := newPresenceFakes(20)
	targets.target.LocationID = "44444444-4444-4444-8444-444444444444"

	service := newPresenceTestService(repo, targets, evaluator, now)

	_, err := service.EvaluatePresence(
		context.Background(),
		validPresenceInput(now),
	)

	if !errors.Is(err, domain.ErrConflict) {
		t.Fatalf("error = %v, want domain.ErrConflict", err)
	}

	if evaluator.calls != 0 || repo.saveCalls != 0 {
		t.Fatal("mismatched target reached downstream dependencies")
	}
}

func TestEvaluatePresencePropagatesRepositoryError(t *testing.T) {
	now := time.Date(2026, time.December, 7, 10, 0, 0, 0, time.UTC)

	repo, targets, evaluator := newPresenceFakes(20)
	repo.getErr = errors.New("database unavailable")

	service := newPresenceTestService(repo, targets, evaluator, now)

	_, err := service.EvaluatePresence(
		context.Background(),
		validPresenceInput(now),
	)

	if err == nil {
		t.Fatal("expected repository error")
	}

	if repo.saveCalls != 0 {
		t.Fatal("presence grant should not be saved after repository read failure")
	}
}

func TestEvaluatePresencePropagatesSaveError(t *testing.T) {
	now := time.Date(2026, time.December, 7, 10, 0, 0, 0, time.UTC)

	repo, targets, evaluator := newPresenceFakes(20)
	repo.saveErr = errors.New("database write failed")

	service := newPresenceTestService(repo, targets, evaluator, now)

	_, err := service.EvaluatePresence(
		context.Background(),
		validPresenceInput(now),
	)

	if err == nil {
		t.Fatal("expected repository save error")
	}
}

func TestNewPresenceServiceRejectsInvalidConfiguration(t *testing.T) {
	repo, targets, evaluator := newPresenceFakes(20)

	_, err := NewPresenceService(
		repo,
		targets,
		evaluator,
		PresenceServiceConfig{},
	)

	if !errors.Is(err, domain.ErrInvalid) {
		t.Fatalf("error = %v, want domain.ErrInvalid", err)
	}
}

func TestEvaluatePresenceMultipleGeofencesUsesUnion(t *testing.T) {
	now := time.Date(2026, time.December, 7, 10, 0, 0, 0, time.UTC)

	repo, targets, evaluator := newPresenceFakes(-30)

	secondGeofenceID := "44444444-4444-4444-8444-444444444444"

	targets.target.GeofenceIDs = []string{
		testGeofenceID,
		secondGeofenceID,
	}

	evaluator.distances = map[string]float64{
		testGeofenceID:   -30,
		secondGeofenceID: 20,
	}

	service := newPresenceTestService(repo, targets, evaluator, now)

	result, err := service.EvaluatePresence(
		context.Background(),
		validPresenceInput(now),
	)
	if err != nil {
		t.Fatal(err)
	}

	if result.Outcome != policy.EvaluationConfirmedInRange {
		t.Fatalf(
			"outcome = %q, want CONFIRMED_IN_RANGE",
			result.Outcome,
		)
	}

	if result.Grant.Status != domain.PresenceInRange {
		t.Fatalf(
			"grant status = %q, want IN_RANGE",
			result.Grant.Status,
		)
	}

	if evaluator.calls != 2 {
		t.Fatalf("evaluator calls = %d, want 2", evaluator.calls)
	}
}
