package postgres

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"fmt"
	"net"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

const (
	authPersistenceTestDatabaseEnv = "LOGIN_FLOW_TEST_DATABASE_URL"

	authPersistenceTestConnectTimeout = 5 * time.Second
	authPersistenceTestQueryTimeout   = 15 * time.Second
	authPersistenceTestCleanupTimeout = 5 * time.Second
)

// openAuthPersistenceTestPool creates a PostgreSQL connection pool
// exclusively for authentication persistence integration tests.
//
// Safety requirements:
//   - LOGIN_FLOW_TEST_DATABASE_URL must be explicitly configured.
//   - Database name must end with "_test".
//   - Database host must be localhost or a loopback IP.
//   - Required authentication tables must already exist.
//
// This helper never creates, migrates, truncates, or resets a database.
func openAuthPersistenceTestPool(t *testing.T) *pgxpool.Pool {
	t.Helper()

	databaseURL := strings.TrimSpace(
		os.Getenv(authPersistenceTestDatabaseEnv),
	)

	if databaseURL == "" {
		t.Skip(
			"PostgreSQL integration tests skipped: " +
				authPersistenceTestDatabaseEnv +
				" is not configured",
		)
	}

	config, err := pgxpool.ParseConfig(databaseURL)
	if err != nil {
		t.Fatalf(
			"parse PostgreSQL integration test configuration: %v",
			err,
		)
	}

	if config.ConnConfig == nil {
		t.Fatal("PostgreSQL connection configuration is unavailable")
	}

	databaseName := strings.TrimSpace(
		config.ConnConfig.Database,
	)

	if databaseName == "" ||
		!strings.HasSuffix(
			strings.ToLower(databaseName),
			"_test",
		) {
		t.Fatalf(
			"unsafe integration database name %q: database name must end with _test",
			databaseName,
		)
	}

	host := strings.TrimSpace(config.ConnConfig.Host)

	if !isAuthPersistenceTestLoopbackHost(host) {
		t.Fatalf(
			"unsafe integration database host %q: only localhost and loopback IP addresses are allowed",
			host,
		)
	}

	config.ConnConfig.ConnectTimeout = authPersistenceTestConnectTimeout
	config.MaxConns = 8
	config.MinConns = 0

	pool, err := pgxpool.NewWithConfig(
		context.Background(),
		config,
	)
	if err != nil {
		t.Fatalf(
			"create PostgreSQL integration test pool: %v",
			err,
		)
	}

	t.Cleanup(func() {
		pool.Close()
	})

	ctx, cancel := context.WithTimeout(
		context.Background(),
		authPersistenceTestQueryTimeout,
	)
	defer cancel()

	if err := pool.Ping(ctx); err != nil {
		t.Fatalf(
			"ping PostgreSQL integration test database: %v",
			err,
		)
	}

	var connectedDatabase string

	if err := pool.QueryRow(
		ctx,
		`SELECT current_database()`,
	).Scan(&connectedDatabase); err != nil {
		t.Fatalf(
			"read connected PostgreSQL database name: %v",
			err,
		)
	}

	if !strings.EqualFold(connectedDatabase, databaseName) {
		t.Fatalf(
			"connected database mismatch: configured=%q connected=%q",
			databaseName,
			connectedDatabase,
		)
	}

	assertAuthPersistenceTestSchema(
		t,
		ctx,
		pool,
	)

	return pool
}

// isAuthPersistenceTestLoopbackHost accepts only local database hosts.
func isAuthPersistenceTestLoopbackHost(host string) bool {
	if strings.EqualFold(host, "localhost") {
		return true
	}

	ip := net.ParseIP(host)

	return ip != nil && ip.IsLoopback()
}

// authPersistenceTestContext returns a bounded context for test operations.
//
// The context is canceled automatically when the test finishes.
func authPersistenceTestContext(t *testing.T) context.Context {
	t.Helper()

	ctx, cancel := context.WithTimeout(
		context.Background(),
		authPersistenceTestQueryTimeout,
	)

	t.Cleanup(cancel)

	return ctx
}

// assertAuthPersistenceTestSchema verifies the required database tables.
//
// Schema creation and migrations are intentionally external operations.
// Trigger behavior and lifecycle constraints will be verified by the
// integration scenarios themselves.

func assertAuthPersistenceTestSchema(
	t *testing.T,
	ctx context.Context,
	pool *pgxpool.Pool,
) {
	t.Helper()

	requiredTables := []string{
		"public.users",
		"public.auth_email_otp_challenges",
		"public.auth_email_otp_deliveries",
		"public.auth_registration_grants",
		"public.auth_account_recovery_grants",
		"public.user_experience_fixture_runs",
		"public.user_experience_rewards",
		"public.user_experience_notifications",
	}

	for _, table := range requiredTables {
		var exists bool

		err := pool.QueryRow(
			ctx,
			`SELECT to_regclass($1) IS NOT NULL`,
			table,
		).Scan(&exists)

		if err != nil {
			t.Fatalf(
				"check required integration test table %s: %v",
				table,
				err,
			)
		}

		if !exists {
			t.Fatalf(
				"required table %s is missing; apply authentication migrations first",
				table,
			)
		}
	}
}


	var photoCooldownColumnExists bool
	if err := pool.QueryRow(
		ctx,
		`SELECT EXISTS (
			SELECT 1
			FROM information_schema.columns
			WHERE table_schema = 'public'
			  AND table_name = 'users'
			  AND column_name = 'profile_photo_changed_at'
		)`,
	).Scan(&photoCooldownColumnExists); err != nil {
		t.Fatalf("check profile photo cooldown migration: %v", err)
	}
	if !photoCooldownColumnExists {
		t.Fatal("required column public.users.profile_photo_changed_at is missing; apply migration 000021")
	}
}

// newAuthPersistenceTestUUID returns a unique RFC 4122 version 4 UUID.
func newAuthPersistenceTestUUID(t *testing.T) string {
	t.Helper()

	var value [16]byte

	if _, err := rand.Read(value[:]); err != nil {
		t.Fatalf(
			"generate integration test UUID: %v",
			err,
		)
	}

	value[6] = (value[6] & 0x0f) | 0x40
	value[8] = (value[8] & 0x3f) | 0x80

	encoded := hex.EncodeToString(value[:])

	return fmt.Sprintf(
		"%s-%s-%s-%s-%s",
		encoded[0:8],
		encoded[8:12],
		encoded[12:16],
		encoded[16:20],
		encoded[20:32],
	)
}

// newAuthPersistenceTestUsername returns a unique lowercase username.
func newAuthPersistenceTestUsername(t *testing.T) string {
	t.Helper()

	id := strings.ReplaceAll(
		newAuthPersistenceTestUUID(t),
		"-",
		"",
	)

	return "it" + id[:16]
}

// registerAuthPersistenceCleanup registers cleanup for test-owned data.
//
// Call this after opening the pool so cleanup executes before pool.Close().
func registerAuthPersistenceCleanup(
	t *testing.T,
	cleanup func(context.Context) error,
) {
	t.Helper()

	if cleanup == nil {
		t.Fatal("integration test cleanup function is nil")
	}

	t.Cleanup(func() {
		ctx, cancel := context.WithTimeout(
			context.Background(),
			authPersistenceTestCleanupTimeout,
		)
		defer cancel()

		if err := cleanup(ctx); err != nil {
			t.Errorf(
				"clean up PostgreSQL integration test data: %v",
				err,
			)
		}
	})
}
