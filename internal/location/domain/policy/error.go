package policy

import "errors"

var (
	ErrInvalidObservationPolicy = errors.New("invalid observation policy")
	ErrInvalidEvaluationTime    = errors.New("invalid evaluation time")
	ErrInvalidLatitude          = errors.New("latitude must be finite and within [-90, 90]")
	ErrInvalidLongitude         = errors.New("longitude must be finite and within [-180, 180]")
	ErrInvalidAccuracy          = errors.New("accuracy must be finite and greater than zero")
	ErrInvalidObservedAt        = errors.New("observation timestamp is required")
	ErrObservationTooOld        = errors.New("observation is too old")
	ErrObservationFromFuture    = errors.New("observation timestamp is too far in the future")
	ErrUnknownObservationSource = errors.New("unknown observation source")

	ErrInvalidGeofencePolicy = errors.New("invalid geofence policy")
	ErrInvalidSignedDistance = errors.New("signed distance must be finite")

	ErrInvalidPresencePolicy   = errors.New("invalid presence policy")
	ErrInvalidPresenceIdentity = errors.New("principal ID and location ID are required")
	ErrInvalidPresenceStatus   = errors.New("invalid presence status")
	ErrInvalidEvaluation       = errors.New("invalid evaluation outcome")
	ErrEvaluationRejected      = errors.New("rejected evaluation cannot change presence")
)
