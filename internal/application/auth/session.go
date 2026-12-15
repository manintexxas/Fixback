package auth

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"errors"
	"fmt"
	"log/slog"
	"time"
)

var (
	ErrInvalidRefreshToken = errors.New("invalid refresh token")
	ErrRefreshTokenReuse   = errors.New("refresh token reuse detected")
	ErrAccountInactive     = errors.New("account is not active")
	ErrSessionUnavailable  = errors.New("session service unavailable")
)

const interruptedSessionCleanupTimeout = 2 * time.Second

type NewSessionRecord struct {
	ID        string
	UserID    string
	FamilyID  string
	TokenHash []byte
	CreatedAt time.Time
	ExpiresAt time.Time
}

type RotationIdentity struct {
	UserID    string
	FamilyID  string
	ExpiresAt time.Time
}

type SessionRepository interface {
	Create(ctx context.Context, record NewSessionRecord) error

	Rotate(
		ctx context.Context,
		currentTokenHash []byte,
		nextID string,
		nextTokenHash []byte,
		now time.Time,
	) (RotationIdentity, error)

	RevokeByTokenHash(
		ctx context.Context,
		tokenHash []byte,
		now time.Time,
	) error

	RevokeAll(
		ctx context.Context,
		userID string,
		now time.Time,
	) error
}

type AccessTokenIssuer interface {
	Issue(userID, sessionFamilyID, tokenID string, issuedAt time.Time) string
	TTL() time.Duration
}

type RefreshTokenCodec interface {
	Generate() (raw string, digest []byte, err error)
	Hash(raw string) ([]byte, error)
}

type TokenPair struct {
	AccessToken  string
	RefreshToken string
	TokenType    string
	ExpiresIn    int64
}

type SessionLifetimeConfig struct {
	StandardRefreshTTL   time.Duration
	RememberMeRefreshTTL time.Duration
}

func (c SessionLifetimeConfig) Validate() error {
	if c.StandardRefreshTTL <= 0 || c.RememberMeRefreshTTL <= c.StandardRefreshTTL {
		return errors.New("remember-me refresh lifetime must be longer than the standard refresh lifetime")
	}
	return nil
}

type SessionService struct {
	repository SessionRepository
	access     AccessTokenIssuer
	refresh    RefreshTokenCodec
	lifetimes  SessionLifetimeConfig
	logger     *slog.Logger
}

func NewSessionService(
	repository SessionRepository,
	access AccessTokenIssuer,
	refresh RefreshTokenCodec,
	logger *slog.Logger,
	lifetimeConfigs ...SessionLifetimeConfig,
) (*SessionService, error) {
	if repository == nil {
		return nil, errors.New("session repository is required")
	}
	if access == nil || access.TTL() <= 0 {
		return nil, errors.New("access token issuer is invalid")
	}
	if refresh == nil {
		return nil, errors.New("refresh token codec is required")
	}
	if logger == nil {
		logger = slog.Default()
	}
	if len(lifetimeConfigs) > 1 {
		return nil, errors.New("only one session lifetime configuration may be supplied")
	}
	lifetimes := SessionLifetimeConfig{
		StandardRefreshTTL: 24 * time.Hour,
		RememberMeRefreshTTL: 30 * 24 * time.Hour,
	}
	if len(lifetimeConfigs) == 1 {
		lifetimes = lifetimeConfigs[0]
	}
	if err := lifetimes.Validate(); err != nil {
		return nil, err
	}

	return &SessionService{
		repository: repository,
		access:     access,
		refresh:    refresh,
		lifetimes:  lifetimes,
		logger:     logger,
	}, nil
}

