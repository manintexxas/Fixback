package mockgps

import (
	"fmt"
	"os"
	"strconv"
	"strings"
	"time"
)

type Config struct {
	CenterLatitude  float64
	CenterLongitude float64
	RadiusMeters    float64
	OutsideOffset   float64
	SpeedMetersPS   float64
	AccuracyMeters  float64
	BearingDegrees  float64
	TickInterval    time.Duration
	DwellDuration   time.Duration
}

func LoadConfigFromEnv() (Config, bool, error) {
	enabled, err := strconv.ParseBool(env("MOCK_LOCATION_ENABLED", "false"))
	if err != nil {
		return Config{}, false, fmt.Errorf("MOCK_LOCATION_ENABLED: %w", err)
	}

	if !enabled {
		return Config{}, false, nil
	}

	var cfg Config

	fields := []struct {
		key string
		dst *float64
	}{
		{"MOCK_LOCATION_CENTER_LAT", &cfg.CenterLatitude},
		{"MOCK_LOCATION_CENTER_LON", &cfg.CenterLongitude},
	}

	for _, field := range fields {
		value := strings.TrimSpace(os.Getenv(field.key))
		if value == "" {
			return Config{}, false, fmt.Errorf("%s is required", field.key)
		}

		parsed, err := strconv.ParseFloat(value, 64)
		if err != nil {
			return Config{}, false, fmt.Errorf("%s must be numeric: %w", field.key, err)
		}

		*field.dst = parsed
	}

	defaults := []struct {
		key string
		dst *float64
		val float64
	}{
		{"MOCK_LOCATION_RADIUS_M", &cfg.RadiusMeters, 100},
		{"MOCK_LOCATION_OUTSIDE_OFFSET_M", &cfg.OutsideOffset, 150},
		{"MOCK_LOCATION_SPEED_MPS", &cfg.SpeedMetersPS, 5},
		{"MOCK_LOCATION_ACCURACY_M", &cfg.AccuracyMeters, 5},
		{"MOCK_LOCATION_BEARING_DEG", &cfg.BearingDegrees, 225},
	}

	for _, item := range defaults {
		value := strings.TrimSpace(os.Getenv(item.key))
		if value == "" {
			*item.dst = item.val
			continue
		}

		parsed, err := strconv.ParseFloat(value, 64)
		if err != nil {
			return Config{}, false, fmt.Errorf("%s: %w", item.key, err)
		}

		*item.dst = parsed
	}

	cfg.TickInterval, err = time.ParseDuration(
		env("MOCK_LOCATION_TICK_INTERVAL", "1s"),
	)
	if err != nil {
		return Config{}, false, fmt.Errorf("MOCK_LOCATION_TICK_INTERVAL: %w", err)
	}

	cfg.DwellDuration, err = time.ParseDuration(
		env("MOCK_LOCATION_DWELL", "20s"),
	)
	if err != nil {
		return Config{}, false, fmt.Errorf("MOCK_LOCATION_DWELL: %w", err)
	}

	return cfg, true, nil
}

func (c Config) Validate() error {
	if c.CenterLatitude < -90 || c.CenterLatitude > 90 {
		return fmt.Errorf("mock latitude is outside valid range")
	}

	if c.CenterLongitude < -180 || c.CenterLongitude > 180 {
		return fmt.Errorf("mock longitude is outside valid range")
	}

	if c.RadiusMeters < 5 || c.RadiusMeters > 5000 {
		return fmt.Errorf("mock radius must be between 5 and 5000 meters")
	}

	if c.OutsideOffset < 10 || c.OutsideOffset > 5000 {
		return fmt.Errorf("outside offset must be between 10 and 5000 meters")
	}

	if c.SpeedMetersPS < 0.1 || c.SpeedMetersPS > 100 {
		return fmt.Errorf("mock speed must be between 0.1 and 100 m/s")
	}

	if c.AccuracyMeters <= 0 || c.AccuracyMeters > 100 {
		return fmt.Errorf("mock accuracy must be between 0 and 100 meters")
	}

	if c.BearingDegrees < 0 || c.BearingDegrees > 360 {
		return fmt.Errorf("bearing must be between 0 and 360 degrees")
	}

	if c.TickInterval < 250*time.Millisecond ||
		c.TickInterval > 10*time.Second {
		return fmt.Errorf("tick interval must be between 250ms and 10s")
	}

	if c.DwellDuration < 0 || c.DwellDuration > 10*time.Minute {
		return fmt.Errorf("dwell duration must not exceed 10 minutes")
	}

	return nil
}

func env(key, fallback string) string {
	value := strings.TrimSpace(os.Getenv(key))
	if value == "" {
		return fallback
	}

	return value
}
