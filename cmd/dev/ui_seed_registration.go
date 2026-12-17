package main

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"errors"
	"fmt"
	"log/slog"
	"os"
	"strings"
	"time"

	appauth "FB/internal/application/auth"
	"FB/internal/infrastructure/persistence/postgres"
	"FB/internal/platform/security/password"
	registrationsecurity "FB/internal/platform/security/registrationgrant"
	domainregistration "FB/internal/domain/registration"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

// newUISeedRegistrationServices builds the same grant and account-creation
// services used by the API. UI seeding skips email delivery, not the grant
// authorization or account-creation contract.
func newUISeedRegistrationServices(
	pool *pgxpool.Pool,
	registrationGrantKey []byte,
	usernameValidator appauth.RegistrationUsernamePolicy,
	passwordValidator appauth.RegistrationPasswordPolicy,
) (*appauth.RegistrationService, *appauth.RegistrationGrantService, error) {
	if len(registrationGrantKey) < 32 {
		return nil, nil, errors.New("AUTH_REGISTRATION_GRANT_HMAC_KEY must decode to at least 32 bytes")
	}

	grantTTL := 10 * time.Minute
	if raw := strings.TrimSpace(os.Getenv("AUTH_REGISTRATION_GRANT_TTL")); raw != "" {
		parsed, err := time.ParseDuration(raw)
		if err != nil {
			return nil, nil, fmt.Errorf("AUTH_REGISTRATION_GRANT_TTL is invalid: %w", err)
		}
		if parsed <= 0 {
			return nil, nil, errors.New("AUTH_REGISTRATION_GRANT_TTL must be greater than zero")
		}
		grantTTL = parsed
	}

	tokenManager, err := registrationsecurity.NewHMACTokenManager(registrationGrantKey)
	if err != nil {
		return nil, nil, fmt.Errorf("initialize Registration Grant token manager: %w", err)
	}

	grantService, err := appauth.NewRegistrationGrantService(
		postgres.NewRegistrationGrantRepository(pool),
		tokenManager,
		appauth.RegistrationGrantConfig{TTL: grantTTL},
		slog.Default(),
	)
	if err != nil {
		return nil, nil, fmt.Errorf("initialize Registration Grant service: %w", err)
	}

	accountService, err := appauth.NewRegistrationService(
		postgres.NewRegistrationRepository(pool),
		grantService,
		password.NewArgon2id(),
		usernameValidator,
		passwordValidator,
		slog.Default(),
	)
	if err != nil {
		return nil, nil, fmt.Errorf("initialize Registration service: %w", err)
	}

	return accountService, grantService, nil
}

// ensureUISeedAccount reuses an existing reserved account without changing its
// credentials. New accounts are created through the production registration
// service and its single-use Registration Grant transaction.
func ensureUISeedAccount(
	ctx context.Context,
	pool *pgxpool.Pool,
	profile uiSeedProfile,
	username string,
	plainPassword string,
	accounts *appauth.RegistrationService,
	grants *appauth.RegistrationGrantService,
) (string, error) {
	const findByUsername = `
SELECT id::text, COALESCE(email, ''), status
FROM public.users
WHERE username = $1
  AND deleted_at IS NULL
`

	var (
		userID string
		email  string
		status string
	)
	err := pool.QueryRow(ctx, findByUsername, username).Scan(&userID, &email, &status)
	if err == nil {
		if email != profile.Email || status != "ACTIVE" {
			return "", errors.New("existing account is not the expected active UI seed identity")
		}
		if err := setUISeedProfileLocation(ctx, pool, userID, profile.ProfileLocation); err != nil {
			return "", err
		}
		return userID, nil
	}
	if !errors.Is(err, pgx.ErrNoRows) {
		return "", fmt.Errorf("look up existing username: %w", err)
	}

	grantToken, err := issueUISeedRegistrationGrant(ctx, pool, grants, profile.Email)
	if err != nil {
		return "", fmt.Errorf("issue synthetic verified Registration Grant: %w", err)
	}

	user, err := accounts.Register(ctx, appauth.RegistrationRequest{
		Email:      profile.Email,
		GrantToken: grantToken,
		Username:   username,
		Password:   plainPassword,
	})
	if err != nil {
		return "", fmt.Errorf("create account through RegistrationService: %w", err)
	}

	if err := setUISeedProfileLocation(ctx, pool, user.ID, profile.ProfileLocation); err != nil {
		return "", err
	}
	return user.ID, nil
}

