package auth

import (
	"context"
	"crypto/rand"
	"encoding/base64"
	"errors"
	"fmt"
	"log/slog"
	"time"
	"unicode/utf8"

	"FB/internal/domain/identity"
)

var (
	ErrInvalidCredentials = errors.New("username or password not match")
	ErrLoginUnavailable   = errors.New("login service unavailable")
)

const (
	outcomeSuccess  = "success"
	outcomeRejected = "rejected"
	outcomeInternal = "internal_error"

	reasonSuccess                = "LOGIN_SUCCESS"
	reasonUsernameInvalid        = "USERNAME_INVALID"
	reasonUsernameValidator      = "USERNAME_VALIDATOR_ERROR"
	reasonUserNotFound           = "USER_NOT_FOUND"
	reasonRepositoryFailure      = "REPOSITORY_ERROR"
	reasonPasswordMismatch       = "PASSWORD_MISMATCH"
	reasonPasswordInput          = "PASSWORD_INPUT_INVALID"
	reasonPasswordInputValidator = "PASSWORD_INPUT_VALIDATOR_ERROR"
	reasonPasswordHash           = "PASSWORD_HASH_INVALID"
	reasonAccountInactive        = "ACCOUNT_NOT_ACTIVE"
	reasonDummyVerification      = "DUMMY_VERIFICATION_ERROR"
)

type UserRepository interface {
	FindByUsername(
		ctx context.Context,
		username string,
	) (identity.User, error)
}

type PasswordManager interface {
	Hash(plain string) (string, error)
	Verify(encoded, plain string) (bool, error)
}

type UsernamePolicy interface {
	ValidateUsername(input string) (bool, int, error)
}

type PasswordInputPolicy interface {
	ValidatePasswordInput(input string) (bool, int, error)
}

type LoginMetrics interface {
	RecordLogin(
		outcome string,
		reason string,
		total time.Duration,
		validation time.Duration,
		repository time.Duration,
		password time.Duration,
		normalize time.Duration,
	)
}

type LoginService struct {
	users         UserRepository
	passwords     PasswordManager
	usernames     UsernamePolicy
	passwordInput PasswordInputPolicy
	logger        *slog.Logger
	metrics       LoginMetrics
	dummyHash     string
}

func NewLoginService(
	users UserRepository,
	passwords PasswordManager,
	usernames UsernamePolicy,
	passwordInput PasswordInputPolicy,
	logger *slog.Logger,
	metrics LoginMetrics,
) (*LoginService, error) {
	if users == nil {
		return nil, errors.New("user repository is required")
	}
	if passwords == nil {
		return nil, errors.New("password manager is required")
	}
	if usernames == nil {
		return nil, errors.New("username validator is required")
	}
	if passwordInput == nil {
		return nil, errors.New("password input validator is required")
	}
	if logger == nil {
		logger = slog.Default()
	}

	dummySecret := make([]byte, 32)
	if _, err := rand.Read(dummySecret); err != nil {
		return nil, fmt.Errorf("generate dummy password: %w", err)
	}

	dummyHash, err := passwords.Hash(
		base64.RawURLEncoding.EncodeToString(dummySecret),
	)
	if err != nil {
		return nil, fmt.Errorf("create dummy password hash: %w", err)
	}

	return &LoginService{
		users:         users,
		passwords:     passwords,
		usernames:     usernames,
		passwordInput: passwordInput,
		logger:        logger,
		metrics:       metrics,
		dummyHash:     dummyHash,
	}, nil
}

