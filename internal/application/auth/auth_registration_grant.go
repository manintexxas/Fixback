package auth

import (
	"context"
	"crypto/hmac"
	"errors"
	"log/slog"
	"time"

	domainregistration "FB/internal/domain/registration"
	"FB/internal/domain/identity"
)

type RegistrationGrantRepository interface {
	// CreateFromVerifiedChallenge must perform the following operations
	// in ONE database transaction:
	//
	// 1. Lock the OTP challenge.
	// 2. Validate that it belongs to REGISTRATION.
	// 3. Validate that user_id IS NULL.
	// 4. Validate that the challenge was successfully verified.
	// 5. Validate verified_at <= expires_at.
	// 6. Transition VERIFIED -> CONSUMED.
	// 7. Insert the ACTIVE registration grant.
	//
	// If the challenge is already CONSUMED, the repository must support
	// idempotent recovery:
	// - Find the existing grant using challenge_id.
	// - Compare its digest against the supplied digest.
	// - Return the existing ACTIVE grant when the digest matches.
	// - Never create a second grant for the same challenge.
	//
	// The repository must return the persisted grant, including its
	// canonical email and original expiration timestamp.
	CreateFromVerifiedChallenge(
		ctx context.Context,
		command CreateRegistrationGrantCommand,
	) (domainregistration.Grant, error)

	// FindByDigest returns the grant associated with the supplied
	// digest, including ACTIVE grants whose expiration time has passed.
	//
	// Terminal grants have no digest and must not be returned.
	FindByDigest(
		ctx context.Context,
		digest []byte,
	) (domainregistration.Grant, error)

	// Expire transitions an eligible ACTIVE grant to EXPIRED.
	//
	// The operation must be safe under concurrent calls.
	Expire(
		ctx context.Context,
		grantID string,
		now time.Time,
	) error

	// Revoke transitions an eligible ACTIVE grant to REVOKED.
	//
	// The operation must clear grant_digest and preserve the
	// database lifecycle constraints.
	Revoke(
		ctx context.Context,
		grantID string,
		now time.Time,
	) error
}

// CreateRegistrationGrantCommand is an internal command passed to
// the persistence adapter.
//
// Email is intentionally not supplied by the caller.
// The repository must resolve it from the persisted OTP challenge.
type CreateRegistrationGrantCommand struct {
	ID          string
	ChallengeID string
	Digest      []byte

	IssuedAt  time.Time
	ExpiresAt time.Time
}

// RegistrationGrantTokenManager handles opaque grant token generation
// and digest calculation.
//
// Generate must be deterministic for the same challenge ID.
// Digest must validate the token format before calculating its digest.
type RegistrationGrantTokenManager interface {
	Generate(challengeID string) (string, error)
	Digest(rawToken string) ([]byte, error)
}

type RegistrationGrantConfig struct {
	TTL time.Duration
}

// RegistrationGrantCredential contains the raw token returned to
// the caller exactly as needed for the registration flow.
//
// Do not log this value or persist it.
type RegistrationGrantCredential struct {
	Token     string
	ExpiresAt time.Time
	ServerNow time.Time
}

// RegistrationGrantAuthorization is an internal authorization proof
// passed from the grant service to the registration application service.
//
// Digest is not the raw grant token. The registration persistence
// operation must independently verify this digest under a transaction.
type RegistrationGrantAuthorization struct {
	GrantID   string
	Email     string
	Digest    []byte
	ExpiresAt time.Time
}

type RegistrationGrantService struct {
	repository RegistrationGrantRepository
	tokens     RegistrationGrantTokenManager
	config     RegistrationGrantConfig
	logger     *slog.Logger
	now        func() time.Time
}

func NewRegistrationGrantService(
	repository RegistrationGrantRepository,
	tokens RegistrationGrantTokenManager,
	config RegistrationGrantConfig,
	logger *slog.Logger,
) (*RegistrationGrantService, error) {
	if repository == nil {
		return nil, errors.New("registration grant repository is required")
	}

	if tokens == nil {
		return nil, errors.New("registration grant token manager is required")
	}

	if config.TTL <= 0 {
		return nil, errors.New("registration grant TTL must be greater than zero")
	}

	if logger == nil {
		logger = slog.Default()
	}

	return &RegistrationGrantService{
		repository: repository,
		tokens:     tokens,
		config:     config,
		logger:     logger,
		now:        time.Now,
	}, nil
}