// issueUISeedRegistrationGrant creates a local-only synthetic OTP challenge
// already in VERIFIED state, then delegates grant issuance to the normal
// RegistrationGrantService. No OTP code is generated, stored, or emailed.
// The challenge and grant remain auditable in their normal database tables.
func issueUISeedRegistrationGrant(
	ctx context.Context,
	pool *pgxpool.Pool,
	grants *appauth.RegistrationGrantService,
	email string,
) (string, error) {
	var challengeID string
	err := pool.QueryRow(ctx, `
SELECT c.id::text
FROM public.auth_email_otp_challenges AS c
JOIN public.auth_registration_grants AS g ON g.challenge_id = c.id
WHERE c.purpose = 'REGISTRATION'
  AND c.email = $1
  AND c.user_id IS NULL
  AND g.status = 'ACTIVE'
ORDER BY g.issued_at DESC
LIMIT 1
`, email).Scan(&challengeID)
	if err == nil {
		credential, issueErr := grants.Issue(ctx, challengeID)
		if issueErr == nil {
			return credential.Token, nil
		}
		if !errors.Is(issueErr, domainregistration.ErrGrantExpired) {
			return "", issueErr
		}
		// Issue transitions an expired ACTIVE grant to EXPIRED. Continue with
		// a fresh synthetic challenge so a seed rerun remains recoverable.
	} else if !errors.Is(err, pgx.ErrNoRows) {
		return "", fmt.Errorf("find existing UI Registration Grant: %w", err)
	}

	// Reuse an interrupted seed challenge only when it has no OTP delivery
	// rows. A real registration challenge must never be silently approved.
	err = pool.QueryRow(ctx, `
SELECT c.id::text
FROM public.auth_email_otp_challenges AS c
WHERE c.purpose = 'REGISTRATION'
  AND c.email = $1
  AND c.user_id IS NULL
  AND c.status = 'VERIFIED'
  AND c.verified_at IS NOT NULL
  AND c.expires_at > clock_timestamp()
  AND NOT EXISTS (
      SELECT 1
      FROM public.auth_email_otp_deliveries AS d
      WHERE d.challenge_id = c.id
  )
ORDER BY c.created_at DESC
LIMIT 1
`, email).Scan(&challengeID)
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		return "", fmt.Errorf("find interrupted synthetic OTP challenge: %w", err)
	}

	if errors.Is(err, pgx.ErrNoRows) {
		// An interrupted synthetic challenge may have expired before a grant
		// was issued. Retire it through the allowed VERIFIED -> SUPERSEDED
		// transition so the active-email index can accept a fresh challenge.
		if _, updateErr := pool.Exec(ctx, `
UPDATE public.auth_email_otp_challenges AS c
SET status = 'SUPERSEDED',
    updated_at = clock_timestamp()
WHERE c.purpose = 'REGISTRATION'
  AND c.email = $1
  AND c.user_id IS NULL
  AND c.status = 'VERIFIED'
  AND c.expires_at <= clock_timestamp()
  AND NOT EXISTS (
      SELECT 1
      FROM public.auth_email_otp_deliveries AS d
      WHERE d.challenge_id = c.id
  )
`, email); updateErr != nil {
			return "", fmt.Errorf("retire expired synthetic OTP challenge: %w", updateErr)
		}

		// If a real pending/verified OTP exists for this reserved address,
		// refuse to bypass it. UI seed emails are expected to be unused.
		var activeChallenge bool
		if queryErr := pool.QueryRow(ctx, `
SELECT EXISTS (
    SELECT 1
    FROM public.auth_email_otp_challenges
    WHERE purpose = 'REGISTRATION'
      AND email = $1
      AND status IN ('PENDING', 'VERIFIED')
)
`, email).Scan(&activeChallenge); queryErr != nil {
			return "", fmt.Errorf("check active registration OTP: %w", queryErr)
		}
		if activeChallenge {
			return "", errors.New("reserved UI seed email has a real active OTP challenge; refusing to bypass it")
		}

		challengeID, err = insertSyntheticVerifiedRegistrationChallenge(ctx, pool, email)
		if err != nil {
			return "", err
		}
	}

	credential, err := grants.Issue(ctx, challengeID)
	if err != nil {
		return "", fmt.Errorf("issue Registration Grant from verified challenge: %w", err)
	}
	return credential.Token, nil
}

func insertSyntheticVerifiedRegistrationChallenge(
	ctx context.Context,
	pool *pgxpool.Pool,
	email string,
) (string, error) {
	challengeID, err := newUISeedUUID()
	if err != nil {
		return "", fmt.Errorf("generate synthetic OTP challenge ID: %w", err)
	}

	// This row represents a verified local test challenge. It deliberately
	// has no delivery/outbox row and contains no OTP digest or plaintext code.
	// All subsequent challenge consumption and grant lifecycle transitions
	// are performed by RegistrationGrantRepository and DB triggers.
	_, err = pool.Exec(ctx, `
INSERT INTO public.auth_email_otp_challenges (
    id,
    purpose,
    email,
    user_id,
    code_digest,
    status,
    attempt_count,
    resend_count,
    code_generation,
    created_at,
    updated_at,
    last_sent_at,
    expires_at,
    verified_at
)
VALUES (
    $1::uuid,
    'REGISTRATION',
    $2,
    NULL,
    NULL,
    'VERIFIED',
    0,
    0,
    1,
    clock_timestamp(),
    clock_timestamp(),
    clock_timestamp(),
    clock_timestamp() + INTERVAL '5 minutes',
    clock_timestamp()
)
`, challengeID, email)
	if err != nil {
		return "", fmt.Errorf("insert synthetic verified Registration OTP challenge: %w", err)
	}
	return challengeID, nil
}

func setUISeedProfileLocation(
	ctx context.Context,
	pool *pgxpool.Pool,
	userID string,
	location string,
) error {
	tag, err := pool.Exec(ctx, `
UPDATE public.users
SET profile_location = $2,
    updated_at = clock_timestamp()
WHERE id = $1::uuid
  AND status = 'ACTIVE'
  AND deleted_at IS NULL
`, userID, location)
	if err != nil {
		return fmt.Errorf("set UI account Profile location: %w", err)
	}
	if tag.RowsAffected() != 1 {
		return errors.New("UI seed account disappeared before Profile location was saved")
	}
	return nil
}

func newUISeedUUID() (string, error) {
	var value [16]byte
	if _, err := rand.Read(value[:]); err != nil {
		return "", err
	}
	value[6] = (value[6] & 0x0f) | 0x40
	value[8] = (value[8] & 0x3f) | 0x80
	compact := hex.EncodeToString(value[:])
	return compact[0:8] + "-" +
		compact[8:12] + "-" +
		compact[12:16] + "-" +
		compact[16:20] + "-" +
		compact[20:32], nil
}
