package usecase

import (
	"bytes"
	"context"
	"crypto/sha256"
	"errors"
	"strings"
	"testing"
	"time"

	"FB/internal/location/domain"
	"FB/internal/platform/sanitizer"
)

const testAccessPointID = "55555555-5555-4555-8555-555555555555"
const testCodeID = "66666666-6666-4666-8666-666666666666"

type fakeLocationCodeRepository struct {
	createdHash   [32]byte
	resolvedHash  [32]byte
	createdExpiry *time.Time
	createdAt     time.Time
	created       domain.LocationCode
	resolution    domain.LocationCodeResolution
	revoked       domain.LocationCode

	createErr    error
	createErrors []error
	resolveErr   error
	revokeErr    error

	createCalls  int
	resolveCalls int
	revokeCalls  int
}

func (f *fakeLocationCodeRepository) CreateLocationCode(
	_ context.Context,
	accessPointID string,
	tokenHash [32]byte,
	expiresAt *time.Time,
	at time.Time,
) (domain.LocationCode, error) {
	f.createCalls++
	f.createdHash = tokenHash
	f.createdExpiry = expiresAt
	f.createdAt = at

	if f.createCalls <= len(f.createErrors) {
		if err := f.createErrors[f.createCalls-1]; err != nil {
			return domain.LocationCode{}, err
		}
	}

	if f.createErr != nil {
		return domain.LocationCode{}, f.createErr
	}

	if f.created.ID != "" {
		return f.created, nil
	}

	return domain.LocationCode{
		ID:            testCodeID,
		AccessPointID: accessPointID,
		Status:        domain.LocationCodeActive,
		ExpiresAt:     expiresAt,
		CreatedAt:     at,
	}, nil
}

func (f *fakeLocationCodeRepository) ResolveLocationCode(
	_ context.Context,
	tokenHash [32]byte,
	_ time.Time,
) (domain.LocationCodeResolution, error) {
	f.resolveCalls++
	f.resolvedHash = tokenHash

	if f.resolveErr != nil {
		return domain.LocationCodeResolution{}, f.resolveErr
	}

	return f.resolution, nil
}

func (f *fakeLocationCodeRepository) RevokeLocationCode(
	_ context.Context,
	codeID string,
	at time.Time,
) (domain.LocationCode, error) {
	f.revokeCalls++

	if f.revokeErr != nil {
		return domain.LocationCode{}, f.revokeErr
	}

	if f.revoked.ID != "" {
		return f.revoked, nil
	}

	return domain.LocationCode{
		ID:        codeID,
		Status:    domain.LocationCodeRevoked,
		RevokedAt: &at,
	}, nil
}

func newLocationCodeTestValidator(t *testing.T) *sanitizer.Validator {
	t.Helper()

	validator, err := sanitizer.New(sanitizer.DefaultProfiles())
	if err != nil {
		t.Fatal(err)
	}

	return validator
}

func newLocationCodeTestService(
	t *testing.T,
	repo *fakeLocationCodeRepository,
) *LocationCodeService {
	t.Helper()

	service, err := NewLocationCodeService(
		repo,
		24*time.Hour,
		newLocationCodeTestValidator(t),
	)
	if err != nil {
		t.Fatal(err)
	}

	service.now = func() time.Time {
		return time.Date(
			2026, time.December, 7,
			10, 0, 0, 0,
			time.UTC,
		)
	}

	service.random = bytes.NewReader(
		bytes.Repeat([]byte{0xAB}, 64),
	)

	return service
}

func TestGenerateLocationCode(t *testing.T) {
	random := bytes.NewReader([]byte{
		252, 253, 254, 255,
		0, 1, 2, 3, 4, 5, 6, 7,
	})

	code, err := generateLocationCode(random)
	if err != nil {
		t.Fatal(err)
	}

	if code != "ABCDEFGH" {
		t.Fatalf("code = %q, want ABCDEFGH", code)
	}
}

func TestIssueLocationCode(t *testing.T) {
	repo := &fakeLocationCodeRepository{}
	service := newLocationCodeTestService(t, repo)

	result, err := service.Issue(context.Background(), testAccessPointID)
	if err != nil {
		t.Fatal(err)
	}

	if len(result.Code) != locationCodeLength {
		t.Fatalf(
			"code length = %d, want %d",
			len(result.Code),
			locationCodeLength,
		)
	}

	if strings.Trim(result.Code, locationCodeAlphabet) != "" {
		t.Fatalf("code contains unsupported characters: %q", result.Code)
	}

	if result.Code != strings.ToUpper(result.Code) {
		t.Fatal("issued code must be uppercase")
	}

	expectedHash := sha256.Sum256([]byte(result.Code))

	if repo.createdHash != expectedHash {
		t.Fatal("repository received incorrect token hash")
	}

	if result.Record.Status != domain.LocationCodeActive {
		t.Fatalf("status = %q, want ACTIVE", result.Record.Status)
	}

	expectedExpiry := time.Date(
		2026, time.December, 8,
		10, 0, 0, 0,
		time.UTC,
	)

	if result.Record.ExpiresAt == nil ||
		!result.Record.ExpiresAt.Equal(expectedExpiry) {
		t.Fatal("unexpected code expiration")
	}

	if repo.createCalls != 1 {
		t.Fatalf("create calls = %d, want 1", repo.createCalls)
	}
}

