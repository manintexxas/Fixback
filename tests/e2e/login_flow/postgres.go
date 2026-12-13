package login_flow

import (
	"context"
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"errors"
	"fmt"
	"net"
	"strconv"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
)

type postgresAudit struct {
	conn *pgx.Conn
}

type testAccount struct {
	ID       string
	Username string
	Status   string
}

func openPostgresAudit(ctx context.Context, databaseURL string) (*postgresAudit, error) {
	config, err := pgx.ParseConfig(databaseURL)
	if err != nil {
		return nil, fmt.Errorf("parse PostgreSQL test DSN: %w", err)
	}

	host := strings.Trim(strings.ToLower(config.Host), "[]")
	ip := net.ParseIP(host)
	if host != "localhost" && (ip == nil || !ip.IsLoopback()) {
		return nil, fmt.Errorf("refusing PostgreSQL host %q: test database connections must use a loopback host", config.Host)
	}

	conn, err := pgx.ConnectConfig(ctx, config)
	if err != nil {
		return nil, fmt.Errorf("connect PostgreSQL test database: %w", err)
	}
	return &postgresAudit{conn: conn}, nil
}

func (p *postgresAudit) close(ctx context.Context) error {
	if p == nil || p.conn == nil {
		return nil
	}
	return p.conn.Close(ctx)
}

func (p *postgresAudit) findActiveUser(ctx context.Context, username string) (testAccount, error) {
	var account testAccount
	err := p.conn.QueryRow(ctx, `
		SELECT id::text, username, status
		FROM public.users
		WHERE LOWER(username COLLATE "C") = LOWER($1 COLLATE "C")
		  AND deleted_at IS NULL
		LIMIT 1
	`, username).Scan(&account.ID, &account.Username, &account.Status)
	if err != nil {
		return testAccount{}, fmt.Errorf("find active test account: %w", err)
	}
	if account.Status != "ACTIVE" {
		return testAccount{}, fmt.Errorf("configured test account must be ACTIVE, got %q", account.Status)
	}
	return account, nil
}

func (p *postgresAudit) assertFamilyPersisted(ctx context.Context, account testAccount, familyID string) error {
	var persisted bool
	if err := p.conn.QueryRow(ctx, `
		SELECT EXISTS (
			SELECT 1
			FROM public.refresh_sessions
			WHERE family_id = $1::uuid AND user_id = $2::uuid
		)
	`, familyID, account.ID).Scan(&persisted); err != nil {
		return fmt.Errorf("verify session persistence before login response: %w", err)
	}
	if !persisted {
		return fmt.Errorf("login returned tokens before a durable session family was visible")
	}
	return nil
}

func (p *postgresAudit) assertNoActiveSessions(ctx context.Context, account testAccount) error {
	var activeSessions int
	if err := p.conn.QueryRow(ctx, `
		SELECT COUNT(*)
		FROM public.refresh_sessions
		WHERE user_id = $1::uuid AND revoked_at IS NULL
	`, account.ID).Scan(&activeSessions); err != nil {
		return fmt.Errorf("inspect active sessions after logout-all: %w", err)
	}
	if activeSessions != 0 {
		return fmt.Errorf("logout-all left %d active refresh sessions", activeSessions)
	}
	return nil
}

