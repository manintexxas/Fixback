package auth

import (
	"context"
	"errors"
	"log/slog"
	"time"

	"FB/internal/domain/identity"
	domainregistration "FB/internal/domain/registration"
)

// RegistrationRepository is implemented by the persistence adapter.
//
// CreateWithGrant MUST perform the following operations in ONE
// database transaction:
//
//  1. Lock the registration grant using Grant.ID.
//  2. Verify the persisted digest matches Grant.Digest.
//  3. Verify the persisted email matches Grant.Email.
//  4. Verify status = ACTIVE.
//  5. Verify expires_at > database clock.
//  6. Insert the user with the verified email.
//
// IMPORTANT:
//
// Migration 000012 already installs an AFTER INSERT trigger on users.
// That trigger automatically consumes the active grant.
//
// Therefore, this repository MUST NOT manually consume the grant
// before inserting the user.
//
// The repository must allow the database trigger to consume it.
// Any failure must roll back both the user insertion and grant consumption.
type RegistrationRepository interface {
	CreateWithGrant(
		ctx context.Context,
		command CreateRegisteredAccountCommand,
	) (identity.User, error)
}

// PasswordHasher only needs the Hash operation.
// Argon2id implements this interface.
type RegistrationPasswordHasher interface {
	Hash(plain string) (string, error)
}

// RegistrationUsernamePolicy is implemented by the FIXBACK
// sanitizer adapter.
type RegistrationUsernamePolicy interface {
	ValidateUsername(input string) (bool, int, error)
}

// RegistrationPasswordPolicy validates password creation rules.
type RegistrationPasswordPolicy interface {
	ValidateNewPassword(input string) (bool, int, error)
}

// RegistrationGrantAuthorizer is implemented by RegistrationGrantService.
type RegistrationGrantAuthorizer interface {
	Authorize(
		ctx context.Context,
		rawToken string,
		email string,
	) (RegistrationGrantAuthorization, error)
}

type RegistrationRequest struct {
	Email      string
	GrantToken string
	Username   string
	Password   string
}

// CreateRegisteredAccountCommand is an internal persistence command.
//
// Email and grant proof must originate from the grant authorization.
// The repository must independently validate that proof against
// persisted database state.
type CreateRegisteredAccountCommand struct {
	Username        string
	Email           string
	PasswordHash    string
	EmailVerifiedAt time.Time

	Grant RegistrationGrantAuthorization
}

type RegistrationService struct {
	repository      RegistrationRepository
	grants          RegistrationGrantAuthorizer
	passwords       RegistrationPasswordHasher
	usernames       RegistrationUsernamePolicy
	passwordsPolicy RegistrationPasswordPolicy

	logger *slog.Logger
	now    func() time.Time
}

func NewRegistrationService(
	repository RegistrationRepository,
	grants RegistrationGrantAuthorizer,
	passwords RegistrationPasswordHasher,
	usernames RegistrationUsernamePolicy,
	passwordPolicy RegistrationPasswordPolicy,
	logger *slog.Logger,
) (*RegistrationService, error) {
	if repository == nil {
		return nil, errors.New("registration repository is required")
	}

	if grants == nil {
		return nil, errors.New("registration grant authorizer is required")
	}

	if passwords == nil {
		return nil, errors.New("registration password hasher is required")
	}

	if usernames == nil {
		return nil, errors.New("registration username validator is required")
	}

	if passwordPolicy == nil {
		return nil, errors.New("registration password validator is required")
	}

	if logger == nil {
		logger = slog.Default()
	}

	return &RegistrationService{
		repository:      repository,
		grants:          grants,
		passwords:       passwords,
		usernames:       usernames,
		passwordsPolicy: passwordPolicy,
		logger:          logger,
		now:             time.Now,
	}, nil
}