func TestIssueLocationCodeRetriesHashCollision(t *testing.T) {
	repo := &fakeLocationCodeRepository{
		createErrors: []error{
			domain.ErrConflict,
		},
	}

	service := newLocationCodeTestService(t, repo)

	randomBytes := append(
		bytes.Repeat([]byte{0xAB}, locationCodeLength),
		bytes.Repeat([]byte{0xAC}, locationCodeLength)...,
	)
	service.random = bytes.NewReader(randomBytes)

	result, err := service.Issue(context.Background(), testAccessPointID)
	if err != nil {
		t.Fatal(err)
	}

	if repo.createCalls != 2 {
		t.Fatalf("create calls = %d, want 2", repo.createCalls)
	}

	if result.Code != "22222222" {
		t.Fatalf("code = %q, want 22222222", result.Code)
	}

	if repo.createdHash != sha256.Sum256([]byte(result.Code)) {
		t.Fatal("repository received incorrect hash after retry")
	}
}

func TestIssueLocationCodeStopsAfterRepeatedCollisions(t *testing.T) {
	repo := &fakeLocationCodeRepository{
		createErrors: []error{
			domain.ErrConflict,
			domain.ErrConflict,
			domain.ErrConflict,
			domain.ErrConflict,
			domain.ErrConflict,
		},
	}

	service := newLocationCodeTestService(t, repo)

	_, err := service.Issue(context.Background(), testAccessPointID)

	if !errors.Is(err, domain.ErrConflict) {
		t.Fatalf("error = %v, want domain.ErrConflict", err)
	}

	if repo.createCalls != locationCodeIssueAttempts {
		t.Fatalf(
			"create calls = %d, want %d",
			repo.createCalls,
			locationCodeIssueAttempts,
		)
	}
}

func TestIssueLocationCodeRejectsInvalidAccessPoint(t *testing.T) {
	repo := &fakeLocationCodeRepository{}
	service := newLocationCodeTestService(t, repo)

	_, err := service.Issue(context.Background(), "invalid")
	if err == nil {
		t.Fatal("expected invalid access point error")
	}

	if !errors.Is(err, domain.ErrInvalid) {
		t.Fatalf("error = %v, want domain.ErrInvalid", err)
	}

	if repo.createCalls != 0 {
		t.Fatal("repository should not be called")
	}
}

func TestIssueLocationCodePropagatesRepositoryError(t *testing.T) {
	repo := &fakeLocationCodeRepository{
		createErr: errors.New("database unavailable"),
	}
	service := newLocationCodeTestService(t, repo)

	_, err := service.Issue(context.Background(), testAccessPointID)
	if err == nil {
		t.Fatal("expected repository error")
	}
}

func TestResolveLocationCode(t *testing.T) {
	repo := &fakeLocationCodeRepository{
		resolution: domain.LocationCodeResolution{
			CodeID:          testCodeID,
			AccessPointID:   testAccessPointID,
			AccessPointName: "Main Entrance",
			AccessType:      "QR",
			LocationID:      testLocationID,
			LocationName:    "FIXBACK Integrated Location",
			LocationType:    domain.LocationZone,
		},
	}

	service := newLocationCodeTestService(t, repo)

	issued, err := service.Issue(context.Background(), testAccessPointID)
	if err != nil {
		t.Fatal(err)
	}

	result, err := service.Resolve(
		context.Background(),
		strings.ToLower(issued.Code),
	)
	if err != nil {
		t.Fatal(err)
	}

	expectedHash := sha256.Sum256([]byte(issued.Code))

	if repo.resolvedHash != expectedHash {
		t.Fatal("resolver received incorrect token hash")
	}

	if result.LocationID != testLocationID {
		t.Fatalf(
			"location ID = %q, want %q",
			result.LocationID,
			testLocationID,
		)
	}

	if result.LocationName != "FIXBACK Integrated Location" {
		t.Fatalf("unexpected location name: %q", result.LocationName)
	}
}

func TestResolveLocationCodeAcceptsAllAlphanumericCharacters(t *testing.T) {
	repo := &fakeLocationCodeRepository{}
	service := newLocationCodeTestService(t, repo)

	input := "0O1IL234"

	_, err := service.Resolve(context.Background(), input)
	if err != nil {
		t.Fatal(err)
	}

	expectedHash := sha256.Sum256([]byte(input))

	if repo.resolvedHash != expectedHash {
		t.Fatal("resolver did not normalize and hash the input correctly")
	}

	if repo.resolveCalls != 1 {
		t.Fatalf("resolve calls = %d, want 1", repo.resolveCalls)
	}
}