func (p *postgresAudit) assertStorageInvariants(ctx context.Context, account testAccount, plainPassword string, refreshPepper []byte, startedAt time.Time, familyIDs, rawSecrets, rawRefreshTokens []string) error {
	var duplicateActiveUsernames int
	if err := p.conn.QueryRow(ctx, `
		SELECT COUNT(*)
		FROM (
			SELECT LOWER(username COLLATE "C")
			FROM public.users
			WHERE deleted_at IS NULL
			GROUP BY LOWER(username COLLATE "C")
			HAVING COUNT(*) > 1
		) duplicate_usernames
	`).Scan(&duplicateActiveUsernames); err != nil {
		return fmt.Errorf("check case-insensitive username uniqueness: %w", err)
	}
	if duplicateActiveUsernames != 0 {
		return fmt.Errorf("database contains %d case-insensitive active username collisions", duplicateActiveUsernames)
	}

	var lowercaseOnlyConstraint bool
	if err := p.conn.QueryRow(ctx, `
		SELECT EXISTS (
			SELECT 1
			FROM pg_constraint
			WHERE conrelid = 'public.users'::regclass
			  AND contype = 'c'
			  AND pg_get_constraintdef(oid) ILIKE '%lower%username%'
		)
	`).Scan(&lowercaseOnlyConstraint); err != nil {
		return fmt.Errorf("inspect username casing constraints: %w", err)
	}
	if lowercaseOnlyConstraint {
		return fmt.Errorf("database enforces lowercase-only username storage; requirement is case-insensitive lookup with original casing preserved")
	}

	var activeCaseInsensitiveUniqueIndex bool
	if err := p.conn.QueryRow(ctx, `
		SELECT EXISTS (
			SELECT 1
			FROM pg_indexes
			WHERE schemaname = 'public'
			  AND tablename = 'users'
			  AND indexdef ILIKE 'CREATE UNIQUE INDEX%'
			  AND indexdef ILIKE '%lower%username%'
			  AND indexdef ILIKE '%deleted_at IS NULL%'
		)
	`).Scan(&activeCaseInsensitiveUniqueIndex); err != nil {
		return fmt.Errorf("inspect active username unique index: %w", err)
	}
	if !activeCaseInsensitiveUniqueIndex {
		return fmt.Errorf("missing partial unique index for case-insensitive active usernames")
	}

	var invalidActiveFamilies, invalidTokenHashes, invalidRevocationStates int
	if err := p.conn.QueryRow(ctx, `
		SELECT COUNT(*) FROM (
			SELECT family_id
			FROM public.refresh_sessions
			WHERE revoked_at IS NULL
			GROUP BY family_id
			HAVING COUNT(*) > 1
		) active_families
	`).Scan(&invalidActiveFamilies); err != nil {
		return fmt.Errorf("check active refresh-token family uniqueness: %w", err)
	}
	if err := p.conn.QueryRow(ctx, `
		SELECT COUNT(*)
		FROM public.refresh_sessions
		WHERE OCTET_LENGTH(token_hash) <> 32
	`).Scan(&invalidTokenHashes); err != nil {
		return fmt.Errorf("check refresh-token digest length: %w", err)
	}
	if err := p.conn.QueryRow(ctx, `
		SELECT COUNT(*)
		FROM public.refresh_sessions
		WHERE (revoked_at IS NULL AND revocation_reason IS NOT NULL)
		   OR (revoked_at IS NOT NULL AND revocation_reason IS NULL)
		   OR (replaced_by_id IS NOT NULL AND (revoked_at IS NULL OR revocation_reason <> 'ROTATED'))
		   OR (revocation_reason = 'ROTATED' AND replaced_by_id IS NULL)
	`).Scan(&invalidRevocationStates); err != nil {
		return fmt.Errorf("check refresh-session state consistency: %w", err)
	}
	if invalidActiveFamilies != 0 || invalidTokenHashes != 0 || invalidRevocationStates != 0 {
		return fmt.Errorf("refresh-session invariants failed: active_families=%d invalid_hashes=%d invalid_revocation_states=%d", invalidActiveFamilies, invalidTokenHashes, invalidRevocationStates)
	}

	var invalidReplacementLinks, invalidFamilyGenerations int
	if err := p.conn.QueryRow(ctx, `
		SELECT COUNT(*)
		FROM public.refresh_sessions previous
		LEFT JOIN public.refresh_sessions replacement ON replacement.id = previous.replaced_by_id
		WHERE previous.replaced_by_id IS NOT NULL
		  AND (replacement.id IS NULL
		       OR replacement.user_id <> previous.user_id
		       OR replacement.family_id <> previous.family_id
		       OR replacement.generation <> previous.generation + 1)
	`).Scan(&invalidReplacementLinks); err != nil {
		return fmt.Errorf("check refresh-token replacement chain: %w", err)
	}
	if err := p.conn.QueryRow(ctx, `
		SELECT COUNT(*)
		FROM (
			SELECT family_id, generation
			FROM public.refresh_sessions
			GROUP BY family_id, generation
			HAVING COUNT(*) > 1
		) duplicate_generations
	`).Scan(&invalidFamilyGenerations); err != nil {
		return fmt.Errorf("check refresh-session generation uniqueness: %w", err)
	}
	if invalidReplacementLinks != 0 || invalidFamilyGenerations != 0 {
		return fmt.Errorf("refresh family chain invariants failed: invalid_replacement_links=%d duplicate_generations=%d", invalidReplacementLinks, invalidFamilyGenerations)
	}

	var uniqueTokenHashIndex bool
	if err := p.conn.QueryRow(ctx, `
		SELECT EXISTS (
			SELECT 1
			FROM pg_indexes
			WHERE schemaname = 'public'
			  AND tablename = 'refresh_sessions'
			  AND indexdef ILIKE 'CREATE UNIQUE INDEX%'
			  AND indexdef ILIKE '%(token_hash)%'
		)
	`).Scan(&uniqueTokenHashIndex); err != nil {
		return fmt.Errorf("inspect refresh-token digest uniqueness index: %w", err)
	}
	if !uniqueTokenHashIndex {
		return fmt.Errorf("missing unique index for refresh-token digests")
	}

	if len(refreshPepper) < 32 {
		return fmt.Errorf("refresh-token test pepper must contain at least 32 bytes")
	}
	storedDigests := make(map[string]struct{})
	rows, err := p.conn.Query(ctx, `
		SELECT token_hash
		FROM public.refresh_sessions
		WHERE user_id = $1::uuid
	`, account.ID)
	if err != nil {
		return fmt.Errorf("read test-account refresh-token digests: %w", err)
	}
	for rows.Next() {
		var digest []byte
		if err := rows.Scan(&digest); err != nil {
			rows.Close()
			return fmt.Errorf("read refresh-token digest: %w", err)
		}
		storedDigests[hex.EncodeToString(digest)] = struct{}{}
	}
	if err := rows.Err(); err != nil {
		rows.Close()
		return fmt.Errorf("iterate refresh-token digests: %w", err)
	}
	rows.Close()
	for _, rawToken := range rawRefreshTokens {
		digest, err := keyedRefreshDigest(rawToken, refreshPepper)
		if err != nil {
			return fmt.Errorf("derive expected refresh-token digest: %w", err)
		}
		if _, exists := storedDigests[hex.EncodeToString(digest)]; !exists {
			return fmt.Errorf("an issued refresh token has no matching HMAC-SHA-256 digest in refresh_sessions")
		}
	}

	var passwordHash string
	if err := p.conn.QueryRow(ctx, `
		SELECT password_hash FROM public.users WHERE id = $1::uuid
	`, account.ID).Scan(&passwordHash); err != nil {
		return fmt.Errorf("inspect stored password-hash format: %w", err)
	}
	if passwordHash == "" || passwordHash == plainPassword {
		return fmt.Errorf("test account password is empty or appears to be stored in plaintext")
	}
	if err := validateArgon2idBaseline(passwordHash); err != nil {
		return err
	}
	rawSecrets = append(rawSecrets, passwordHash)

	var rawTokenColumns, authEventSecretColumns int
	if err := p.conn.QueryRow(ctx, `
		SELECT COUNT(*)
		FROM information_schema.columns
		WHERE table_schema = 'public'
		  AND table_name = 'refresh_sessions'
		  AND column_name ILIKE '%token%'
		  AND column_name <> 'token_hash'
	`).Scan(&rawTokenColumns); err != nil {
		return fmt.Errorf("inspect refresh-session secret columns: %w", err)
	}
	if rawTokenColumns != 0 {
		return fmt.Errorf("refresh_sessions contains %d token-related columns besides token_hash", rawTokenColumns)
	}
	if err := p.conn.QueryRow(ctx, `
		SELECT COUNT(*)
		FROM information_schema.columns
		WHERE table_schema = 'public'
		  AND table_name = 'auth_events'
		  AND column_name ~* '(password|token|secret|credential)'
	`).Scan(&authEventSecretColumns); err != nil {
		return fmt.Errorf("inspect authentication-event secret columns: %w", err)
	}
	if authEventSecretColumns != 0 {
		return fmt.Errorf("auth_events contains %d credential- or secret-related columns", authEventSecretColumns)
	}
	for _, secret := range rawSecrets {
		if secret == "" {
			continue
		}
		var leakedAuditEvent, leakedSessionValue bool
		if err := p.conn.QueryRow(ctx, `
			SELECT EXISTS (
				SELECT 1
				FROM public.auth_events AS event_row
				WHERE STRPOS(TO_JSONB(event_row)::text, $1) > 0
			)
		`, secret).Scan(&leakedAuditEvent); err != nil {
			return fmt.Errorf("inspect authentication events for raw credential values: %w", err)
		}
		if leakedAuditEvent {
			return fmt.Errorf("authentication event storage contains a raw credential value")
		}
		if err := p.conn.QueryRow(ctx, `
			SELECT EXISTS (
				SELECT 1
				FROM public.refresh_sessions AS session_row
				WHERE STRPOS(TO_JSONB(session_row)::text, $1) > 0
			)
		`, secret).Scan(&leakedSessionValue); err != nil {
			return fmt.Errorf("inspect refresh-session rows for raw credential values: %w", err)
		}
		if leakedSessionValue {
			return fmt.Errorf("refresh-session storage contains a raw credential value")
		}
	}

	var successfulEvents, failedEvents, failuresWithoutReason int
	if err := p.conn.QueryRow(ctx, `
		SELECT
			COUNT(*) FILTER (WHERE result = 'SUCCESS'),
			COUNT(*) FILTER (WHERE result = 'FAILURE'),
			COUNT(*) FILTER (WHERE result = 'FAILURE' AND NULLIF(BTRIM(reason_code), '') IS NULL)
		FROM public.auth_events
		WHERE user_id = $1::uuid
		  AND occurred_at >= $2
	`, account.ID, startedAt).Scan(&successfulEvents, &failedEvents, &failuresWithoutReason); err != nil {
		return fmt.Errorf("inspect authentication audit events: %w", err)
	}
	if successfulEvents == 0 {
		return fmt.Errorf("no SUCCESS auth event was recorded for the test account during the suite")
	}
	if failedEvents == 0 {
		return fmt.Errorf("no FAILURE auth event was recorded for the known-user invalid-password scenario")
	}
	if failuresWithoutReason != 0 {
		return fmt.Errorf("%d failed authentication events are missing a safe reason code", failuresWithoutReason)
	}

	for _, familyID := range familyIDs {
		var rowCount int
		if err := p.conn.QueryRow(ctx, `
			SELECT COUNT(*)
			FROM public.refresh_sessions
			WHERE family_id = $1::uuid AND user_id = $2::uuid
		`, familyID, account.ID).Scan(&rowCount); err != nil {
			return fmt.Errorf("inspect session family %s: %w", familyID, err)
		}
		if rowCount == 0 {
			return fmt.Errorf("access token session family %s has no corresponding database session rows", familyID)
		}
	}

	return nil
}

