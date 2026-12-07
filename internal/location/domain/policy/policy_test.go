package policy

import (
	"errors"
	"math"
	"testing"
	"time"
)

func TestValidateObservation(t *testing.T) {
	now := time.Date(2026, time.December, 7, 10, 0, 0, 0, time.UTC)

	valid := LocationObservation{
		Latitude:       -6.2,
		Longitude:      106.8,
		AccuracyMeters: 5,
		ObservedAt:     now.Add(-10 * time.Second),
		Source:         ObservationSourceDeviceGPS,
	}

	policy := ObservationPolicy{
		MaxAge:        time.Minute,
		MaxFutureSkew: 5 * time.Second,
	}

	tests := []struct {
		name    string
		change  func(*LocationObservation)
		policy  ObservationPolicy
		now     time.Time
		wantErr error
	}{
		{
			name:   "valid",
			policy: policy,
			now:    now,
		},
		{
			name: "latitude out of range",
			change: func(o *LocationObservation) {
				o.Latitude = 91
			},
			policy:  policy,
			now:     now,
			wantErr: ErrInvalidLatitude,
		},
		{
			name: "latitude NaN",
			change: func(o *LocationObservation) {
				o.Latitude = math.NaN()
			},
			policy:  policy,
			now:     now,
			wantErr: ErrInvalidLatitude,
		},
		{
			name: "longitude out of range",
			change: func(o *LocationObservation) {
				o.Longitude = 181
			},
			policy:  policy,
			now:     now,
			wantErr: ErrInvalidLongitude,
		},
		{
			name: "longitude infinite",
			change: func(o *LocationObservation) {
				o.Longitude = math.Inf(1)
			},
			policy:  policy,
			now:     now,
			wantErr: ErrInvalidLongitude,
		},
		{
			name: "accuracy zero",
			change: func(o *LocationObservation) {
				o.AccuracyMeters = 0
			},
			policy:  policy,
			now:     now,
			wantErr: ErrInvalidAccuracy,
		},
		{
			name: "accuracy negative",
			change: func(o *LocationObservation) {
				o.AccuracyMeters = -1
			},
			policy:  policy,
			now:     now,
			wantErr: ErrInvalidAccuracy,
		},
		{
			name: "missing timestamp",
			change: func(o *LocationObservation) {
				o.ObservedAt = time.Time{}
			},
			policy:  policy,
			now:     now,
			wantErr: ErrInvalidObservedAt,
		},
		{
			name: "stale timestamp",
			change: func(o *LocationObservation) {
				o.ObservedAt = now.Add(-2 * time.Minute)
			},
			policy:  policy,
			now:     now,
			wantErr: ErrObservationTooOld,
		},
		{
			name: "future timestamp",
			change: func(o *LocationObservation) {
				o.ObservedAt = now.Add(6 * time.Second)
			},
			policy:  policy,
			now:     now,
			wantErr: ErrObservationFromFuture,
		},
		{
			name: "unknown source",
			change: func(o *LocationObservation) {
				o.Source = "UNKNOWN"
			},
			policy:  policy,
			now:     now,
			wantErr: ErrUnknownObservationSource,
		},
		{
			name:    "invalid policy",
			policy:  ObservationPolicy{},
			now:     now,
			wantErr: ErrInvalidObservationPolicy,
		},
		{
			name:    "missing now",
			policy:  policy,
			now:     time.Time{},
			wantErr: ErrInvalidEvaluationTime,
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			observation := valid

			if tt.change != nil {
				tt.change(&observation)
			}

			err := ValidateObservation(
				observation,
				tt.now,
				tt.policy,
			)

			if !errors.Is(err, tt.wantErr) {
				t.Fatalf(
					"ValidateObservation() error = %v, want %v",
					err,
					tt.wantErr,
				)
			}
		})
	}
}

func TestEvaluateSignedDistance(t *testing.T) {
	policy := GeofencePolicy{
		EnterMarginMeters: 5,
		ExitMarginMeters:  10,
		MaxAccuracyMeters: 50,
	}

	tests := []struct {
		name     string
		distance float64
		accuracy float64
		want     EvaluationOutcome
		wantErr  error
	}{
		{
			name:     "clearly inside",
			distance: 20,
			accuracy: 5,
			want:     EvaluationConfirmedInRange,
		},
		{
			name:     "clearly outside",
			distance: -30,
			accuracy: 5,
			want:     EvaluationConfirmedOutOfRange,
		},
		{
			name:     "boundary uncertainty",
			distance: 8,
			accuracy: 5,
			want:     EvaluationUncertain,
		},
		{
			name:     "poor accuracy",
			distance: 100,
			accuracy: 60,
			want:     EvaluationUncertain,
		},
		{
			name:     "exact enter threshold",
			distance: 10,
			accuracy: 5,
			want:     EvaluationUncertain,
		},
		{
			name:     "exact exit threshold",
			distance: -15,
			accuracy: 5,
			want:     EvaluationUncertain,
		},
		{
			name:     "invalid distance",
			distance: math.NaN(),
			accuracy: 5,
			want:     EvaluationRejected,
			wantErr:  ErrInvalidSignedDistance,
		},
		{
			name:     "invalid accuracy",
			distance: 20,
			accuracy: 0,
			want:     EvaluationRejected,
			wantErr:  ErrInvalidAccuracy,
		},
		{
			name:     "invalid policy",
			distance: 20,
			accuracy: 5,
			want:     EvaluationRejected,
			wantErr:  ErrInvalidGeofencePolicy,
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			p := policy

			if tt.name == "invalid policy" {
				p.MaxAccuracyMeters = 0
			}

			got, err := EvaluateSignedDistance(
				tt.distance,
				tt.accuracy,
				p,
			)

			if got != tt.want {
				t.Fatalf(
					"EvaluateSignedDistance() = %q, want %q",
					got,
					tt.want,
				)
			}

			if !errors.Is(err, tt.wantErr) {
				t.Fatalf(
					"EvaluateSignedDistance() error = %v, want %v",
					err,
					tt.wantErr,
				)
			}
		})
	}
}

