package auth

import (
	"context"
	"crypto/hmac"
	"errors"
	"log/slog"
	"time"

	domainrecovery "FB/internal/domain/accountrecovery"
	"FB/internal/domain/identity"
)

type AccountRecoveryGrantRepository interface {
	// CreateFromVerifiedChallenge must execute one transaction.
	//
	// Required behavior:
	//
	// 1. Lock the OTP challenge.
	// 2. Validate purpose = ACCOUNT_RECOVERY.
	// 3. Validate challenge.user_id IS NOT NULL.
	// 4. Validate challenge.status = VERIFIED.
	// 5. Validate verified_at <= expires_at.
	// 6. Validate the associated account is active,
	//    not soft-deleted, and owns the verified email.
	// 7. Transition VERIFIED -> CONSUMED.
	// 8. Revoke any previous ACTIVE recovery grant for
	//    the same account.
	// 9. Insert the new ACTIVE recovery grant.
	//
	// Retry behavior:
	//
	// If the challenge is already CONSUMED:
	// - Find the grant by challenge_id.
	// - Compare the persisted digest with the supplied digest.
	// - Return the same grant if it is ACTIVE.
	// - Never issue a second grant for that challenge.
	// - Never reopen a terminal grant.
	CreateFromVerifiedChallenge(
		ctx context.Context,
		command CreateAccountRecoveryGrantCommand,
	) (domainrecovery.Grant, error)

	FindByDigest(
		ctx context.Context,
		digest []byte,
	) (domainrecovery.Grant, error)

	Expire(
		ctx context.Context,
		grantID string,
		now time.Time,
	) error

	Revoke(
		ctx context.Context,
		grantID string,
		now time.Time,
	) error
}

type CreateAccountRecoveryGrantCommand struct {
	ID          string
	ChallengeID string
	Digest      []byte

	IssuedAt  time.Time
	ExpiresAt time.Time
}

type AccountRecoveryGrantTokenManager interface {
	Generate(challengeID string) (string, error)
	Digest(rawToken string) ([]byte, error)
}

type AccountRecoveryGrantConfig struct {
	TTL time.Duration
}

type AccountRecoveryGrantCredential struct {
	Token     string
	ExpiresAt time.Time
	ServerNow time.Time
}

type AccountRecoveryGrantAuthorization struct {
	GrantID   string
	UserID    string
	Email     string
	Digest    []byte
	ExpiresAt time.Time
}

type AccountRecoveryGrantService struct {
	repository AccountRecoveryGrantRepository
	tokens     AccountRecoveryGrantTokenManager
	config     AccountRecoveryGrantConfig
	logger     *slog.Logger
	now        func() time.Time
}

func NewAccountRecoveryGrantService(
	repository AccountRecoveryGrantRepository,
	tokens AccountRecoveryGrantTokenManager,
	config AccountRecoveryGrantConfig,
	logger *slog.Logger,
) (*AccountRecoveryGrantService, error) {
	if repository == nil {
		return nil, errors.New(
			"account recovery grant repository is required",
		)
	}

	if tokens == nil {
		return nil, errors.New(
			"account recovery grant token manager is required",
		)
	}

	if config.TTL <= 0 {
		return nil, errors.New(
			"account recovery grant TTL must be greater than zero",
		)
	}

	if logger == nil {
		logger = slog.Default()
	}

	return &AccountRecoveryGrantService{
		repository: repository,
		tokens:     tokens,
		config:     config,
		logger:     logger,
		now:        time.Now,
	}, nil
}

