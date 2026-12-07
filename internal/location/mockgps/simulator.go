package mockgps

import (
	"context"
	"errors"
	"math"
	"sync"
	"time"
)

var (
	ErrAlreadyRunning = errors.New("location simulator is already running")
	ErrNotRunning     = errors.New("location simulator is not running")
	ErrNotPaused      = errors.New("location simulator is not paused")
)

type State string

const (
	StateStopped   State = "STOPPED"
	StateRunning   State = "RUNNING"
	StatePaused    State = "PAUSED"
	StateCompleted State = "COMPLETED"
)

type Phase string

const (
	PhaseOutside     Phase = "OUTSIDE"
	PhaseApproaching Phase = "APPROACHING"
	PhaseDwelling    Phase = "DWELLING"
	PhaseExiting     Phase = "EXITING"
	PhaseCompleted   Phase = "COMPLETED"
)

type Position struct {
	Sequence  uint64    `json:"sequence"`
	Latitude  float64   `json:"latitude"`
	Longitude float64   `json:"longitude"`
	AccuracyM float64   `json:"accuracy_m"`
	Phase     Phase     `json:"phase"`
	Timestamp time.Time `json:"timestamp"`
	Simulated bool      `json:"simulated"`
}

type Snapshot struct {
	State        State     `json:"state"`
	Elapsed      string    `json:"elapsed"`
	LastPosition *Position `json:"last_position,omitempty"`
}

type Simulator struct {
	config Config

	mu           sync.RWMutex
	state        State
	elapsed      time.Duration
	sequence     uint64
	lastPosition Position
	hasPosition  bool

	cancel context.CancelFunc
	done   chan struct{}

	nextID      uint64
	subscribers map[uint64]chan Position
}

func New(config Config) (*Simulator, error) {
	if err := config.Validate(); err != nil {
		return nil, err
	}

	return &Simulator{
		config:      config,
		state:       StateStopped,
		subscribers: make(map[uint64]chan Position),
	}, nil
}

func (s *Simulator) Start() error {
	s.mu.Lock()

	if s.state == StateRunning || s.state == StatePaused {
		s.mu.Unlock()
		return ErrAlreadyRunning
	}

	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan struct{})

	s.cancel = cancel
	s.done = done
	s.elapsed = 0
	s.sequence = 1
	s.state = StateRunning

	initial := positionAt(s.config, 0, s.sequence, time.Now())
	s.lastPosition = initial
	s.hasPosition = true

	subscribers := s.subscribersLocked()

	s.mu.Unlock()

	broadcast(subscribers, initial)

	go s.run(ctx, done)

	return nil
}

func (s *Simulator) Pause() error {
	s.mu.Lock()
	defer s.mu.Unlock()

	if s.state != StateRunning {
		return ErrNotRunning
	}

	s.state = StatePaused
	return nil
}

func (s *Simulator) Resume() error {
	s.mu.Lock()
	defer s.mu.Unlock()

	if s.state != StatePaused {
		return ErrNotPaused
	}

	s.state = StateRunning
	return nil
}

func (s *Simulator) Stop() {
	s.mu.Lock()

	cancel := s.cancel
	done := s.done

	s.cancel = nil

	if s.state == StateRunning || s.state == StatePaused {
		s.state = StateStopped
	}

	s.mu.Unlock()

	if cancel != nil {
		cancel()
	}

	if done != nil {
		<-done
	}
}

func (s *Simulator) Snapshot() Snapshot {
	s.mu.RLock()
	defer s.mu.RUnlock()

	result := Snapshot{
		State:   s.state,
		Elapsed: s.elapsed.String(),
	}

	if s.hasPosition {
		position := s.lastPosition
		result.LastPosition = &position
	}

	return result
}