func TestPresenceTransitions(t *testing.T) {
	now := time.Date(2026, time.December, 7, 10, 0, 0, 0, time.UTC)

	policy := PresencePolicy{
		GrantTTL: 5 * time.Minute,
	}

	initial, err := NewPresenceGrant("mock-principal", "location-1")
	if err != nil {
		t.Fatal(err)
	}

	active, err := ApplyEvaluation(
		initial,
		EvaluationConfirmedInRange,
		now,
		policy,
	)
	if err != nil {
		t.Fatal(err)
	}

	if active.Status != PresenceInRange ||
		!active.ExpiresAt.Equal(now.Add(policy.GrantTTL)) {
		t.Fatalf("unexpected active grant: %+v", active)
	}

	uncertain, err := ApplyEvaluation(
		active,
		EvaluationUncertain,
		now.Add(time.Minute),
		policy,
	)
	if err != nil {
		t.Fatal(err)
	}

	if uncertain.Status != PresenceInRange {
		t.Fatalf(
			"uncertain evidence should preserve an unexpired grant, got %q",
			uncertain.Status,
		)
	}

	if !uncertain.ExpiresAt.Equal(active.ExpiresAt) ||
		!uncertain.VerifiedAt.Equal(active.VerifiedAt) {
		t.Fatal("uncertain evidence must not extend or re-verify the grant")
	}

	expired, err := ApplyEvaluation(
		uncertain,
		EvaluationUncertain,
		active.ExpiresAt,
		policy,
	)
	if err != nil {
		t.Fatal(err)
	}

	if expired.Status != PresenceUnverified {
		t.Fatalf(
			"expired grant should become unverified, got %q",
			expired.Status,
		)
	}

	outside, err := ApplyEvaluation(
		active,
		EvaluationConfirmedOutOfRange,
		now.Add(2*time.Minute),
		policy,
	)
	if err != nil {
		t.Fatal(err)
	}

	if outside.Status != PresenceOutOfRange ||
		!outside.ExpiresAt.IsZero() {
		t.Fatalf("unexpected outside grant: %+v", outside)
	}
}

func TestPresenceRejectedEvaluationDoesNotMutateGrant(t *testing.T) {
	now := time.Date(2026, time.December, 7, 10, 0, 0, 0, time.UTC)

	grant, err := NewPresenceGrant("mock-principal", "location-1")
	if err != nil {
		t.Fatal(err)
	}

	got, err := ApplyEvaluation(
		grant,
		EvaluationRejected,
		now,
		PresencePolicy{GrantTTL: time.Minute},
	)

	if !errors.Is(err, ErrEvaluationRejected) {
		t.Fatalf(
			"ApplyEvaluation() error = %v, want %v",
			err,
			ErrEvaluationRejected,
		)
	}

	if got != grant {
		t.Fatalf(
			"rejected evaluation mutated grant: got %+v, want %+v",
			got,
			grant,
		)
	}
}

func TestClientStatusAndGrantExpiration(t *testing.T) {
	now := time.Date(2026, time.December, 7, 10, 0, 0, 0, time.UTC)

	grant, err := NewPresenceGrant("mock-principal", "location-1")
	if err != nil {
		t.Fatal(err)
	}

	grant, err = ApplyEvaluation(
		grant,
		EvaluationConfirmedInRange,
		now,
		PresencePolicy{GrantTTL: time.Minute},
	)
	if err != nil {
		t.Fatal(err)
	}

	status, err := ClientStatus(grant, now.Add(30*time.Second))
	if err != nil || status != ClientPresenceActive {
		t.Fatalf(
			"ClientStatus() = %q, %v; want ACTIVE, nil",
			status,
			err,
		)
	}

	status, err = ClientStatus(grant, now.Add(time.Minute))
	if err != nil || status != ClientPresenceInactive {
		t.Fatalf(
			"expired ClientStatus() = %q, %v; want INACTIVE, nil",
			status,
			err,
		)
	}
}
