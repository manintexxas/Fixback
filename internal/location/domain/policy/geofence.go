package policy

import "math"

type EvaluationOutcome string

const (
	EvaluationConfirmedInRange    EvaluationOutcome = "CONFIRMED_IN_RANGE"
	EvaluationConfirmedOutOfRange EvaluationOutcome = "CONFIRMED_OUT_OF_RANGE"
	EvaluationUncertain           EvaluationOutcome = "UNCERTAIN"
	EvaluationRejected            EvaluationOutcome = "REJECTED"
)

type GeofencePolicy struct {
	EnterMarginMeters float64
	ExitMarginMeters  float64
	MaxAccuracyMeters float64
}

// EvaluateSignedDistance classifies a position using its signed distance to a geofence.
// Positive distance means inside; negative distance means outside.
// The spatial adapter calculates the signed distance for circles or polygons.
func EvaluateSignedDistance(
	signedDistanceMeters float64,
	accuracyMeters float64,
	policy GeofencePolicy,
) (EvaluationOutcome, error) {
	if !finite(policy.EnterMarginMeters) ||
		!finite(policy.ExitMarginMeters) ||
		!finite(policy.MaxAccuracyMeters) ||
		policy.EnterMarginMeters < 0 ||
		policy.ExitMarginMeters < 0 ||
		policy.MaxAccuracyMeters <= 0 {
		return EvaluationRejected, ErrInvalidGeofencePolicy
	}

	if !finite(signedDistanceMeters) {
		return EvaluationRejected, ErrInvalidSignedDistance
	}

	if !finite(accuracyMeters) || accuracyMeters <= 0 {
		return EvaluationRejected, ErrInvalidAccuracy
	}

	if accuracyMeters > policy.MaxAccuracyMeters {
		return EvaluationUncertain, nil
	}

	if signedDistanceMeters > accuracyMeters+policy.EnterMarginMeters {
		return EvaluationConfirmedInRange, nil
	}

	if signedDistanceMeters < -(accuracyMeters + policy.ExitMarginMeters) {
		return EvaluationConfirmedOutOfRange, nil
	}

	return EvaluationUncertain, nil
}

func finite(value float64) bool {
	return !math.IsNaN(value) && !math.IsInf(value, 0)
}