func (s *SessionService) Start(
	ctx context.Context,
	userID string,
	rememberMe bool,
) (TokenPair, error) {
	if err := ctx.Err(); err != nil {
		return TokenPair{}, err
	}

	if userID == "" {
		return TokenPair{}, ErrSessionUnavailable
	}

	now := time.Now().UTC()
	refreshTTL := s.lifetimes.StandardRefreshTTL
	if rememberMe {
		refreshTTL = s.lifetimes.RememberMeRefreshTTL
	}
	expiresAt := now.Add(refreshTTL)

	sessionID, err := newSessionID()
	if err != nil {
		return TokenPair{}, fmt.Errorf(
			"%w: create session ID: %v",
			ErrSessionUnavailable,
			err,
		)
	}

	familyID, err := newSessionID()
	if err != nil {
		return TokenPair{}, fmt.Errorf(
			"%w: create session family ID: %v",
			ErrSessionUnavailable,
			err,
		)
	}

	tokenID, err := newSessionID()
	if err != nil {
		return TokenPair{}, fmt.Errorf(
			"%w: create access token ID: %v",
			ErrSessionUnavailable,
			err,
		)
	}

	refreshToken, refreshHash, err := s.refresh.Generate()
	if err != nil {
		return TokenPair{}, fmt.Errorf(
			"%w: create refresh token: %v",
			ErrSessionUnavailable,
			err,
		)
	}

	accessToken := s.access.Issue(
		userID,
		familyID,
		tokenID,
		now,
	)

	record := NewSessionRecord{
		ID:        sessionID,
		UserID:    userID,
		FamilyID:  familyID,
		TokenHash: refreshHash,
		CreatedAt: now,
		ExpiresAt: expiresAt,
	}

	if err := ctx.Err(); err != nil {
		return TokenPair{}, err
	}

	if err := s.repository.Create(ctx, record); err != nil {
		if errors.Is(err, ErrAccountInactive) {
			return TokenPair{}, ErrAccountInactive
		}

		if isContextTermination(err) || ctx.Err() != nil {
			s.revokePossiblyCommittedSession(
				ctx,
				refreshHash,
				"SESSION_CREATE_INTERRUPTED",
			)

			if ctxErr := ctx.Err(); ctxErr != nil {
				return TokenPair{}, ctxErr
			}

			return TokenPair{}, err
		}

		// A connection failure during COMMIT can leave the outcome ambiguous.
		// Revoking by the generated hash is safe: it is a no-op if no row was
		// committed, and it prevents an unreachable session if it was.
		s.revokePossiblyCommittedSession(
			ctx,
			refreshHash,
			"SESSION_CREATE_UNCERTAIN_RESULT",
		)

		s.logger.ErrorContext(
			ctx,
			"auth.session.create_failed",
			"reason_code", "SESSION_CREATE_FAILED",
		)

		return TokenPair{}, ErrSessionUnavailable
	}

	if err := ctx.Err(); err != nil {
		s.revokePossiblyCommittedSession(
			ctx,
			refreshHash,
			"SESSION_CREATE_RESPONSE_INTERRUPTED",
		)

		return TokenPair{}, err
	}

	s.logger.InfoContext(
		ctx,
		"auth.session.created",
		"user_id", userID,
		"session_family_id", familyID,
	)

	return s.newTokenPair(accessToken, refreshToken), nil
}

func (s *SessionService) Refresh(
	ctx context.Context,
	currentRefreshToken string,
) (TokenPair, error) {
	if err := ctx.Err(); err != nil {
		return TokenPair{}, err
	}

	currentHash, err := s.refresh.Hash(currentRefreshToken)
	if err != nil {
		return TokenPair{}, ErrInvalidRefreshToken
	}

	now := time.Now().UTC()

	nextID, err := newSessionID()
	if err != nil {
		return TokenPair{}, fmt.Errorf(
			"%w: create rotated session ID: %v",
			ErrSessionUnavailable,
			err,
		)
	}

	tokenID, err := newSessionID()
	if err != nil {
		return TokenPair{}, fmt.Errorf(
			"%w: create access token ID: %v",
			ErrSessionUnavailable,
			err,
		)
	}

	nextRefreshToken, nextRefreshHash, err := s.refresh.Generate()
	if err != nil {
		return TokenPair{}, fmt.Errorf(
			"%w: create rotated refresh token: %v",
			ErrSessionUnavailable,
			err,
		)
	}

	if err := ctx.Err(); err != nil {
		return TokenPair{}, err
	}

	identity, err := s.repository.Rotate(
		ctx,
		currentHash,
		nextID,
		nextRefreshHash,
		now,
	)
	if err != nil {
		if isContextTermination(err) || ctx.Err() != nil {
			s.revokePossiblyCommittedSession(
				ctx,
				nextRefreshHash,
				"SESSION_REFRESH_INTERRUPTED",
			)

			if ctxErr := ctx.Err(); ctxErr != nil {
				return TokenPair{}, ctxErr
			}

			return TokenPair{}, err
		}

		switch {
		case errors.Is(err, ErrInvalidRefreshToken):
			return TokenPair{}, ErrInvalidRefreshToken

		case errors.Is(err, ErrRefreshTokenReuse):
			s.logger.WarnContext(
				ctx,
				"auth.session.refresh_reuse_detected",
				"user_id", identity.UserID,
				"session_family_id", identity.FamilyID,
			)

			return TokenPair{}, ErrRefreshTokenReuse

		case errors.Is(err, ErrAccountInactive):
			return TokenPair{}, ErrAccountInactive

		default:
			// A transport failure during COMMIT may have persisted the rotated
			// token even when the client did not receive the acknowledgement.
			s.revokePossiblyCommittedSession(
				ctx,
				nextRefreshHash,
				"SESSION_REFRESH_UNCERTAIN_RESULT",
			)

			s.logger.ErrorContext(
				ctx,
				"auth.session.refresh_failed",
				"reason_code", "SESSION_REFRESH_FAILED",
			)

			return TokenPair{}, ErrSessionUnavailable
		}
	}

	if err := ctx.Err(); err != nil {
		s.revokePossiblyCommittedSession(
			ctx,
			nextRefreshHash,
			"SESSION_REFRESH_RESPONSE_INTERRUPTED",
		)

		return TokenPair{}, err
	}

	accessToken := s.access.Issue(
		identity.UserID,
		identity.FamilyID,
		tokenID,
		now,
	)

	if err := ctx.Err(); err != nil {
		s.revokePossiblyCommittedSession(
			ctx,
			nextRefreshHash,
			"SESSION_REFRESH_RESPONSE_INTERRUPTED",
		)

		return TokenPair{}, err
	}

	s.logger.InfoContext(
		ctx,
		"auth.session.refreshed",
		"user_id", identity.UserID,
		"session_family_id", identity.FamilyID,
	)

	return s.newTokenPair(accessToken, nextRefreshToken), nil
}

