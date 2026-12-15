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

		return nil

	case errors.Is(err, pgx.ErrNoRows):
		return reportExistingAccount(ctx, pool, username)

	default:
		return fmt.Errorf("insert development user seed: %w", err)
	}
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