// Register creates a new account using a verified Registration Grant.
//
// Password confirmation is intentionally not part of this request.
// Matching password and confirmation fields belongs to frontend validation.
//
// The supplied email is normalized and used only to confirm that the
// Registration Grant belongs to the expected email identity.
// The repository receives the email returned by grant authorization.
func (s *RegistrationService) Register(
	ctx context.Context,
	request RegistrationRequest,
) (identity.User, error) {
	if err := ctx.Err(); err != nil {
		return identity.User{}, err
	}

	// ------------------------------------------------------------
	// 1. Normalize identities
	// ------------------------------------------------------------

	email := identity.NormalizeEmail(request.Email)
	username := identity.NormalizeUsername(request.Username)

	if email == "" ||
		identity.ValidateEmailSyntax(email) != nil {
		return identity.User{},
			domainregistration.ErrInvalidRegistrationRequest
	}

	// ------------------------------------------------------------
	// 2. Validate username
	// ------------------------------------------------------------

	validUsername, usernameViolations, err :=
		s.usernames.ValidateUsername(username)

	if err != nil {
		return identity.User{}, s.unavailable(
			ctx,
			"auth.registration.username_validation_failed",
			"REGISTRATION_USERNAME_VALIDATOR_ERROR",
		)
	}

	if !validUsername {
		s.logger.WarnContext(
			ctx,
			"auth.registration.rejected",
			"reason_code", "REGISTRATION_USERNAME_INVALID",
			"validation_violations", usernameViolations,
		)

		return identity.User{},
			domainregistration.ErrInvalidUsername
	}

	// ------------------------------------------------------------
	// 3. Validate password creation policy
	// ------------------------------------------------------------

	validPassword, passwordViolations, err :=
		s.passwordsPolicy.ValidateNewPassword(request.Password)

	if err != nil {
		return identity.User{}, s.unavailable(
			ctx,
			"auth.registration.password_validation_failed",
			"REGISTRATION_PASSWORD_VALIDATOR_ERROR",
		)
	}

	if !validPassword {
		s.logger.WarnContext(
			ctx,
			"auth.registration.rejected",
			"reason_code", "REGISTRATION_PASSWORD_INVALID",
			"validation_violations", passwordViolations,
		)

		return identity.User{},
			domainregistration.ErrInvalidPassword
	}

	if err := ctx.Err(); err != nil {
		return identity.User{}, err
	}

	// ------------------------------------------------------------
	// 4. Authorize Registration Grant
	// ------------------------------------------------------------

	authorization, err := s.grants.Authorize(
		ctx,
		request.GrantToken,
		email,
	)
	if err != nil {
		return identity.User{}, mapRegistrationGrantError(
			ctx,
			s.logger,
			err,
		)
	}

	// Do not trust the authorization object without checking
	// its basic integrity.
	if !validUUID(authorization.GrantID) ||
		authorization.Email != email ||
		len(authorization.Digest) != 32 ||
		authorization.ExpiresAt.IsZero() {
		return identity.User{}, s.unavailable(
			ctx,
			"auth.registration.grant_integrity_failed",
			"REGISTRATION_GRANT_INTEGRITY_FAILED",
		)
	}

	now := s.now().UTC()

	if !now.Before(authorization.ExpiresAt) {
		return identity.User{},
			domainregistration.ErrGrantExpired
	}

	if err := ctx.Err(); err != nil {
		return identity.User{}, err
	}

	// ------------------------------------------------------------
	// 5. Hash password
	// ------------------------------------------------------------

	// Hash the exact password bytes.
	// Never trim or normalize passwords.
	passwordHash, err := s.passwords.Hash(request.Password)
	if err != nil {
		return identity.User{}, s.unavailable(
			ctx,
			"auth.registration.password_hash_failed",
			"REGISTRATION_PASSWORD_HASH_FAILED",
		)
	}

	if passwordHash == "" {
		return identity.User{}, s.unavailable(
			ctx,
			"auth.registration.password_hash_invalid",
			"REGISTRATION_PASSWORD_HASH_INVALID",
		)
	}

	if err := ctx.Err(); err != nil {
		return identity.User{}, err
	}

	// ------------------------------------------------------------
	// 6. Create account
	// ------------------------------------------------------------

	command := CreateRegisteredAccountCommand{
		Username:        username,
		Email:           authorization.Email,
		PasswordHash:    passwordHash,
		EmailVerifiedAt: now,
		Grant: RegistrationGrantAuthorization{
			GrantID:   authorization.GrantID,
			Email:     authorization.Email,
			Digest:    append([]byte(nil), authorization.Digest...),
			ExpiresAt: authorization.ExpiresAt,
		},
	}

	user, err := s.repository.CreateWithGrant(
		ctx,
		command,
	)
	if err != nil {
		return identity.User{},
			s.mapRepositoryError(ctx, err)
	}

	// ------------------------------------------------------------
	// 7. Validate persistence result
	// ------------------------------------------------------------

	if !validUUID(user.ID) ||
		user.Username != username ||
		user.Status != identity.AccountStatusActive {
		return identity.User{}, s.unavailable(
			ctx,
			"auth.registration.persistence_integrity_failed",
			"REGISTRATION_PERSISTENCE_INTEGRITY_FAILED",
		)
	}

	// Password hash must not escape the registration service.
	user.PasswordHash = ""

	s.logger.InfoContext(
		ctx,
		"auth.registration.created",
		"user_id", user.ID,
	)

	return user, nil
}

