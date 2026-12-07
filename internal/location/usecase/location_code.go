package usecase

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"errors"
	"fmt"
	"io"
	"time"

	"FB/internal/location/domain"
	"FB/internal/platform/sanitizer"
)

const (
	locationCodeLength         = 6
	locationCodeAlphabet       = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
	locationCodeRandomLimit    = 252
	locationCodeMaxRandomReads = locationCodeLength * 4
	locationCodeIssueAttempts  = 5
)

type LocationCodeService struct {
	repository domain.LocationCodeRepository
	validator  *sanitizer.Validator
	ttl        time.Duration
	random     io.Reader
	now        func() time.Time
}

type IssuedLocationCode struct {
	Code   string              `json:"code"`
	Record domain.LocationCode `json:"record"`
}

type LocationCodeViolation struct {
	Cause    string `json:"cause"`
	Contains int    `json:"contains"`
}

type LocationCodeValidationError struct {
	TotalViolations int
	Violations      []LocationCodeViolation
}

func (e *LocationCodeValidationError) Error() string {
	return "location code validation failed"
}

func (e *LocationCodeValidationError) Unwrap() error {
	return domain.ErrInvalid
}

func NewLocationCodeService(
	repository domain.LocationCodeRepository,
	ttl time.Duration,
	validator *sanitizer.Validator,
) (*LocationCodeService, error) {
	if repository == nil {
		return nil, fmt.Errorf(
			"%w: location code repository is required",
			domain.ErrInvalid,
		)
	}

	if ttl <= 0 {
		return nil, fmt.Errorf(
			"%w: location code TTL must be positive",
			domain.ErrInvalid,
		)
	}

	if validator == nil {
		return nil, fmt.Errorf(
			"%w: location code validator is required",
			domain.ErrInvalid,
		)
	}

	return &LocationCodeService{
		repository: repository,
		validator:  validator,
		ttl:        ttl,
		random:     rand.Reader,
		now:        time.Now,
	}, nil
}

// Issue creates a six-character uppercase alphanumeric location code.
//
// The plaintext code is returned once and must not be persisted or logged.
// This operation must only be exposed through a trusted administrative flow.
func (s *LocationCodeService) Issue(
	ctx context.Context,
	accessPointID string,
) (IssuedLocationCode, error) {
	if err := requireUUID(accessPointID, "access_point_id"); err != nil {
		return IssuedLocationCode{}, err
	}

	now := s.now().UTC()
	expiresAt := now.Add(s.ttl)

	var lastCollision error

	for attempt := 0; attempt < locationCodeIssueAttempts; attempt++ {
		token, err := generateLocationCode(s.random)
		if err != nil {
			return IssuedLocationCode{}, fmt.Errorf(
				"generate location code: %w",
				err,
			)
		}

		tokenHash := sha256.Sum256([]byte(token))

		record, err := s.repository.CreateLocationCode(
			ctx,
			accessPointID,
			tokenHash,
			&expiresAt,
			now,
		)
		if err != nil {
			if errors.Is(err, domain.ErrConflict) {
				lastCollision = err
				continue
			}

			return IssuedLocationCode{}, fmt.Errorf(
				"create location code: %w",
				err,
			)
		}

		if record.AccessPointID != accessPointID ||
			record.Status != domain.LocationCodeActive {
			return IssuedLocationCode{}, fmt.Errorf(
				"%w: invalid created location code record",
				domain.ErrConflict,
			)
		}

		return IssuedLocationCode{
			Code:   token,
			Record: record,
		}, nil
	}

	return IssuedLocationCode{}, fmt.Errorf(
		"create location code after %d attempts: %w",
		locationCodeIssueAttempts,
		lastCollision,
	)
}

// Resolve normalizes ASCII lowercase characters before validation.
// Whitespace and unsupported characters are preserved for GTSGE validation.
func (s *LocationCodeService) Resolve(
	ctx context.Context,
	input string,
) (domain.LocationCodeResolution, error) {
	token := normalizeLocationCode(input)

	validation, err := s.validator.Validate(
		sanitizer.ProfileAlphaNumericCode6,
		token,
	)
	if err != nil {
		return domain.LocationCodeResolution{}, fmt.Errorf(
			"validate location code: %w",
			err,
		)
	}

	if !validation.Valid {
		violations := make(
			[]LocationCodeViolation,
			0,
			len(validation.Violations),
		)

		for _, violation := range validation.Violations {
			violations = append(violations, LocationCodeViolation{
				Cause:    violation.Cause,
				Contains: violation.Contains,
			})
		}

		return domain.LocationCodeResolution{}, &LocationCodeValidationError{
			TotalViolations: validation.TotalViolations,
			Violations:      violations,
		}
	}

	tokenHash := sha256.Sum256([]byte(token))

	result, err := s.repository.ResolveLocationCode(
		ctx,
		tokenHash,
		s.now().UTC(),
	)
	if err != nil {
		return domain.LocationCodeResolution{}, fmt.Errorf(
			"resolve location code: %w",
			err,
		)
	}

	return result, nil
}

// normalizeLocationCode converts ASCII lowercase letters to uppercase.
// It intentionally preserves whitespace, symbols, and non-ASCII bytes.
func normalizeLocationCode(input string) string {
	normalized := []byte(input)

	for index := range normalized {
		if normalized[index] >= 'a' && normalized[index] <= 'z' {
			normalized[index] -= 'a' - 'A'
		}
	}

	return string(normalized)
}

// Revoke disables an active code permanently.
func (s *LocationCodeService) Revoke(
	ctx context.Context,
	codeID string,
) (domain.LocationCode, error) {
	if err := requireUUID(codeID, "location_code_id"); err != nil {
		return domain.LocationCode{}, err
	}

	record, err := s.repository.RevokeLocationCode(
		ctx,
		codeID,
		s.now().UTC(),
	)
	if err != nil {
		return domain.LocationCode{}, fmt.Errorf(
			"revoke location code: %w",
			err,
		)
	}

	if record.Status != domain.LocationCodeRevoked ||
		record.RevokedAt == nil {
		return domain.LocationCode{}, fmt.Errorf(
			"%w: invalid revoked location code record",
			domain.ErrConflict,
		)
	}

	return record, nil
}

func generateLocationCode(random io.Reader) (string, error) {
	if random == nil {
		return "", errors.New("random source is nil")
	}

	var code [locationCodeLength]byte
	var randomByte [1]byte

	reads := 0

	for index := range code {
		for {
			if reads >= locationCodeMaxRandomReads {
				return "", errors.New("random source rejected too many bytes")
			}

			if _, err := io.ReadFull(random, randomByte[:]); err != nil {
				return "", fmt.Errorf("read random bytes: %w", err)
			}

			reads++

			value := randomByte[0]

			// 252 is divisible by 36, avoiding modulo bias.
			if int(value) >= locationCodeRandomLimit {
				continue
			}

			code[index] = locationCodeAlphabet[int(value)%len(locationCodeAlphabet)]
			break
		}
	}

	return string(code[:]), nil
}