func TestResolveLocationCodeReturnsBatchedViolations(t *testing.T) {
	repo := &fakeLocationCodeRepository{}
	service := newLocationCodeTestService(t, repo)

	_, err := service.Resolve(context.Background(), "AB !")
	if err == nil {
		t.Fatal("expected validation error")
	}

	var validationErr *LocationCodeValidationError
	if !errors.As(err, &validationErr) {
		t.Fatalf("error type = %T, want LocationCodeValidationError", err)
	}

	if !errors.Is(err, domain.ErrInvalid) {
		t.Fatalf("error = %v, want domain.ErrInvalid", err)
	}

	if validationErr.TotalViolations <= 1 {
		t.Fatalf(
			"total violations = %d, want multiple violations",
			validationErr.TotalViolations,
		)
	}

	if len(validationErr.Violations) <= 1 {
		t.Fatalf(
			"violations = %+v, want multiple violation categories",
			validationErr.Violations,
		)
	}

	if repo.resolveCalls != 0 {
		t.Fatal("invalid code must not reach repository")
	}
}

func TestResolveLocationCodeRejectsMalformedInput(t *testing.T) {
	repo := &fakeLocationCodeRepository{}
	service := newLocationCodeTestService(t, repo)

	tests := []struct {
		name  string
		input string
	}{
		{name: "empty"},
		{name: "too short", input: "ABC123"},
		{name: "too long", input: "ABCDE1234"},
		{name: "invalid alphabet", input: "ABCD123!"},
		{name: "leading whitespace", input: " ABCDEFG"},
		{name: "trailing whitespace", input: "ABCDEFG "},
		{name: "internal whitespace", input: "ABC DEFG"},
		{name: "unicode", input: "ABCDEFGé"},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			_, err := service.Resolve(context.Background(), tt.input)

			if !errors.Is(err, domain.ErrInvalid) {
				t.Fatalf("error = %v, want domain.ErrInvalid", err)
			}

			var validationErr *LocationCodeValidationError
			if !errors.As(err, &validationErr) {
				t.Fatalf(
					"error type = %T, want LocationCodeValidationError",
					err,
				)
			}

			if validationErr.TotalViolations == 0 {
				t.Fatal("expected at least one violation")
			}
		})
	}

	if repo.resolveCalls != 0 {
		t.Fatal("invalid codes must not reach the repository")
	}
}

func TestResolveLocationCodePropagatesNotFound(t *testing.T) {
	repo := &fakeLocationCodeRepository{
		resolveErr: domain.ErrNotFound,
	}
	service := newLocationCodeTestService(t, repo)

	_, err := service.Resolve(context.Background(), "ABCDEFGH")

	if !errors.Is(err, domain.ErrNotFound) {
		t.Fatalf("error = %v, want domain.ErrNotFound", err)
	}
}

func TestRevokeLocationCode(t *testing.T) {
	repo := &fakeLocationCodeRepository{}
	service := newLocationCodeTestService(t, repo)

	result, err := service.Revoke(context.Background(), testCodeID)
	if err != nil {
		t.Fatal(err)
	}

	if result.Status != domain.LocationCodeRevoked {
		t.Fatalf("status = %q, want REVOKED", result.Status)
	}

	if result.RevokedAt == nil {
		t.Fatal("revoked_at must be populated")
	}

	if repo.revokeCalls != 1 {
		t.Fatalf("revoke calls = %d, want 1", repo.revokeCalls)
	}
}

func TestRevokeLocationCodeRejectsInvalidID(t *testing.T) {
	repo := &fakeLocationCodeRepository{}
	service := newLocationCodeTestService(t, repo)

	_, err := service.Revoke(context.Background(), "invalid")

	if !errors.Is(err, domain.ErrInvalid) {
		t.Fatalf("error = %v, want domain.ErrInvalid", err)
	}

	if repo.revokeCalls != 0 {
		t.Fatal("repository should not be called")
	}
}

func TestNewLocationCodeServiceRejectsInvalidConfiguration(t *testing.T) {
	validator := newLocationCodeTestValidator(t)
	repo := &fakeLocationCodeRepository{}

	if _, err := NewLocationCodeService(nil, time.Hour, validator); !errors.Is(err, domain.ErrInvalid) {
		t.Fatalf("nil repository error = %v", err)
	}

	if _, err := NewLocationCodeService(repo, 0, validator); !errors.Is(err, domain.ErrInvalid) {
		t.Fatalf("zero TTL error = %v", err)
	}

	if _, err := NewLocationCodeService(repo, time.Hour, nil); !errors.Is(err, domain.ErrInvalid) {
		t.Fatalf("nil validator error = %v", err)
	}
}