// Issue is called internally after OTP verification.
//
// The repository remains responsible for validating the
// persisted challenge and account binding.
//
// Do not expose this method as an independent unauthenticated
// HTTP endpoint. The public flow must call VerifyOTP.
func (s *AccountRecoveryGrantService) Issue(
	ctx context.Context,
	challengeID string,
) (AccountRecoveryGrantCredential, error) {
	if err := ctx.Err(); err != nil {
		return AccountRecoveryGrantCredential{}, err
	}

	if !validUUID(challengeID) {
		return AccountRecoveryGrantCredential{},
			domainrecovery.ErrInvalidGrantRequest
	}

	now := s.now().UTC()

	token, err := s.tokens.Generate(challengeID)
	if err != nil {
		return AccountRecoveryGrantCredential{}, s.unavailable(
			ctx,
			"auth.account_recovery_grant.token_generation_failed",
			"ACCOUNT_RECOVERY_TOKEN_GENERATION_FAILED",
		)
	}

	digest, err := s.tokens.Digest(token)
	if err != nil || len(digest) != 32 {
		return AccountRecoveryGrantCredential{}, s.unavailable(
			ctx,
			"auth.account_recovery_grant.digest_generation_failed",
			"ACCOUNT_RECOVERY_DIGEST_GENERATION_FAILED",
		)
	}

	grantID, err := newOTPChallengeID()
	if err != nil {
		return AccountRecoveryGrantCredential{}, s.unavailable(
			ctx,
			"auth.account_recovery_grant.id_generation_failed",
			"ACCOUNT_RECOVERY_GRANT_ID_GENERATION_FAILED",
		)
	}

	command := CreateAccountRecoveryGrantCommand{
		ID:          grantID,
		ChallengeID: challengeID,
		Digest:      append([]byte(nil), digest...),
		IssuedAt:    now,
		ExpiresAt:   now.Add(s.config.TTL),
	}

	grant, err := s.repository.CreateFromVerifiedChallenge(
		ctx,
		command,
	)
	if err != nil {
		return AccountRecoveryGrantCredential{},
			s.mapRepositoryError(ctx, err)
	}

	if !validUUID(grant.ID) ||
		!validUUID(grant.UserID) ||
		grant.ChallengeID != challengeID ||
		grant.Status != domainrecovery.GrantStatusActive ||
		!hmac.Equal(grant.Digest, digest) ||
		grant.Email == "" ||
		identity.NormalizeEmail(grant.Email) != grant.Email ||
		identity.ValidateEmailSyntax(grant.Email) != nil ||
		grant.IssuedAt.IsZero() ||
		grant.ExpiresAt.IsZero() ||
		!grant.ExpiresAt.After(grant.IssuedAt) {
		return AccountRecoveryGrantCredential{}, s.unavailable(
			ctx,
			"auth.account_recovery_grant.integrity_failed",
			"ACCOUNT_RECOVERY_GRANT_INTEGRITY_FAILED",
		)
	}

	if err := ctx.Err(); err != nil {
		return AccountRecoveryGrantCredential{}, err
	}

	if !now.Before(grant.ExpiresAt) {
		_ = s.repository.Expire(
			ctx,
			grant.ID,
			now,
		)

		return AccountRecoveryGrantCredential{},
			domainrecovery.ErrGrantExpired
	}

	s.logger.InfoContext(
		ctx,
		"auth.account_recovery_grant.issued",
		"grant_id", grant.ID,
		"user_id", grant.UserID,
		"challenge_id", grant.ChallengeID,
	)

	return AccountRecoveryGrantCredential{
		Token:     token,
		ExpiresAt: grant.ExpiresAt,
		ServerNow: now,
	}, nil
}