func mapRegistrationGrantError(
	ctx context.Context,
	logger *slog.Logger,
	err error,
) error {
	switch {
	case errors.Is(err, domainregistration.ErrInvalidGrantRequest):
		return err

	case errors.Is(err, domainregistration.ErrGrantNotFound):
		return err

	case errors.Is(err, domainregistration.ErrGrantSourceNotVerified):
		return err

	case errors.Is(err, domainregistration.ErrGrantAlreadyActive):
		return err

	case errors.Is(err, domainregistration.ErrGrantConsumed):
		return err

	case errors.Is(err, domainregistration.ErrGrantExpired):
		return err

	case errors.Is(err, domainregistration.ErrGrantRevoked):
		return err

	case errors.Is(err, domainregistration.ErrGrantConflict):
		return err

	case errors.Is(err, domainregistration.ErrGrantUnavailable):
		return err
	}

	if ctxErr := ctx.Err(); ctxErr != nil {
		return ctxErr
	}

	logger.ErrorContext(
		ctx,
		"auth.registration.grant_authorization_failed",
		"reason_code", "REGISTRATION_GRANT_AUTHORIZATION_ERROR",
	)

	return domainregistration.ErrRegistrationUnavailable
}

func (s *RegistrationService) mapRepositoryError(
	ctx context.Context,
	err error,
) error {
	switch {
	case errors.Is(err, domainregistration.ErrUsernameAlreadyTaken):
		return domainregistration.ErrUsernameAlreadyTaken

	case errors.Is(err, domainregistration.ErrEmailAlreadyRegistered):
		return domainregistration.ErrEmailAlreadyRegistered

	case errors.Is(err, domainregistration.ErrGrantNotFound):
		return domainregistration.ErrGrantNotFound

	case errors.Is(err, domainregistration.ErrGrantConsumed):
		return domainregistration.ErrGrantConsumed

	case errors.Is(err, domainregistration.ErrGrantExpired):
		return domainregistration.ErrGrantExpired

	case errors.Is(err, domainregistration.ErrGrantRevoked):
		return domainregistration.ErrGrantRevoked

	case errors.Is(err, domainregistration.ErrGrantConflict):
		return domainregistration.ErrGrantConflict
	}

	if ctxErr := ctx.Err(); ctxErr != nil {
		return ctxErr
	}

	if isContextTermination(err) {
		return err
	}

	s.logger.ErrorContext(
		ctx,
		"auth.registration.create_failed",
		"reason_code", "REGISTRATION_REPOSITORY_ERROR",
	)

	return domainregistration.ErrRegistrationUnavailable
}

func (s *RegistrationService) unavailable(
	ctx context.Context,
	event string,
	reasonCode string,
) error {
	s.logger.ErrorContext(
		ctx,
		event,
		"reason_code", reasonCode,
	)

	return domainregistration.ErrRegistrationUnavailable
}