// Issue creates or recovers the registration grant associated with
// a successfully verified OTP challenge.
//
// The repository is responsible for validating the persisted challenge.
// A caller-supplied challenge ID alone must never be enough to create
// a grant for an unverified challenge.
func (s *RegistrationGrantService) Issue(
	ctx context.Context,
	challengeID string,
) (RegistrationGrantCredential, error) {
	if err := ctx.Err(); err != nil {
		return RegistrationGrantCredential{}, err
	}

	if !validUUID(challengeID) {
		return RegistrationGrantCredential{}, domainregistration.ErrInvalidGrantRequest
	}

	now := s.now().UTC()

	token, err := s.tokens.Generate(challengeID)
	if err != nil {
		return RegistrationGrantCredential{}, s.unavailable(
			ctx,
			"auth.registration_grant.token_generation_failed",
			"REGISTRATION_GRANT_TOKEN_GENERATION_FAILED",
		)
	}

	digest, err := s.tokens.Digest(token)
	if err != nil {
		return RegistrationGrantCredential{}, s.unavailable(
			ctx,
			"auth.registration_grant.digest_generation_failed",
			"REGISTRATION_GRANT_DIGEST_GENERATION_FAILED",
		)
	}

	if len(digest) != 32 {
		return RegistrationGrantCredential{}, s.unavailable(
			ctx,
			"auth.registration_grant.invalid_digest",
			"REGISTRATION_GRANT_DIGEST_INVALID",
		)
	}

	grantID, err := newOTPChallengeID()
	if err != nil {
		return RegistrationGrantCredential{}, s.unavailable(
			ctx,
			"auth.registration_grant.id_generation_failed",
			"REGISTRATION_GRANT_ID_GENERATION_FAILED",
		)
	}

	command := CreateRegistrationGrantCommand{
		ID:          grantID,
		ChallengeID: challengeID,
		Digest:      append([]byte(nil), digest...),
		IssuedAt:    now,
		ExpiresAt:   now.Add(s.config.TTL),
	}

	if err := ctx.Err(); err != nil {
		return RegistrationGrantCredential{}, err
	}

	grant, err := s.repository.CreateFromVerifiedChallenge(
		ctx,
		command,
	)
	if err != nil {
		switch {
		case errors.Is(err, domainregistration.ErrGrantSourceNotVerified):
			return RegistrationGrantCredential{}, domainregistration.ErrGrantSourceNotVerified

		case errors.Is(err, domainregistration.ErrGrantAlreadyActive):
			return RegistrationGrantCredential{}, domainregistration.ErrGrantAlreadyActive

		case errors.Is(err, domainregistration.ErrGrantConsumed):
			return RegistrationGrantCredential{}, domainregistration.ErrGrantConsumed

		case errors.Is(err, domainregistration.ErrGrantExpired):
			return RegistrationGrantCredential{}, domainregistration.ErrGrantExpired

		case errors.Is(err, domainregistration.ErrGrantConflict):
			return RegistrationGrantCredential{}, domainregistration.ErrGrantConflict

		default:
			return RegistrationGrantCredential{}, s.repositoryFailure(
				ctx,
				"auth.registration_grant.issue_failed",
				err,
			)
		}
	}

	// Verify that the persistence adapter returned the exact grant
	// associated with this request.
	if !validUUID(grant.ID) ||
		grant.ChallengeID != challengeID ||
		!domainregistration.GrantStatusActive.Valid() ||
		grant.Status != domainregistration.GrantStatusActive ||
		!hmac.Equal(grant.Digest, digest) ||
		grant.Email == "" ||
		identity.NormalizeEmail(grant.Email) != grant.Email ||
		identity.ValidateEmailSyntax(grant.Email) != nil ||
		grant.IssuedAt.IsZero() ||
		grant.ExpiresAt.IsZero() ||
		!grant.ExpiresAt.After(grant.IssuedAt) {
		return RegistrationGrantCredential{}, s.unavailable(
			ctx,
			"auth.registration_grant.persistence_integrity_failed",
			"REGISTRATION_GRANT_PERSISTENCE_INTEGRITY_FAILED",
		)
	}

	if err := ctx.Err(); err != nil {
		// The caller can safely retry Issue using the same challenge ID.
		// The token manager deterministically produces the same token.
		return RegistrationGrantCredential{}, err
	}

	if !now.Before(grant.ExpiresAt) {
		if err := s.repository.Expire(
			ctx,
			grant.ID,
			now,
		); err != nil {
			s.logger.WarnContext(
				ctx,
				"auth.registration_grant.expiration_update_failed",
				"reason_code", "REGISTRATION_GRANT_EXPIRATION_UPDATE_FAILED",
			)
		}

		return RegistrationGrantCredential{}, domainregistration.ErrGrantExpired
	}

	s.logger.InfoContext(
		ctx,
		"auth.registration_grant.issued",
		"grant_id", grant.ID,
		"challenge_id", grant.ChallengeID,
	)

	return RegistrationGrantCredential{
		Token:     token,
		ExpiresAt: grant.ExpiresAt,
		ServerNow: now,
	}, nil
}

