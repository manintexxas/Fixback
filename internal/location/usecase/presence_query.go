package usecase

import (
	"context"
	"errors"
	"fmt"
	"time"

	"FB/internal/location/domain"
	"FB/internal/location/domain/policy"
)

type PresenceStatusResult struct {
	LocationID string
	Status     policy.ClientPresenceStatus
	VerifiedAt *time.Time
	ExpiresAt  *time.Time
}

func (s *PresenceService) GetPresence(
	ctx context.Context,
	principalID string,
	locationID string,
) (PresenceStatusResult, error) {
	if err := requireUUID(principalID, "principal_id"); err != nil {
		return PresenceStatusResult{}, err
	}

	if err := requireUUID(locationID, "location_id"); err != nil {
		return PresenceStatusResult{}, err
	}

	inactive := PresenceStatusResult{
		LocationID: locationID,
		Status:     policy.ClientPresenceInactive,
	}

	now := s.now().UTC()

	target, err := s.targets.GetPresenceTargets(ctx, locationID, now)
	if err != nil {
		if errors.Is(err, domain.ErrNotFound) {
			return inactive, nil
		}

		return PresenceStatusResult{}, fmt.Errorf(
			"resolve presence target: %w",
			err,
		)
	}

	if target.LocationID != locationID {
		return PresenceStatusResult{}, fmt.Errorf(
			"%w: resolved target does not match requested location",
			domain.ErrConflict,
		)
	}

	if len(target.GeofenceIDs) == 0 {
		return inactive, nil
	}

	grant, err := s.repository.GetPresenceGrant(
		ctx,
		principalID,
		locationID,
	)
	if err != nil {
		if errors.Is(err, domain.ErrNotFound) {
			return inactive, nil
		}

		return PresenceStatusResult{}, fmt.Errorf(
			"get presence grant: %w",
			err,
		)
	}

	if grant.PrincipalID != principalID ||
		grant.LocationID != locationID {
		return PresenceStatusResult{}, fmt.Errorf(
			"%w: presence grant identity mismatch",
			domain.ErrConflict,
		)
	}

	status, err := policy.ClientStatus(grant, now)
	if err != nil {
		return PresenceStatusResult{}, fmt.Errorf(
			"resolve effective presence: %w",
			err,
		)
	}

	result := PresenceStatusResult{
		LocationID: locationID,
		Status:     status,
	}

	if status == policy.ClientPresenceActive {
		verifiedAt := grant.VerifiedAt
		expiresAt := grant.ExpiresAt

		result.VerifiedAt = &verifiedAt
		result.ExpiresAt = &expiresAt
	}

	return result, nil
}
