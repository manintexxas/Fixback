package postgres

import (
	"context"
	"errors"
	"fmt"
	"time"

	domainNotification "FB/internal/domain/notification"
	domainchat "FB/internal/domain/chat"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
)

func (r *ChatRepository) RequestConnection(
	ctx context.Context,
	requesterID string,
	recipientID string,
) (domainchat.Connection, error) {
	if r == nil || r.pool == nil {
		return domainchat.Connection{}, errors.New("chat repository database pool is nil")
	}
	tx, err := r.pool.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return domainchat.Connection{}, fmt.Errorf("begin connection request: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()

	var connection domainchat.Connection
	var acceptedAt pgtype.Timestamptz
	err = tx.QueryRow(ctx, `
INSERT INTO public.user_connections (
    participant_low_id, participant_high_id, requested_by_user_id, status
)
SELECT LEAST(requester.id, recipient.id),
       GREATEST(requester.id, recipient.id),
       requester.id,
       'PENDING'
FROM public.users AS requester
JOIN public.users AS recipient ON recipient.id = $2::uuid
WHERE requester.id = $1::uuid
  AND requester.status = 'ACTIVE' AND requester.deleted_at IS NULL
  AND recipient.status = 'ACTIVE' AND recipient.deleted_at IS NULL
ON CONFLICT (participant_low_id, participant_high_id) DO NOTHING
RETURNING id::text, participant_low_id::text, participant_high_id::text,
          requested_by_user_id::text, status, requested_at, accepted_at
`, requesterID, recipientID).Scan(
		&connection.ID,
		&connection.ParticipantLowID,
		&connection.ParticipantHighID,
		&connection.RequestedByUserID,
		&connection.Status,
		&connection.RequestedAt,
		&acceptedAt,
	)
	if errors.Is(err, pgx.ErrNoRows) {
		// The pair may already exist. Lock it before deciding whether a
		// disconnected relationship can be requested again.
		err = tx.QueryRow(ctx, `
SELECT id::text, participant_low_id::text, participant_high_id::text,
       requested_by_user_id::text, status, requested_at, accepted_at
FROM public.user_connections
WHERE participant_low_id = LEAST($1::uuid, $2::uuid)
  AND participant_high_id = GREATEST($1::uuid, $2::uuid)
FOR UPDATE
`, requesterID, recipientID).Scan(
			&connection.ID,
			&connection.ParticipantLowID,
			&connection.ParticipantHighID,
			&connection.RequestedByUserID,
			&connection.Status,
			&connection.RequestedAt,
			&acceptedAt,
		)
		if errors.Is(err, pgx.ErrNoRows) {
			return domainchat.Connection{}, domainchat.ErrUserNotFound
		}
		if err != nil {
			return domainchat.Connection{}, fmt.Errorf("read existing connection: %w", err)
		}
		switch connection.Status {
		case "PENDING":
			return domainchat.Connection{}, domainchat.ErrConnectionPending
		case "CONNECTED":
			return domainchat.Connection{}, domainchat.ErrAlreadyConnected
		case "DISCONNECTED":
			// Reuse the relationship row but create a new request event identity.
			err = tx.QueryRow(ctx, `
UPDATE public.user_connections
SET requested_by_user_id = $2::uuid,
    status = 'PENDING',
    requested_at = clock_timestamp(),
    accepted_at = NULL,
    updated_at = clock_timestamp()
WHERE id = $1::uuid
RETURNING id::text, participant_low_id::text, participant_high_id::text,
          requested_by_user_id::text, status, requested_at, accepted_at
`, connection.ID, requesterID).Scan(
				&connection.ID,
				&connection.ParticipantLowID,
				&connection.ParticipantHighID,
				&connection.RequestedByUserID,
				&connection.Status,
				&connection.RequestedAt,
				&acceptedAt,
			)
		default:
			return domainchat.Connection{}, domainchat.ErrConnectionNotFound
		}
		if err != nil {
			return domainchat.Connection{}, fmt.Errorf("restart disconnected connection request: %w", err)
		}
	} else if err != nil {
		return domainchat.Connection{}, fmt.Errorf("create connection request: %w", err)
	}

	if acceptedAt.Valid {
		value := acceptedAt.Time.UTC()
		connection.AcceptedAt = &value
	}
	connection.RequestedAt = connection.RequestedAt.UTC()
	recipient := connection.ParticipantLowID
	if recipient == requesterID {
		recipient = connection.ParticipantHighID
	}
	idempotencyKey := "connection-request:" + connection.ID + ":" + connection.RequestedAt.Format(time.RFC3339Nano)
	if err := recordSocialNotification(
		ctx, tx, recipient, requesterID,
		domainNotification.EventConnectionRequested,
		idempotencyKey, "CONNECTION", connection.ID,
		map[string]any{"connection_id": connection.ID},
	); err != nil {
		return domainchat.Connection{}, err
	}
	if err := tx.Commit(ctx); err != nil {
		return domainchat.Connection{}, fmt.Errorf("commit connection request: %w", err)
	}
	return connection, nil
}

func (r *ChatRepository) AcceptConnection(
	ctx context.Context,
	userID string,
	connectionID string,
) (domainchat.Connection, error) {
	if r == nil || r.pool == nil {
		return domainchat.Connection{}, errors.New("chat repository database pool is nil")
	}
	tx, err := r.pool.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return domainchat.Connection{}, fmt.Errorf("begin connection acceptance: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()

	connection, err := scanConnectionForUpdate(ctx, tx, connectionID)
	if err != nil {
		return domainchat.Connection{}, err
	}
	if userID != connection.ParticipantLowID && userID != connection.ParticipantHighID {
		return domainchat.Connection{}, domainchat.ErrConnectionForbidden
	}
	if userID == connection.RequestedByUserID {
		return domainchat.Connection{}, domainchat.ErrConnectionForbidden
	}
	if connection.Status != "PENDING" {
		return domainchat.Connection{}, domainchat.ErrConnectionNotPending
	}

	var acceptedAt time.Time
	err = tx.QueryRow(ctx, `
UPDATE public.user_connections
SET status = 'CONNECTED',
    accepted_at = clock_timestamp(),
    updated_at = clock_timestamp()
WHERE id = $1::uuid
RETURNING accepted_at
`, connectionID).Scan(&acceptedAt)
	if err != nil {
		return domainchat.Connection{}, fmt.Errorf("accept connection request: %w", err)
	}
	connection.Status = "CONNECTED"
	connection.AcceptedAt = &acceptedAt
	connection.RequestedAt = connection.RequestedAt.UTC()
	connection.AcceptedAt = func() *time.Time {
		value := acceptedAt.UTC()
		return &value
	}()

	if err := recordSocialNotification(
		ctx, tx, connection.RequestedByUserID, userID,
		domainNotification.EventConnectionAccepted,
		"connection-accepted:"+connection.ID,
		"CONNECTION", connection.ID,
		map[string]any{"connection_id": connection.ID},
	); err != nil {
		return domainchat.Connection{}, err
	}
	if err := tx.Commit(ctx); err != nil {
		return domainchat.Connection{}, fmt.Errorf("commit connection acceptance: %w", err)
	}
	return connection, nil
}

func (r *ChatRepository) DeclineConnection(
	ctx context.Context,
	userID string,
	connectionID string,
) error {
	if r == nil || r.pool == nil {
		return errors.New("chat repository database pool is nil")
	}
	tx, err := r.pool.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return fmt.Errorf("begin connection decline: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()

	connection, err := scanConnectionForUpdate(ctx, tx, connectionID)
	if err != nil {
		return err
	}
	if userID != connection.ParticipantLowID && userID != connection.ParticipantHighID {
		return domainchat.ErrConnectionForbidden
	}
	if userID == connection.RequestedByUserID {
		return domainchat.ErrConnectionForbidden
	}
	if connection.Status != "PENDING" {
		return domainchat.ErrConnectionNotPending
	}
	if _, err := tx.Exec(ctx, `
UPDATE public.user_connections
SET status = 'DISCONNECTED', updated_at = clock_timestamp()
WHERE id = $1::uuid
`, connectionID); err != nil {
		return fmt.Errorf("decline connection request: %w", err)
	}
	if err := tx.Commit(ctx); err != nil {
		return fmt.Errorf("commit connection decline: %w", err)
	}
	return nil
}

func (r *ChatRepository) DisconnectConnection(
	ctx context.Context,
	userID string,
	connectionID string,
) error {
	if r == nil || r.pool == nil {
		return errors.New("chat repository database pool is nil")
	}
	tx, err := r.pool.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return fmt.Errorf("begin disconnect: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()

	connection, err := scanConnectionForUpdate(ctx, tx, connectionID)
	if err != nil {
		return err
	}
	if userID != connection.ParticipantLowID && userID != connection.ParticipantHighID {
		return domainchat.ErrConnectionForbidden
	}
	if connection.Status != "CONNECTED" {
		return domainchat.ErrNotConnected
	}
	if _, err := tx.Exec(ctx, `
UPDATE public.user_connections
SET status = 'DISCONNECTED', updated_at = clock_timestamp()
WHERE id = $1::uuid AND status = 'CONNECTED'
`, connectionID); err != nil {
		return fmt.Errorf("disconnect users: %w", err)
	}
	if err := tx.Commit(ctx); err != nil {
		return fmt.Errorf("commit disconnect: %w", err)
	}
	return nil
}

func scanConnectionForUpdate(
	ctx context.Context,
	tx pgx.Tx,
	connectionID string,
) (domainchat.Connection, error) {
	var (
		connection domainchat.Connection
		acceptedAt pgtype.Timestamptz
	)
	err := tx.QueryRow(ctx, `
SELECT id::text, participant_low_id::text, participant_high_id::text,
       requested_by_user_id::text, status, requested_at, accepted_at
FROM public.user_connections
WHERE id = $1::uuid
FOR UPDATE
`, connectionID).Scan(
		&connection.ID,
		&connection.ParticipantLowID,
		&connection.ParticipantHighID,
		&connection.RequestedByUserID,
		&connection.Status,
		&connection.RequestedAt,
		&acceptedAt,
	)
	if errors.Is(err, pgx.ErrNoRows) {
		return domainchat.Connection{}, domainchat.ErrConnectionNotFound
	}
	if err != nil {
		return domainchat.Connection{}, fmt.Errorf("load connection: %w", err)
	}
	connection.RequestedAt = connection.RequestedAt.UTC()
	if acceptedAt.Valid {
		value := acceptedAt.Time.UTC()
		connection.AcceptedAt = &value
	}
	return connection, nil
}

var _ = time.RFC3339Nano

func (r *ChatRepository) FindConnectionRecipients(
	ctx context.Context,
	userID string,
	query string,
	limit int,
) ([]domainchat.ConnectionCandidate, error) {
	if r == nil || r.pool == nil {
		return nil, errors.New("chat repository database pool is nil")
	}
	rows, err := r.pool.Query(ctx, `
SELECT candidate.id::text, candidate.username
FROM public.users AS candidate
WHERE candidate.id <> $1::uuid
  AND candidate.status = 'ACTIVE'
  AND candidate.deleted_at IS NULL
  AND candidate.username ILIKE '%' || replace(replace(replace($2, '#', '##'), '%', '#%'), '_', '#_') || '%' ESCAPE '#'
  AND EXISTS (
      SELECT 1 FROM public.users AS requester
      WHERE requester.id = $1::uuid
        AND requester.status = 'ACTIVE'
        AND requester.deleted_at IS NULL
  )
  AND NOT EXISTS (
      SELECT 1
      FROM public.user_connections AS connection
      WHERE connection.participant_low_id = LEAST($1::uuid, candidate.id)
        AND connection.participant_high_id = GREATEST($1::uuid, candidate.id)
        AND connection.status IN ('PENDING', 'CONNECTED')
  )
ORDER BY LOWER(candidate.username), candidate.id
LIMIT $3
`, userID, query, limit)
	if err != nil {
		return nil, fmt.Errorf("find Connect recipients: %w", err)
	}
	defer rows.Close()
	items := make([]domainchat.ConnectionCandidate, 0)
	for rows.Next() {
		var item domainchat.ConnectionCandidate
		if err := rows.Scan(&item.UserID, &item.Username); err != nil {
			return nil, fmt.Errorf("scan Connect recipient: %w", err)
		}
		items = append(items, item)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate Connect recipients: %w", err)
	}
	return items, nil
}