func (s *AccountRecoveryGrantService) Authorize(
	ctx context.Context,
	rawToken string,
) (AccountRecoveryGrantAuthorization, error) {
	if err := ctx.Err(); err != nil {
		return AccountRecoveryGrantAuthorization{}, err
	}

	digest, err := s.tokens.Digest(rawToken)
	if err != nil || len(digest) != 32 {
		return AccountRecoveryGrantAuthorization{},
			domainrecovery.ErrGrantNotFound
	}

	grant, err := s.repository.FindByDigest(ctx, digest)
	if err != nil {
		if errors.Is(err, domainrecovery.ErrGrantNotFound) {
			return AccountRecoveryGrantAuthorization{},
				domainrecovery.ErrGrantNotFound
		}

		return AccountRecoveryGrantAuthorization{},
			s.repositoryFailure(
				ctx,
				"auth.account_recovery_grant.lookup_failed",
			)
	}

	if !validUUID(grant.ID) ||
		!validUUID(grant.UserID) ||
		grant.Email == "" ||
		identity.NormalizeEmail(grant.Email) != grant.Email ||
		identity.ValidateEmailSyntax(grant.Email) != nil ||
		!hmac.Equal(grant.Digest, digest) {
		return AccountRecoveryGrantAuthorization{},
			domainrecovery.ErrGrantNotFound
	}

	switch grant.Status {
	case domainrecovery.GrantStatusActive:
		// Continue.

	case domainrecovery.GrantStatusConsumed:
		return AccountRecoveryGrantAuthorization{},
			domainrecovery.ErrGrantConsumed

	case domainrecovery.GrantStatusExpired:
		return AccountRecoveryGrantAuthorization{},
			domainrecovery.ErrGrantExpired

	case domainrecovery.GrantStatusRevoked:
		return AccountRecoveryGrantAuthorization{},
			domainrecovery.ErrGrantRevoked

	default:
		return AccountRecoveryGrantAuthorization{},
			domainrecovery.ErrGrantNotFound
	}

	now := s.now().UTC()

	if grant.ExpiresAt.IsZero() {
		return AccountRecoveryGrantAuthorization{},
			domainrecovery.ErrGrantUnavailable
	}

	if !now.Before(grant.ExpiresAt) {
		if err := s.repository.Expire(
			ctx,
			grant.ID,
			now,
		); err != nil {
			s.logger.WarnContext(
				ctx,
				"auth.account_recovery_grant.expiration_update_failed",
				"reason_code", "ACCOUNT_RECOVERY_EXPIRATION_UPDATE_FAILED",
			)
		}

		return AccountRecoveryGrantAuthorization{},
			domainrecovery.ErrGrantExpired
	}

	if err := ctx.Err(); err != nil {
		return AccountRecoveryGrantAuthorization{}, err
	}

	return AccountRecoveryGrantAuthorization{
		GrantID:   grant.ID,
		UserID:    grant.UserID,
		Email:     grant.Email,
		Digest:    append([]byte(nil), digest...),
		ExpiresAt: grant.ExpiresAt,
	}, nil
}

func (s *AccountRecoveryGrantService) Revoke(
	ctx context.Context,
	rawToken string,
) error {
	authorization, err := s.Authorize(ctx, rawToken)
	if err != nil {
		return err
	}

	if err := s.repository.Revoke(
		ctx,
		authorization.GrantID,
		s.now().UTC(),
	); err != nil {
		if errors.Is(err, domainrecovery.ErrGrantConflict) {
			return domainrecovery.ErrGrantConflict
		}

		return s.repositoryFailure(
			ctx,
			"auth.account_recovery_grant.revoke_failed",
		)
	}

	s.logger.InfoContext(
		ctx,
		"auth.account_recovery_grant.revoked",
		"grant_id", authorization.GrantID,
	)

	return nil
}

func (s *AccountRecoveryGrantService) mapRepositoryError(
	ctx context.Context,
	err error,
) error {
	known := []error{
		domainrecovery.ErrInvalidGrantRequest,
		domainrecovery.ErrGrantNotFound,
		domainrecovery.ErrGrantSourceNotVerified,
		domainrecovery.ErrGrantAlreadyActive,
		domainrecovery.ErrGrantExpired,
		domainrecovery.ErrGrantConsumed,
		domainrecovery.ErrGrantRevoked,
		domainrecovery.ErrGrantConflict,
		domainrecovery.ErrGrantUnavailable,
		domainrecovery.ErrRecoveryAccountNotFound,
	}

	for _, target := range known {
		if errors.Is(err, target) {
			return target
		}
	}

	if ctxErr := ctx.Err(); ctxErr != nil {
		return ctxErr
	}

	return s.repositoryFailure(
		ctx,
		"auth.account_recovery_grant.persistence_failed",
	)
}

func (s *AccountRecoveryGrantService) repositoryFailure(
	ctx context.Context,
	event string,
) error {
	if err := ctx.Err(); err != nil {
		return err
	}

	s.logger.ErrorContext(
		ctx,
		event,
		"reason_code", "ACCOUNT_RECOVERY_GRANT_REPOSITORY_ERROR",
	)

	return domainrecovery.ErrGrantUnavailable
}

func (s *AccountRecoveryGrantService) unavailable(
	ctx context.Context,
	event string,
	reasonCode string,
) error {
	s.logger.ErrorContext(
		ctx,
		event,
		"reason_code", reasonCode,
	)

	return domainrecovery.ErrGrantUnavailable
}