func (s *LoginService) Authenticate(
	ctx context.Context,
	username string,
	plainPassword string,
) (result identity.User, retErr error) {
	started := time.Now()

	var (
		normalizationDuration time.Duration
		validationDuration    time.Duration
		repositoryDuration    time.Duration
		passwordDuration      time.Duration
		violationCount        int
	)

	outcome := outcomeInternal
	reason := reasonRepositoryFailure

	defer func() {
		totalDuration := time.Since(started)

		if s.metrics != nil {
			s.metrics.RecordLogin(
				outcome,
				reason,
				totalDuration,
				validationDuration,
				repositoryDuration,
				passwordDuration,
				normalizationDuration,
			)
		}

		s.logResult(
			ctx,
			outcome,
			reason,
			totalDuration,
			normalizationDuration,
			validationDuration,
			repositoryDuration,
			passwordDuration,
			len(username),
			utf8.RuneCountInString(username),
			violationCount,
			result.ID,
		)
	}()

	if plainPassword == "" {
		outcome = outcomeRejected
		reason = reasonPasswordInput
		return identity.User{}, ErrInvalidCredentials
	}

	normalizationStarted := time.Now()

	canonicalUsername := identity.NormalizeUsername(username)

	normalizationDuration = time.Since(normalizationStarted)

	validationStarted := time.Now()

	validUsername, violations, err :=
		s.usernames.ValidateUsername(canonicalUsername)

	validationDuration = time.Since(validationStarted)
	violationCount = violations

	if err != nil {
		reason = reasonUsernameValidator
		return identity.User{}, ErrLoginUnavailable
	}

	if !validUsername {
		passwordDuration, err = s.verifyDummy(plainPassword)
		if err != nil {
			reason = reasonDummyVerification
			return identity.User{}, ErrLoginUnavailable
		}

		outcome = outcomeRejected
		reason = reasonUsernameInvalid
		return identity.User{}, ErrInvalidCredentials
	}

	passwordValidationStarted := time.Now()

	validPasswordInput, _, err :=
		s.passwordInput.ValidatePasswordInput(plainPassword)

	validationDuration += time.Since(passwordValidationStarted)

	if err != nil {
		reason = reasonPasswordInputValidator
		return identity.User{}, ErrLoginUnavailable
	}

	if !validPasswordInput {
		passwordDuration, err = s.verifyDummy(plainPassword)
		if err != nil {
			reason = reasonDummyVerification
			return identity.User{}, ErrLoginUnavailable
		}

		outcome = outcomeRejected
		reason = reasonPasswordInput
		return identity.User{}, ErrInvalidCredentials
	}

	repositoryStarted := time.Now()

	user, err := s.users.FindByUsername(ctx, canonicalUsername)

	repositoryDuration = time.Since(repositoryStarted)

	if err != nil {
		if errors.Is(err, identity.ErrUserNotFound) {
			passwordDuration, err = s.verifyDummy(plainPassword)
			if err != nil {
				reason = reasonDummyVerification
				return identity.User{}, ErrLoginUnavailable
			}

			outcome = outcomeRejected
			reason = reasonUserNotFound
			return identity.User{}, ErrInvalidCredentials
		}

		reason = reasonRepositoryFailure
		return identity.User{}, ErrLoginUnavailable
	}

	passwordStarted := time.Now()

	matched, verifyErr := s.passwords.Verify(
		user.PasswordHash,
		plainPassword,
	)

	passwordDuration = time.Since(passwordStarted)

	if verifyErr != nil {
		reason = reasonPasswordHash
		return identity.User{}, ErrLoginUnavailable
	}

	if !matched {
		outcome = outcomeRejected
		reason = reasonPasswordMismatch
		return identity.User{}, ErrInvalidCredentials
	}

	if user.Status != identity.AccountStatusActive {
		outcome = outcomeRejected
		reason = reasonAccountInactive
		return identity.User{}, ErrInvalidCredentials
	}

	outcome = outcomeSuccess
	reason = reasonSuccess

	return user, nil
}

func (s *LoginService) verifyDummy(
	plain string,
) (time.Duration, error) {
	started := time.Now()

	_, err := s.passwords.Verify(s.dummyHash, plain)

	return time.Since(started), err
}

func (s *LoginService) logResult(
	ctx context.Context,
	outcome string,
	reason string,
	total time.Duration,
	normalization time.Duration,
	validation time.Duration,
	repository time.Duration,
	password time.Duration,
	usernameBytes int,
	usernameRunes int,
	violations int,
	userID string,
) {
	level := slog.LevelError
	event := "auth.login.failed"

	switch outcome {
	case outcomeSuccess:
		level = slog.LevelInfo
		event = "auth.login.succeeded"
	case outcomeRejected:
		level = slog.LevelWarn
		event = "auth.login.rejected"
	}

	attributes := []any{
		"component", "authentication",
		"outcome", outcome,
		"reason_code", reason,
		"username_length_bytes", usernameBytes,
		"username_length_runes", usernameRunes,
		"username_validation_violations", violations,
		"duration_ms", float64(total.Microseconds()) / 1000,
		"username_normalization_duration_ms", float64(normalization.Microseconds()) / 1000,
		"validation_duration_ms", float64(validation.Microseconds()) / 1000,
		"repository_duration_ms", float64(repository.Microseconds()) / 1000,
		"password_verification_duration_ms", float64(password.Microseconds()) / 1000,
	}

	if outcome == outcomeSuccess && userID != "" {
		attributes = append(attributes, "user_id", userID)
	}

	s.logger.Log(ctx, level, event, attributes...)
}
