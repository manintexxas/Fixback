
package mockgps

import (
	"context"
	"math"
	"testing"
	"time"
)

func testConfig() Config {
	return Config{
		CenterLatitude:  -6.2001,
		CenterLongitude: 106.8160,
		RadiusMeters:    100,
		OutsideOffset:   50,
		SpeedMetersPS:   10,
		AccuracyMeters:  5,
		BearingDegrees:  225,
		TickInterval:    time.Second,
		DwellDuration:   5 * time.Second,
	}
}

func TestPositionAtFullCycle(t *testing.T) {
	cfg := testConfig()
	approachDuration := 15 * time.Second

	tests := []struct {
		name     string
		elapsed  time.Duration
		phase    Phase
		distance float64
	}{
		{
			name:     "starts outside",
			elapsed:  0,
			phase:    PhaseApproaching,
			distance: 150,
		},
		{
			name:     "approaches geofence",
			elapsed:  10 * time.Second,
			phase:    PhaseApproaching,
			distance: 50,
		},
		{
			name:     "dwells at center",
			elapsed:  approachDuration,
			phase:    PhaseDwelling,
			distance: 0,
		},
		{
			name:     "exits geofence",
			elapsed:  approachDuration + cfg.DwellDuration + 10*time.Second,
			phase:    PhaseExiting,
			distance: 100,
		},
		{
			name:     "completes outside",
			elapsed:  approachDuration*2 + cfg.DwellDuration,
			phase:    PhaseCompleted,
			distance: 150,
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			position := positionAt(cfg, tt.elapsed, 1, time.Now())

			if position.Phase != tt.phase {
				t.Fatalf("phase = %q, want %q", position.Phase, tt.phase)
			}

			if !position.Simulated {
				t.Fatal("position must be marked simulated")
			}

			got := haversineMeters(
				cfg.CenterLatitude,
				cfg.CenterLongitude,
				position.Latitude,
				position.Longitude,
			)

			if math.Abs(got-tt.distance) > 1.0 {
				t.Fatalf("distance = %.2f, want %.2f", got, tt.distance)
			}
		})
	}
}

func TestSimulatorPublishesPositions(t *testing.T) {
	cfg := testConfig()
	cfg.TickInterval = 250 * time.Millisecond

	simulator, err := New(cfg)
	if err != nil {
		t.Fatal(err)
	}

	ctx, cancel := context.WithTimeout(
		context.Background(),
		2*time.Second,
	)
	defer cancel()

	positions := simulator.Subscribe(ctx)

	if err := simulator.Start(); err != nil {
		t.Fatal(err)
	}
	defer simulator.Stop()

	initial := <-positions

	if initial.Sequence != 1 {
		t.Fatalf("initial sequence = %d, want 1", initial.Sequence)
	}

	select {
	case next := <-positions:
		if next.Sequence <= initial.Sequence {
			t.Fatalf(
				"sequence did not increase: %d -> %d",
				initial.Sequence,
				next.Sequence,
			)
		}

	case <-ctx.Done():
		t.Fatal("timed out waiting for next position")
	}
}

func TestSimulatorPauseAndResume(t *testing.T) {
	cfg := testConfig()
	cfg.TickInterval = 250 * time.Millisecond

	simulator, err := New(cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer simulator.Stop()

	if err := simulator.Start(); err != nil {
		t.Fatal(err)
	}

	// Wait until the simulator produces its first tick.
	waitForSequence(t, simulator, 2, 2*time.Second)

	if err := simulator.Pause(); err != nil {
		t.Fatal(err)
	}

	before := simulator.Snapshot()

	// Allow enough time for multiple ticks.
	time.Sleep(600 * time.Millisecond)

	after := simulator.Snapshot()

	if before.Elapsed != after.Elapsed {
		t.Fatalf(
			"elapsed advanced while paused: %s -> %s",
			before.Elapsed,
			after.Elapsed,
		)
	}

	if before.LastPosition.Sequence != after.LastPosition.Sequence {
		t.Fatalf(
			"sequence advanced while paused: %d -> %d",
			before.LastPosition.Sequence,
			after.LastPosition.Sequence,
		)
	}

	if err := simulator.Resume(); err != nil {
		t.Fatal(err)
	}

	// Verify that the simulator continues after resuming.
	waitForSequence(
		t,
		simulator,
		after.LastPosition.Sequence+1,
		2*time.Second,
	)
}

func TestNewRejectsInvalidConfig(t *testing.T) {
	cfg := testConfig()
	cfg.RadiusMeters = -1

	if _, err := New(cfg); err == nil {
		t.Fatal("expected invalid configuration error")
	}
}

func waitForSequence(
	t *testing.T,
	simulator *Simulator,
	expected uint64,
	timeout time.Duration,
) {
	t.Helper()

	deadline := time.Now().Add(timeout)

	for time.Now().Before(deadline) {
		snapshot := simulator.Snapshot()

		if snapshot.LastPosition != nil &&
			snapshot.LastPosition.Sequence >= expected {
			return
		}

		time.Sleep(10 * time.Millisecond)
	}

	snapshot := simulator.Snapshot()

	t.Fatalf(
		"timed out waiting for sequence %d, current sequence: %d",
		expected,
		snapshot.LastPosition.Sequence,
	)
}

func haversineMeters(lat1, lon1, lat2, lon2 float64) float64 {
	const earthRadius = 6371008.8

	toRad := func(degrees float64) float64 {
		return degrees * math.Pi / 180
	}

	dLat := toRad(lat2 - lat1)
	dLon := toRad(lon2 - lon1)

	a := math.Sin(dLat/2)*math.Sin(dLat/2) +
		math.Cos(toRad(lat1))*math.Cos(toRad(lat2))*
			math.Sin(dLon/2)*math.Sin(dLon/2)

	return 2 * earthRadius * math.Asin(math.Sqrt(a))
}
