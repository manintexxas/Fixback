package policy

import (
	"math"
	"time"
)

type ObservationSource string

const (
	ObservationSourceDeviceGPS ObservationSource = "DEVICE_GPS"
	ObservationSourceMockGPS   ObservationSource = "MOCK_GPS"
)

type LocationObservation struct {
	Latitude       float64
	Longitude      float64
	AccuracyMeters float64
	ObservedAt     time.Time
	Source         ObservationSource
}

type ObservationPolicy struct {
	MaxAge        time.Duration
	MaxFutureSkew time.Duration
}

// ValidateObservation validates coordinate shape, source, and timestamp freshness.
func ValidateObservation(
	observation LocationObservation,
	now time.Time,
	policy ObservationPolicy,
) error {
	if policy.MaxAge <= 0 || policy.MaxFutureSkew < 0 {
		return ErrInvalidObservationPolicy
	}

	if now.IsZero() {
		return ErrInvalidEvaluationTime
	}

	if math.IsNaN(observation.Latitude) ||
		math.IsInf(observation.Latitude, 0) ||
		observation.Latitude < -90 ||
		observation.Latitude > 90 {
		return ErrInvalidLatitude
	}

	if math.IsNaN(observation.Longitude) ||
		math.IsInf(observation.Longitude, 0) ||
		observation.Longitude < -180 ||
		observation.Longitude > 180 {
		return ErrInvalidLongitude
	}

	if math.IsNaN(observation.AccuracyMeters) ||
		math.IsInf(observation.AccuracyMeters, 0) ||
		observation.AccuracyMeters <= 0 {
		return ErrInvalidAccuracy
	}

	if observation.ObservedAt.IsZero() {
		return ErrInvalidObservedAt
	}

	if observation.Source != ObservationSourceDeviceGPS &&
		observation.Source != ObservationSourceMockGPS {
		return ErrUnknownObservationSource
	}

	if observation.ObservedAt.After(now.Add(policy.MaxFutureSkew)) {
		return ErrObservationFromFuture
	}

	if now.Sub(observation.ObservedAt) > policy.MaxAge {
		return ErrObservationTooOld
	}

	return nil
}