func (s *Simulator) Subscribe(ctx context.Context) <-chan Position {
	ch := make(chan Position, 1)

	s.mu.Lock()

	id := s.nextID
	s.nextID++

	s.subscribers[id] = ch

	if s.hasPosition {
		ch <- s.lastPosition
	}

	s.mu.Unlock()

	go func() {
		<-ctx.Done()

		s.mu.Lock()
		delete(s.subscribers, id)
		s.mu.Unlock()
	}()

	return ch
}

func (s *Simulator) run(ctx context.Context, done chan struct{}) {
	defer close(done)

	ticker := time.NewTicker(s.config.TickInterval)
	defer ticker.Stop()

	for {
		select {
		case <-ctx.Done():
			s.mu.Lock()

			if s.state == StateRunning || s.state == StatePaused {
				s.state = StateStopped
			}

			s.mu.Unlock()
			return

		case <-ticker.C:
			s.mu.Lock()

			if s.state != StateRunning {
				s.mu.Unlock()
				continue
			}

			s.elapsed += s.config.TickInterval
			s.sequence++

			position := positionAt(
				s.config,
				s.elapsed,
				s.sequence,
				time.Now(),
			)

			s.lastPosition = position

			if position.Phase == PhaseCompleted {
				s.state = StateCompleted
			}

			subscribers := s.subscribersLocked()
			completed := s.state == StateCompleted

			s.mu.Unlock()

			broadcast(subscribers, position)

			if completed {
				return
			}
		}
	}
}

func (s *Simulator) subscribersLocked() []chan Position {
	items := make([]chan Position, 0, len(s.subscribers))

	for _, ch := range s.subscribers {
		items = append(items, ch)
	}

	return items
}

func broadcast(subscribers []chan Position, position Position) {
	for _, ch := range subscribers {
		select {
		case ch <- position:
		default:
			select {
			case <-ch:
			default:
			}

			select {
			case ch <- position:
			default:
			}
		}
	}
}

func positionAt(
	cfg Config,
	elapsed time.Duration,
	sequence uint64,
	now time.Time,
) Position {
	startDistance := cfg.RadiusMeters + cfg.OutsideOffset

	approachDuration := time.Duration(
		startDistance / cfg.SpeedMetersPS * float64(time.Second),
	)

	exitStart := approachDuration + cfg.DwellDuration
	completion := exitStart + approachDuration

	var distance float64
	var phase Phase

	switch {
	case elapsed < approachDuration:
		distance = startDistance -
			cfg.SpeedMetersPS*elapsed.Seconds()
		phase = PhaseApproaching

	case elapsed < exitStart:
		distance = 0
		phase = PhaseDwelling

	case elapsed < completion:
		distance = cfg.SpeedMetersPS * (elapsed - exitStart).Seconds()
		phase = PhaseExiting

	default:
		distance = startDistance
		phase = PhaseCompleted
	}

	lat, lon := destinationPoint(
		cfg.CenterLatitude,
		cfg.CenterLongitude,
		cfg.BearingDegrees,
		distance,
	)

	return Position{
		Sequence:  sequence,
		Latitude:  lat,
		Longitude: lon,
		AccuracyM: cfg.AccuracyMeters,
		Phase:     phase,
		Timestamp: now.UTC(),
		Simulated: true,
	}
}

func destinationPoint(
	latitude, longitude, bearing, distance float64,
) (float64, float64) {
	const earthRadius = 6371008.8

	lat1 := latitude * math.Pi / 180
	lon1 := longitude * math.Pi / 180
	brng := bearing * math.Pi / 180
	angularDistance := distance / earthRadius

	lat2 := math.Asin(
		math.Sin(lat1)*math.Cos(angularDistance) +
			math.Cos(lat1)*math.Sin(angularDistance)*math.Cos(brng),
	)

	lon2 := lon1 + math.Atan2(
		math.Sin(brng)*math.Sin(angularDistance)*math.Cos(lat1),
		math.Cos(angularDistance)-math.Sin(lat1)*math.Sin(lat2),
	)

	return lat2 * 180 / math.Pi,
		lon2 * 180 / math.Pi
}
