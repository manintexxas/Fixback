package policy

import (
	"strings"
	"time"

	"FB/internal/location/domain"
)

type PresenceGrant = domain.PresenceGrant

type PresenceStatus = domain.PresenceStatus

const (
	PresenceUnverified = domain.PresenceUnverified
	PresenceInRange    = domain.PresenceInRange
	PresenceOutOfRange = domain.PresenceOutOfRange
)

type ClientPresenceStatus string

const (
	ClientPresenceActive   ClientPresenceStatus = "ACTIVE"
	ClientPresenceInactive ClientPresenceStatus = "INACTIVE"
)

type PresencePolicy struct {
	GrantTTL time.Duration
}

// NewPresenceGrant creates an initially unverified principal-location state.
func NewPresenceGrant(
	principalID string,
	locationID string,
) (PresenceGrant, error) {
	principalID = strings.TrimSpace(principalID)
	locationID = strings.TrimSpace(locationID)

	if principalID == "" || locationID == "" {
		return PresenceGrant{}, ErrInvalidPresenceIdentity
	}

	return PresenceGrant{
		PrincipalID: principalID,
		LocationID:  locationID,
		Status:      PresenceUnverified,
	}, nil
}

// ApplyEvaluation applies a geofence result to the current presence state.
// UNCERTAIN never extends an existing grant's expiration.
func ApplyEvaluation(
	grant PresenceGrant,
	outcome EvaluationOutcome,
	now time.Time,
	policy PresencePolicy,
) (PresenceGrant, error) {
	if strings.TrimSpace(grant.PrincipalID) == "" ||
		strings.TrimSpace(grant.LocationID) == "" {
		return grant, ErrInvalidPresenceIdentity
	}

	if now.IsZero() {
		return grant, ErrInvalidEvaluationTime
	}

	if policy.GrantTTL <= 0 {
		return grant, ErrInvalidPresencePolicy
	}

	if !validPresenceStatus(grant.Status) {
		return grant, ErrInvalidPresenceStatus
	}

	if outcome == EvaluationRejected {
		return grant, ErrEvaluationRejected
	}

	switch outcome {
	case EvaluationConfirmedInRange:
		grant.Status = PresenceInRange
		grant.VerifiedAt = now
		grant.ExpiresAt = now.Add(policy.GrantTTL)
		grant.LastEvaluatedAt = now

	case EvaluationConfirmedOutOfRange:
		grant.Status = PresenceOutOfRange
		grant.VerifiedAt = time.Time{}
		grant.ExpiresAt = time.Time{}
		grant.LastEvaluatedAt = now

	case EvaluationUncertain:
		if grant.Status == PresenceInRange &&
			!grantIsValid(grant, now) {
			grant.Status = PresenceUnverified
			grant.VerifiedAt = time.Time{}
			grant.ExpiresAt = time.Time{}
		}

		grant.LastEvaluatedAt = now

	default:
		return grant, ErrInvalidEvaluation
	}

	return grant, nil
}

// EffectivePresenceStatus fails closed when an in-range grant is expired
// or lacks valid verification metadata.
func EffectivePresenceStatus(
	grant PresenceGrant,
	now time.Time,
) (PresenceStatus, error) {
	if now.IsZero() {
		return PresenceUnverified, ErrInvalidEvaluationTime
	}

	if !validPresenceStatus(grant.Status) {
		return PresenceUnverified, ErrInvalidPresenceStatus
	}

	if grant.Status == PresenceInRange &&
		!grantIsValid(grant, now) {
		return PresenceUnverified, nil
	}

	return grant.Status, nil
}

// ClientStatus maps backend presence states to ACTIVE or INACTIVE.
func ClientStatus(
	grant PresenceGrant,
	now time.Time,
) (ClientPresenceStatus, error) {
	status, err := EffectivePresenceStatus(grant, now)
	if err != nil {
		return ClientPresenceInactive, err
	}

	if status == PresenceInRange {
		return ClientPresenceActive, nil
	}

	return ClientPresenceInactive, nil
}

func grantIsValid(grant PresenceGrant, now time.Time) bool {
	return !grant.VerifiedAt.IsZero() &&
		!grant.ExpiresAt.IsZero() &&
		now.Before(grant.ExpiresAt)
}

func validPresenceStatus(status PresenceStatus) bool {
	switch status {
	case PresenceUnverified,
		PresenceInRange,
		PresenceOutOfRange:
		return true
	default:
		return false
	}
}
