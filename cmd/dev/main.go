package main

import (
	"context"
	"errors"
	"fmt"
	"log"
	"os"
	"strings"
	"time"

	"FB/internal/domain/identity"
	"FB/internal/platform/config"
	"FB/internal/platform/database"
	"FB/internal/platform/sanitizer"
	"FB/internal/platform/security/password"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

func main() {
	if err := run(); err != nil {
		log.Fatal(err)
	}
}

func run() error {
	switch os.Getenv("DEV_SEED_MODE") {
	case "ui":
		return runUISeed()
	case "":
		// Preserve the existing single-account development seed behavior.
	default:
		return fmt.Errorf("unsupported DEV_SEED_MODE %q", os.Getenv("DEV_SEED_MODE"))
	}

	cfg, err := config.Load()
	if err != nil {
		return fmt.Errorf("load configuration: %w", err)
	}

	if cfg.App.Environment != "development" {
		return fmt.Errorf(
			"development seed is disabled for APP_ENV=%q",
			cfg.App.Environment,
		)
	}

	if os.Getenv("DEV_SEED_ENABLED") != "true" {
		return errors.New(
			"DEV_SEED_ENABLED must explicitly be set to true",
		)
	}

	rawUsername := os.Getenv("DEV_SEED_USERNAME")
	if strings.TrimSpace(rawUsername) == "" {
		return errors.New("DEV_SEED_USERNAME is required")
	}

	plainPassword := os.Getenv("DEV_SEED_PASSWORD")
	if plainPassword == "" {
		return errors.New("DEV_SEED_PASSWORD is required")
	}

	username := identity.NormalizeUsername(rawUsername)

	usernameValidator, err := sanitizer.NewUsernameValidator()
	if err != nil {
		return fmt.Errorf(
			"initialize username validator: %w",
			err,
		)
	}

	validUsername, usernameViolations, err :=
		usernameValidator.ValidateUsername(username)
	if err != nil {
		return fmt.Errorf("validate username: %w", err)
	}

	if !validUsername {
		return fmt.Errorf(
			"username violates username policy: %d violations",
			usernameViolations,
		)
	}

	passwordValidator, err := sanitizer.NewPasswordValidator()
	if err != nil {
		return fmt.Errorf(
			"initialize password validator: %w",
			err,
		)
	}

	validPassword, passwordViolations, err :=
		passwordValidator.ValidateNewPassword(plainPassword)
	if err != nil {
		return fmt.Errorf("validate password: %w", err)
	}

	if !validPassword {
		return fmt.Errorf(
			"password violates password policy: %d violations",
			passwordViolations,
		)
	}

	passwordHash, err := password.NewArgon2id().Hash(plainPassword)
	if err != nil {
		return fmt.Errorf("hash password: %w", err)
	}

	ctx, cancel := context.WithTimeout(
		context.Background(),
		10*time.Second,
	)
	defer cancel()

	pool, err := database.Open(ctx, cfg.Database)
	if err != nil {
		return fmt.Errorf("open database: %w", err)
	}
	defer pool.Close()

	const insertQuery = `
	INSERT INTO public.users (
		id,
		username,
		password_hash,
		status
	)
	VALUES (
		gen_random_uuid(),
		$1,
		$2,
		'ACTIVE'
	)
	ON CONFLICT DO NOTHING
	RETURNING id::text
`

	var userID string

	err = pool.QueryRow(
		ctx,
		insertQuery,
		username,
		passwordHash,
	).Scan(&userID)

	switch {
	case err == nil:
		fmt.Println("Development user seed created.")
		fmt.Printf("User ID  : %s\n", userID)
		fmt.Printf("Username : %s\n", username)
		fmt.Println("Status   : ACTIVE")

	case errors.Is(err, pgx.ErrNoRows):
		if err := reportExistingAccount(ctx, pool, username); err != nil {
			return err
		}

	default:
		return fmt.Errorf("insert development user seed: %w", err)
	}

	if err := seedDevelopmentProfileStatistics(ctx, pool, username); err != nil {
		return fmt.Errorf("seed development Profile statistics: %w", err)
	}

	fmt.Println("Development Profile statistics seed checked (dummy values only fill empty counters).")
	return nil
}


func seedDevelopmentProfileStatistics(
	ctx context.Context,
	pool *pgxpool.Pool,
	username string,
) error {
	const userQuery = `
SELECT id::text
FROM public.users
WHERE LOWER(username COLLATE "C") = LOWER($1::text COLLATE "C")
  AND deleted_at IS NULL
  AND status = 'ACTIVE'
`

	var userID string
	if err := pool.QueryRow(ctx, userQuery, username).Scan(&userID); err != nil {
		return fmt.Errorf("find active development member: %w", err)
	}

	location, err := time.LoadLocation("Asia/Jakarta")
	if err != nil {
		return fmt.Errorf("load Season timezone: %w", err)
	}
	now := time.Now().In(location)
	seasonStart := time.Date(now.Year(), now.Month(), 1, 0, 0, 0, 0, location)

	tx, err := pool.Begin(ctx)
	if err != nil {
		return fmt.Errorf("begin Profile statistics seed transaction: %w", err)
	}
	defer func() {
		_ = tx.Rollback(ctx)
	}()

	const lifetimeQuery = `
INSERT INTO public.user_profile_statistics (
    user_id,
    posts_count,
    contributions_count,
    connections_count,
    impact_count
)
VALUES ($1::uuid, 12, 8, 17, 31)
ON CONFLICT (user_id) DO UPDATE
SET
    posts_count = EXCLUDED.posts_count,
    contributions_count = EXCLUDED.contributions_count,
    connections_count = EXCLUDED.connections_count,
    impact_count = EXCLUDED.impact_count,
    updated_at = CURRENT_TIMESTAMP
WHERE public.user_profile_statistics.posts_count = 0
  AND public.user_profile_statistics.contributions_count = 0
  AND public.user_profile_statistics.connections_count = 0
  AND public.user_profile_statistics.impact_count = 0
`
	lifetimeTag, err := tx.Exec(ctx, lifetimeQuery, userID)
	if err != nil {
		return fmt.Errorf("seed cumulative counters: %w", err)
	}

	const seasonQuery = `
INSERT INTO public.user_profile_season_statistics (
    user_id,
    season_start,
    posts_actual,
    posts_baseline,
    contributions_actual,
    contributions_baseline,
    connections_actual,
    connections_baseline,
    impact_actual,
    impact_baseline
)
VALUES ($1::uuid, $2::date, 12, 10, 8, 9, 17, 17, 31, 25)
ON CONFLICT (user_id, season_start) DO UPDATE
SET
    posts_actual = EXCLUDED.posts_actual,
    posts_baseline = EXCLUDED.posts_baseline,
    contributions_actual = EXCLUDED.contributions_actual,
    contributions_baseline = EXCLUDED.contributions_baseline,
    connections_actual = EXCLUDED.connections_actual,
    connections_baseline = EXCLUDED.connections_baseline,
    impact_actual = EXCLUDED.impact_actual,
    impact_baseline = EXCLUDED.impact_baseline,
    updated_at = CURRENT_TIMESTAMP
WHERE public.user_profile_season_statistics.posts_actual = 0
  AND public.user_profile_season_statistics.contributions_actual = 0
  AND public.user_profile_season_statistics.connections_actual = 0
  AND public.user_profile_season_statistics.impact_actual = 0
  AND public.user_profile_season_statistics.posts_baseline IS NULL
  AND public.user_profile_season_statistics.contributions_baseline IS NULL
  AND public.user_profile_season_statistics.connections_baseline IS NULL
  AND public.user_profile_season_statistics.impact_baseline IS NULL
`
	seasonTag, err := tx.Exec(
		ctx,
		seasonQuery,
		userID,
		seasonStart.Format("2006-01-02"),
	)
	if err != nil {
		return fmt.Errorf("seed Season counters: %w", err)
	}

	if err := tx.Commit(ctx); err != nil {
		return fmt.Errorf("commit Profile statistics seed: %w", err)
	}

	if lifetimeTag.RowsAffected() == 0 || seasonTag.RowsAffected() == 0 {
		fmt.Println("Existing non-empty Profile statistics were preserved.")
	}
	return nil
}

func reportExistingAccount(
	ctx context.Context,
	pool *pgxpool.Pool,
	username string,
) error {
	const query = `
	SELECT
		id::text,
		status
	FROM public.users
	WHERE LOWER(username COLLATE "C") =
	      LOWER($1::text COLLATE "C")
	  AND deleted_at IS NULL
`

	var (
		userID string
		status string
	)

	err := pool.QueryRow(
		ctx,
		query,
		username,
	).Scan(&userID, &status)

	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return errors.New(
				"seed insert was skipped by a conflicting unique value; matching active username was not found",
			)
		}

		return fmt.Errorf("inspect existing development account: %w", err)
	}

	fmt.Println("Development user already exists.")
	fmt.Printf("User ID  : %s\n", userID)
	fmt.Printf("Username : %s\n", username)
	fmt.Printf("Status   : %s\n", status)
	fmt.Println("Existing account and password were not modified.")

	return nil
}