// Authorize verifies a registration grant before account creation.
//
// IMPORTANT:
// This is a business-level pre-validation, not the final database
// authorization boundary.
//
// Batch 2B.5 must pass the returned digest to a repository operation
// that locks and revalidates the ACTIVE grant in the SAME transaction
// that creates the user.
//
// This prevents a grant from being consumed, revoked, or expired
// between this check and account creation.
func (s *RegistrationGrantService) Authorize(
	ctx context.Context,
	rawToken string,
	email string,
) (RegistrationGrantAuthorization, error) {
	if err := ctx.Err(); err != nil {
		return RegistrationGrantAuthorization{}, err
	}

	if err := validateRegistrationGrantEmail(email); err != nil {
		return RegistrationGrantAuthorization{}, domainregistration.ErrInvalidGrantRequest
	}

	digest, err := s.tokens.Digest(rawToken)
	if err != nil {
		return RegistrationGrantAuthorization{}, domainregistration.ErrGrantNotFound
	}

	if len(digest) != 32 {
		return RegistrationGrantAuthorization{}, domainregistration.ErrGrantNotFound
	}

	grant, err := s.repository.FindByDigest(ctx, digest)
	if err != nil {
		if errors.Is(err, domainregistration.ErrGrantNotFound) {
			return RegistrationGrantAuthorization{}, domainregistration.ErrGrantNotFound
		}

		return RegistrationGrantAuthorization{}, s.repositoryFailure(
			ctx,
			"auth.registration_grant.lookup_failed",
			err,
		)
	}

	// Do not reveal whether a token exists for another email.
	if grant.Email != email ||
		!hmac.Equal(grant.Digest, digest) {
		return RegistrationGrantAuthorization{}, domainregistration.ErrGrantNotFound
	}

	switch grant.Status {
	case domainregistration.GrantStatusActive:
		// Continue.

	case domainregistration.GrantStatusConsumed:
		return RegistrationGrantAuthorization{}, domainregistration.ErrGrantConsumed

	case domainregistration.GrantStatusExpired:
		return RegistrationGrantAuthorization{}, domainregistration.ErrGrantExpired

	case domainregistration.GrantStatusRevoked:
		return RegistrationGrantAuthorization{}, domainregistration.ErrGrantRevoked

	default:
		return RegistrationGrantAuthorization{}, domainregistration.ErrGrantNotFound
	}

	if grant.ExpiresAt.IsZero() {
		return RegistrationGrantAuthorization{}, domainregistration.ErrGrantUnavailable
	}

	now := s.now().UTC()

	if !now.Before(grant.ExpiresAt) {
		if err := s.repository.Expire(
			ctx,
			grant.ID,
			now,
		); err != nil {
			s.logger.WarnContext(
				ctx,
				"auth.registration_grant.expiration_update_failed",
				"reason_code", "REGISTRATION_GRANT_EXPIRATION_UPDATE_FAILED",
			)
		}

		return RegistrationGrantAuthorization{}, domainregistration.ErrGrantExpired
	}

	if err := ctx.Err(); err != nil {
		return RegistrationGrantAuthorization{}, err
	}

	return RegistrationGrantAuthorization{
		GrantID:   grant.ID,
		Email:     grant.Email,
		Digest:    append([]byte(nil), digest...),
		ExpiresAt: grant.ExpiresAt,
	}, nil
}

// Revoke explicitly revokes an active registration grant.
//
// This operation is useful when an application flow is abandoned
// and the active grant should no longer be usable.
func (s *RegistrationGrantService) Revoke(
	ctx context.Context,
	rawToken string,
	email string,
) error {
	authorization, err := s.Authorize(ctx, rawToken, email)
	if err != nil {
		return err
	}

	now := s.now().UTC()

	if err := s.repository.Revoke(
		ctx,
		authorization.GrantID,
		now,
	); err != nil {
		if errors.Is(err, domainregistration.ErrGrantConflict) {
			return domainregistration.ErrGrantConflict
		}

		return s.repositoryFailure(
			ctx,
			"auth.registration_grant.revoke_failed",
			err,
		)
	}

	s.logger.InfoContext(
		ctx,
		"auth.registration_grant.revoked",
		"grant_id", authorization.GrantID,
	)

	return nil
}

func validateRegistrationGrantEmail(email string) error {
	if email == "" {
		return domainregistration.ErrInvalidGrantRequest
	}

	if identity.NormalizeEmail(email) != email {
		return domainregistration.ErrInvalidGrantRequest
	}

	if err := identity.ValidateEmailSyntax(email); err != nil {
		return domainregistration.ErrInvalidGrantRequest
	}

	return nil
}

func (s *RegistrationGrantService) repositoryFailure(
	ctx context.Context,
	event string,
	err error,
) error {
	if ctxErr := ctx.Err(); ctxErr != nil {
		return ctxErr
	}

	if isContextTermination(err) {
		return err
	}

	s.logger.ErrorContext(
		ctx,
		event,
		"reason_code", "REGISTRATION_GRANT_REPOSITORY_ERROR",
	)

	return domainregistration.ErrGrantUnavailable
}

func (s *RegistrationGrantService) unavailable(
	ctx context.Context,
	event string,
	reasonCode string,
) error {
	s.logger.ErrorContext(
		ctx,
		event,
		"reason_code", reasonCode,
	)

	return domainregistration.ErrGrantUnavailable
}