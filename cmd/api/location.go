package main

import (
	"fmt"
	"math"
	"net/http"
	"os"
	"strconv"
	"strings"
	"time"

	httpdelivery "FB/internal/location/delivery/http"
	"FB/internal/location/domain/policy"
	locationpostgres "FB/internal/location/repository/postgres"
	"FB/internal/location/usecase"
	"FB/internal/platform/sanitizer"

	"github.com/jackc/pgx/v5/pgxpool"
)

func registerLocationAPI(
	mux *http.ServeMux,
	pool *pgxpool.Pool,
	appEnvironment string,
) error {
	if mux == nil || pool == nil {
		return fmt.Errorf("location API requires mux and database pool")
	}

	presenceConfig, err := loadPresenceServiceConfig()
	if err != nil {
		return fmt.Errorf("load presence policy: %w", err)
	}

	codeTTL, err := readPositiveDuration("LOCATION_CODE_TTL", 24*time.Hour)
	if err != nil {
		return err
	}

	store := locationpostgres.New(pool)

	presenceService, err := usecase.NewPresenceService(
		store,
		store,
		store,
		presenceConfig,
	)
	if err != nil {
		return fmt.Errorf("initialize presence service: %w", err)
	}

	codeValidator, err := sanitizer.New(sanitizer.DefaultProfiles())
	if err != nil {
		return fmt.Errorf("initialize location code validator: %w", err)
	}

	locationCodeService, err := usecase.NewLocationCodeService(
		store,
		codeTTL,
		codeValidator,
	)
	if err != nil {
		return fmt.Errorf("initialize location code service: %w", err)
	}

	if err := httpdelivery.RegisterLocationRoutes(
		mux,
		appEnvironment,
		presenceService,
		locationCodeService,
	); err != nil {
		return fmt.Errorf("register location routes: %w", err)
	}

	return nil
}

func loadPresenceServiceConfig() (usecase.PresenceServiceConfig, error) {
	maxAge, err := readPositiveDuration(
		"PRESENCE_OBSERVATION_MAX_AGE",
		time.Minute,
	)
	if err != nil {
		return usecase.PresenceServiceConfig{}, err
	}

	futureSkew, err := readNonNegativeDuration(
		"PRESENCE_OBSERVATION_MAX_FUTURE_SKEW",
		5*time.Second,
	)
	if err != nil {
		return usecase.PresenceServiceConfig{}, err
	}

	enterMargin, err := readNonNegativeFloat(
		"PRESENCE_GEOFENCE_ENTER_MARGIN_M",
		5,
	)
	if err != nil {
		return usecase.PresenceServiceConfig{}, err
	}

	exitMargin, err := readNonNegativeFloat(
		"PRESENCE_GEOFENCE_EXIT_MARGIN_M",
		10,
	)
	if err != nil {
		return usecase.PresenceServiceConfig{}, err
	}

	maxAccuracy, err := readPositiveFloat(
		"PRESENCE_GEOFENCE_MAX_ACCURACY_M",
		50,
	)
	if err != nil {
		return usecase.PresenceServiceConfig{}, err
	}

	grantTTL, err := readPositiveDuration(
		"PRESENCE_GRANT_TTL",
		5*time.Minute,
	)
	if err != nil {
		return usecase.PresenceServiceConfig{}, err
	}

	policyVersion := strings.TrimSpace(os.Getenv("PRESENCE_POLICY_VERSION"))
	if policyVersion == "" {
		policyVersion = "presence-v1"
	}

	return usecase.PresenceServiceConfig{
		Observation: policy.ObservationPolicy{
			MaxAge:        maxAge,
			MaxFutureSkew: futureSkew,
		},
		Geofence: policy.GeofencePolicy{
			EnterMarginMeters: enterMargin,
			ExitMarginMeters:  exitMargin,
			MaxAccuracyMeters: maxAccuracy,
		},
		Presence: policy.PresencePolicy{
			GrantTTL: grantTTL,
		},
		PolicyVersion: policyVersion,
	}, nil
}

func readPositiveDuration(name string, fallback time.Duration) (time.Duration, error) {
	value := strings.TrimSpace(os.Getenv(name))
	if value == "" {
		return fallback, nil
	}

	duration, err := time.ParseDuration(value)
	if err != nil || duration <= 0 {
		return 0, fmt.Errorf("%s must be a positive duration", name)
	}

	return duration, nil
}

func readNonNegativeDuration(
	name string,
	fallback time.Duration,
) (time.Duration, error) {
	value := strings.TrimSpace(os.Getenv(name))
	if value == "" {
		return fallback, nil
	}

	duration, err := time.ParseDuration(value)
	if err != nil || duration < 0 {
		return 0, fmt.Errorf("%s must be a non-negative duration", name)
	}

	return duration, nil
}

func readPositiveFloat(name string, fallback float64) (float64, error) {
	value := strings.TrimSpace(os.Getenv(name))
	if value == "" {
		return fallback, nil
	}

	number, err := strconv.ParseFloat(value, 64)
	if err != nil || math.IsNaN(number) || math.IsInf(number, 0) || number <= 0 {
		return 0, fmt.Errorf("%s must be a positive finite number", name)
	}

	return number, nil
}

func readNonNegativeFloat(name string, fallback float64) (float64, error) {
	value := strings.TrimSpace(os.Getenv(name))
	if value == "" {
		return fallback, nil
	}

	number, err := strconv.ParseFloat(value, 64)
	if err != nil || math.IsNaN(number) || math.IsInf(number, 0) || number < 0 {
		return 0, fmt.Errorf("%s must be a non-negative finite number", name)
	}

	return number, nil
}
