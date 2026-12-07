package usecase

import (
	"context"
	"errors"
	"fmt"
	"math"
	"strings"
	"time"

	"FB/internal/location/domain"
	"FB/internal/location/domain/policy"
)

type PresenceServiceConfig struct {
	Observation   policy.ObservationPolicy
	Geofence      policy.GeofencePolicy
	Presence      policy.PresencePolicy
	PolicyVersion string
}

type EvaluatePresenceInput struct {
	PrincipalID string
	LocationID  string
	Observation policy.LocationObservation
}

type PresenceEvaluationResult struct {
	Outcome      policy.EvaluationOutcome
	Grant        domain.PresenceGrant
	ClientStatus policy.ClientPresenceStatus
}

type PresenceService struct {
	repository domain.PresenceRepository
	targets    domain.PresenceTargetRepository
	evaluator  domain.GeofenceEvaluator

	config PresenceServiceConfig
	now    func() time.Time
}

func NewPresenceService(
	repository domain.PresenceRepository,
	targets domain.PresenceTargetRepository,
	evaluator domain.GeofenceEvaluator,
	config PresenceServiceConfig,
) (*PresenceService, error) {
	if repository == nil || targets == nil || evaluator == nil {
		return nil, fmt.Errorf(
			"%w: presence dependencies must be configured",
			domain.ErrInvalid,
		)
	}

	if config.Observation.MaxAge <= 0 ||
		config.Observation.MaxFutureSkew < 0 {
		return nil, fmt.Errorf(
			"%w: invalid observation policy",
			domain.ErrInvalid,
		)
	}

	if !finitePolicyValue(config.Geofence.EnterMarginMeters) ||
		!finitePolicyValue(config.Geofence.ExitMarginMeters) ||
		!finitePolicyValue(config.Geofence.MaxAccuracyMeters) ||
		config.Geofence.EnterMarginMeters < 0 ||
		config.Geofence.ExitMarginMeters < 0 ||
		config.Geofence.MaxAccuracyMeters <= 0 {
		return nil, fmt.Errorf(
			"%w: invalid geofence policy",
			domain.ErrInvalid,
		)
	}

	if config.Presence.GrantTTL <= 0 {
		return nil, fmt.Errorf(
			"%w: presence grant TTL must be positive",
			domain.ErrInvalid,
		)
	}

	config.PolicyVersion = strings.TrimSpace(config.PolicyVersion)
	if config.PolicyVersion == "" {
		return nil, fmt.Errorf(
			"%w: policy version is required",
			domain.ErrInvalid,
		)
	}

	return &PresenceService{
		repository: repository,
		targets:    targets,
		evaluator:  evaluator,
		config:     config,
		now:        time.Now,
	}, nil
}

func finitePolicyValue(value float64) bool {
	return !math.IsNaN(value) && !math.IsInf(value, 0)
}