func keyedRefreshDigest(raw string, pepper []byte) ([]byte, error) {
	rawBytes, err := base64.RawURLEncoding.DecodeString(raw)
	if err != nil || len(rawBytes) != 32 || base64.RawURLEncoding.EncodeToString(rawBytes) != raw {
		return nil, fmt.Errorf("refresh token is not a canonical 32-byte base64url value")
	}
	mac := hmac.New(sha256.New, pepper)
	if _, err := mac.Write(rawBytes); err != nil {
		return nil, fmt.Errorf("compute refresh-token HMAC: %w", err)
	}
	return mac.Sum(nil), nil
}

func validateArgon2idBaseline(encoded string) error {
	parts := strings.Split(encoded, "$")
	if len(parts) != 6 || parts[0] != "" || parts[1] != "argon2id" || parts[2] != "v=19" {
		return fmt.Errorf("test account password is not stored using Argon2id version 19")
	}

	parameters := make(map[string]uint64, 3)
	for _, item := range strings.Split(parts[3], ",") {
		key, value, found := strings.Cut(item, "=")
		if !found || (key != "m" && key != "t" && key != "p") {
			return fmt.Errorf("Argon2id parameter encoding is malformed")
		}
		if _, duplicate := parameters[key]; duplicate {
			return fmt.Errorf("Argon2id parameter encoding contains a duplicate key")
		}
		parsed, err := strconv.ParseUint(value, 10, 32)
		if err != nil {
			return fmt.Errorf("Argon2id parameter encoding is malformed")
		}
		parameters[key] = parsed
	}
	if len(parameters) != 3 || parameters["m"] < 19*1024 || parameters["m"] > 64*1024 || parameters["t"] < 2 || parameters["t"] > 10 || parameters["p"] < 1 || parameters["p"] > 8 {
		return fmt.Errorf("Argon2id profile is outside the accepted baseline (memory 19456..65536 KiB, iterations 2..10, parallelism 1..8)")
	}

	salt, saltErr := base64.RawStdEncoding.DecodeString(parts[4])
	key, keyErr := base64.RawStdEncoding.DecodeString(parts[5])
	if saltErr != nil || keyErr != nil || len(salt) < 16 || len(key) < 32 {
		return fmt.Errorf("Argon2id salt or derived-key length is below the required baseline")
	}
	return nil
}