// Logout revokes the session family associated with a refresh token.
// Unknown or malformed tokens are treated as an already-completed logout.
func (s *SessionService) Logout(
	ctx context.Context,
	refreshToken string,
) error {
	if err := ctx.Err(); err != nil {
		return err
	}

	tokenHash, err := s.refresh.Hash(refreshToken)
	if err != nil {
		return nil
	}

	if err := ctx.Err(); err != nil {
		return err
	}

	if err := s.repository.RevokeByTokenHash(
		ctx,
		tokenHash,
		time.Now().UTC(),
	); err != nil {
		if isContextTermination(err) || ctx.Err() != nil {
			if ctxErr := ctx.Err(); ctxErr != nil {
				return ctxErr
			}

			return err
		}

		s.logger.ErrorContext(
			ctx,
			"auth.session.logout_failed",
			"reason_code", "SESSION_LOGOUT_FAILED",
		)

		return ErrSessionUnavailable
	}

	return nil
}

func (s *SessionService) LogoutAll(
	ctx context.Context,
	userID string,
) error {
	if err := ctx.Err(); err != nil {
		return err
	}

	if userID == "" {
		return ErrSessionUnavailable
	}

	if err := s.repository.RevokeAll(
		ctx,
		userID,
		time.Now().UTC(),
	); err != nil {
		if isContextTermination(err) || ctx.Err() != nil {
			if ctxErr := ctx.Err(); ctxErr != nil {
				return ctxErr
			}

			return err
		}

		s.logger.ErrorContext(
			ctx,
			"auth.session.logout_all_failed",
			"reason_code", "SESSION_LOGOUT_ALL_FAILED",
		)

		return ErrSessionUnavailable
	}

	s.logger.InfoContext(
		ctx,
		"auth.session.logout_all",
		"user_id", userID,
	)

	return nil
}

func (s *SessionService) revokePossiblyCommittedSession(
	requestCtx context.Context,
	tokenHash []byte,
	reasonCode string,
) {
	cleanupCtx, cancel := context.WithTimeout(
		context.WithoutCancel(requestCtx),
		interruptedSessionCleanupTimeout,
	)
	defer cancel()

	if err := s.repository.RevokeByTokenHash(
		cleanupCtx,
		tokenHash,
		time.Now().UTC(),
	); err != nil {
		s.logger.ErrorContext(
			cleanupCtx,
			"auth.session.interrupted_operation_cleanup_failed",
			"reason_code", reasonCode,
		)
	}
}

func isContextTermination(err error) bool {
	return errors.Is(err, context.Canceled) ||
		errors.Is(err, context.DeadlineExceeded)
}

func (s *SessionService) newTokenPair(
	accessToken string,
	refreshToken string,
) TokenPair {
	return TokenPair{
		AccessToken:  accessToken,
		RefreshToken: refreshToken,
		TokenType:    "Bearer",
		ExpiresIn:    int64(s.access.TTL().Seconds()),
	}
}

func newSessionID() (string, error) {
	var value [16]byte

	if _, err := rand.Read(value[:]); err != nil {
		return "", err
	}

	value[6] = (value[6] & 0x0f) | 0x40
	value[8] = (value[8] & 0x3f) | 0x80

	encoded := make([]byte, 36)

	hex.Encode(encoded[0:8], value[0:4])
	encoded[8] = '-'
	hex.Encode(encoded[9:13], value[4:6])
	encoded[13] = '-'
	hex.Encode(encoded[14:18], value[6:8])
	encoded[18] = '-'
	hex.Encode(encoded[19:23], value[8:10])
	encoded[23] = '-'
	hex.Encode(encoded[24:36], value[10:16])

	return string(encoded), nil
}