// EvaluatePresence evaluates one observation against all eligible
// PRESENCE geofences and updates the principal-location grant.
func (s *PresenceService) EvaluatePresence(
	ctx context.Context,
	input EvaluatePresenceInput,
) (PresenceEvaluationResult, error) {
	if err := requireUUID(input.PrincipalID, "principal_id"); err != nil {
		return PresenceEvaluationResult{}, err
	}

	if err := requireUUID(input.LocationID, "location_id"); err != nil {
		return PresenceEvaluationResult{}, err
	}

	now := s.now().UTC()

	if err := policy.ValidateObservation(
		input.Observation,
		now,
		s.config.Observation,
	); err != nil {
		return PresenceEvaluationResult{}, fmt.Errorf(
			"%w: %w",
			domain.ErrInvalid,
			err,
		)
	}

	target, err := s.targets.GetPresenceTargets(
		ctx,
		input.LocationID,
		now,
	)
	if err != nil {
		return PresenceEvaluationResult{}, fmt.Errorf(
			"resolve presence targets: %w",
			err,
		)
	}

	if target.LocationID != input.LocationID {
		return PresenceEvaluationResult{}, fmt.Errorf(
			"%w: resolved target does not match requested location",
			domain.ErrConflict,
		)
	}

	if len(target.GeofenceIDs) == 0 {
		return PresenceEvaluationResult{}, domain.ErrNotFound
	}

	seen := make(map[string]struct{}, len(target.GeofenceIDs))
	outcomes := make([]policy.EvaluationOutcome, 0, len(target.GeofenceIDs))

	for index, geofenceID := range target.GeofenceIDs {
		if err := requireUUID(
			geofenceID,
			fmt.Sprintf("geofence_ids[%d]", index),
		); err != nil {
			return PresenceEvaluationResult{}, err
		}

		if _, exists := seen[geofenceID]; exists {
			continue
		}
		seen[geofenceID] = struct{}{}

		distance, err := s.evaluator.SignedDistance(
			ctx,
			geofenceID,
			domain.Coordinate{
				Latitude:  input.Observation.Latitude,
				Longitude: input.Observation.Longitude,
			},
		)
		if err != nil {
			return PresenceEvaluationResult{}, fmt.Errorf(
				"evaluate geofence %s: %w",
				geofenceID,
				err,
			)
		}

		outcome, err := policy.EvaluateSignedDistance(
			distance,
			input.Observation.AccuracyMeters,
			s.config.Geofence,
		)
		if err != nil {
			return PresenceEvaluationResult{}, fmt.Errorf(
				"%w: %w",
				domain.ErrInvalid,
				err,
			)
		}

		outcomes = append(outcomes, outcome)
	}

	if len(outcomes) == 0 {
		return PresenceEvaluationResult{}, domain.ErrNotFound
	}

	outcome, err := combineGeofenceOutcomes(outcomes)
	if err != nil {
		return PresenceEvaluationResult{}, err
	}

	grant, err := s.repository.GetPresenceGrant(
		ctx,
		input.PrincipalID,
		input.LocationID,
	)
	if err != nil {
		if !errors.Is(err, domain.ErrNotFound) {
			return PresenceEvaluationResult{}, fmt.Errorf(
				"get presence grant: %w",
				err,
			)
		}

		grant, err = policy.NewPresenceGrant(
			input.PrincipalID,
			input.LocationID,
		)
		if err != nil {
			return PresenceEvaluationResult{}, fmt.Errorf(
				"initialize presence grant: %w",
				err,
			)
		}
	}

	if grant.PrincipalID != input.PrincipalID ||
		grant.LocationID != input.LocationID {
		return PresenceEvaluationResult{}, fmt.Errorf(
			"%w: presence grant identity mismatch",
			domain.ErrConflict,
		)
	}

	next, err := policy.ApplyEvaluation(
		grant,
		outcome,
		now,
		s.config.Presence,
	)
	if err != nil {
		return PresenceEvaluationResult{}, fmt.Errorf(
			"apply presence evaluation: %w",
			err,
		)
	}

	next.LastObservationAt = input.Observation.ObservedAt.UTC()
	next.LastEvaluatedAt = now
	next.AccuracyBucketMeters = math.Ceil(
		input.Observation.AccuracyMeters/5,
	) * 5
	next.PolicyVersion = s.config.PolicyVersion

	saved, err := s.repository.SavePresenceGrant(ctx, next)
	if err != nil {
		return PresenceEvaluationResult{}, fmt.Errorf(
			"save presence grant: %w",
			err,
		)
	}

	if saved.PrincipalID != input.PrincipalID ||
		saved.LocationID != input.LocationID {
		return PresenceEvaluationResult{}, fmt.Errorf(
			"%w: persisted presence grant identity mismatch",
			domain.ErrConflict,
		)
	}

	clientStatus, err := policy.ClientStatus(saved, now)
	if err != nil {
		return PresenceEvaluationResult{}, fmt.Errorf(
			"resolve client presence status: %w",
			err,
		)
	}

	return PresenceEvaluationResult{
		Outcome:      outcome,
		Grant:        saved,
		ClientStatus: clientStatus,
	}, nil
}

// A location is treated as the union of its active PRESENCE geofences.
// One confirmed inside result is sufficient. Otherwise, uncertainty takes
// precedence over outside because not every boundary has been disproven.
func combineGeofenceOutcomes(
	outcomes []policy.EvaluationOutcome,
) (policy.EvaluationOutcome, error) {
	if len(outcomes) == 0 {
		return policy.EvaluationRejected, domain.ErrNotFound
	}

	hasUncertain := false

	for _, outcome := range outcomes {
		switch outcome {
		case policy.EvaluationConfirmedInRange:
			return policy.EvaluationConfirmedInRange, nil

		case policy.EvaluationUncertain:
			hasUncertain = true

		case policy.EvaluationConfirmedOutOfRange:
			// Continue. The final result is outside only if all are outside.

		default:
			return policy.EvaluationRejected, fmt.Errorf(
				"%w: unsupported geofence outcome %q",
				domain.ErrInvalid,
				outcome,
			)
		}
	}

	if hasUncertain {
		return policy.EvaluationUncertain, nil
	}

	return policy.EvaluationConfirmedOutOfRange, nil
}