func (p *postgresAudit) assertUsernameReuseAndCasing(ctx context.Context) error {
	tx, err := p.conn.Begin(ctx)
	if err != nil {
		return fmt.Errorf("begin username constraint probe: %w", err)
	}
	defer func() {
		_ = tx.Rollback(context.Background())
	}()

	suffix, err := randomSuffix()
	if err != nil {
		return err
	}
	probeUsername := "FxCaseProbe" + strings.ReplaceAll(suffix, "-", "")
	firstID, err := randomUUID()
	if err != nil {
		return err
	}
	if _, err := tx.Exec(ctx, `
		INSERT INTO public.users (id, username, password_hash, status)
		VALUES ($1::uuid, $2, 'test-only-invalid-password-hash', 'ACTIVE')
	`, firstID, probeUsername); err != nil {
		return fmt.Errorf("insert mixed-case username probe: %w", err)
	}
	eventID, err := randomUUID()
	if err != nil {
		return err
	}
	if _, err := tx.Exec(ctx, `
		INSERT INTO public.auth_events (id, user_id, event_type, result)
		VALUES ($1::uuid, $2::uuid, 'LOGIN', 'SUCCESS')
	`, eventID, firstID); err != nil {
		return fmt.Errorf("create historical activity for username probe: %w", err)
	}
	if _, err := tx.Exec(ctx, `
		UPDATE public.users SET deleted_at = NOW(), updated_at = NOW()
		WHERE id = $1::uuid
	`, firstID); err != nil {
		return fmt.Errorf("soft-delete username probe: %w", err)
	}

	secondID, err := randomUUID()
	if err != nil {
		return err
	}
	secondUsername := strings.ToUpper(probeUsername)
	if _, err := tx.Exec(ctx, `
		INSERT INTO public.users (id, username, password_hash, status)
		VALUES ($1::uuid, $2, 'test-only-invalid-password-hash', 'ACTIVE')
	`, secondID, secondUsername); err != nil {
		return fmt.Errorf("reuse soft-deleted username with different casing: %w", err)
	}

	var storedUsername string
	if err := tx.QueryRow(ctx, `SELECT username FROM public.users WHERE id = $1::uuid`, secondID).Scan(&storedUsername); err != nil {
		return fmt.Errorf("read username casing probe: %w", err)
	}
	if storedUsername != secondUsername {
		return fmt.Errorf("database changed original username casing: stored=%q expected=%q", storedUsername, secondUsername)
	}
	var historicalUserID string
	if err := tx.QueryRow(ctx, `
		SELECT user_id::text FROM public.auth_events WHERE id = $1::uuid
	`, eventID).Scan(&historicalUserID); err != nil {
		return fmt.Errorf("read historical activity after username reuse: %w", err)
	}
	if historicalUserID != firstID {
		return fmt.Errorf("historical activity was reassigned after username reuse: got user_id=%q want old user_id=%q", historicalUserID, firstID)
	}

	if _, err := tx.Exec(ctx, "SAVEPOINT duplicate_username_probe"); err != nil {
		return fmt.Errorf("create duplicate username savepoint: %w", err)
	}
	thirdID, err := randomUUID()
	if err != nil {
		return err
	}
	_, duplicateErr := tx.Exec(ctx, `
		INSERT INTO public.users (id, username, password_hash, status)
		VALUES ($1::uuid, $2, 'test-only-invalid-password-hash', 'ACTIVE')
	`, thirdID, strings.ToLower(secondUsername))
	if duplicateErr == nil {
		return fmt.Errorf("database accepted a case-insensitive duplicate active username")
	}
	var postgresError *pgconn.PgError
	if !errors.As(duplicateErr, &postgresError) || postgresError.Code != "23505" {
		return fmt.Errorf("case-insensitive duplicate was rejected for an unexpected reason: %v", duplicateErr)
	}
	if _, err := tx.Exec(ctx, "ROLLBACK TO SAVEPOINT duplicate_username_probe"); err != nil {
		return fmt.Errorf("recover duplicate username probe transaction: %w", err)
	}

	return nil
}

func randomUUID() (string, error) {
	var value [16]byte
	if _, err := rand.Read(value[:]); err != nil {
		return "", err
	}
	value[6] = (value[6] & 0x0f) | 0x40
	value[8] = (value[8] & 0x3f) | 0x80
	return fmt.Sprintf("%08x-%04x-%04x-%04x-%012x",
		value[0:4], value[4:6], value[6:8], value[8:10], value[10:16]), nil
}
