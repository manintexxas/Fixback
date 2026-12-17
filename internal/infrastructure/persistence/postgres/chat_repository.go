package postgres

import (
	"context"
	"errors"
	"fmt"
	"strings"

	appChat "FB/internal/application/chat"
	domainchat "FB/internal/domain/chat"
	domainNotification "FB/internal/domain/notification"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/jackc/pgx/v5/pgxpool"
)

type ChatRepository struct {
	pool *pgxpool.Pool
}

var _ appChat.Repository = (*ChatRepository)(nil)

func NewChatRepository(pool *pgxpool.Pool) *ChatRepository {
	return &ChatRepository{pool: pool}
}

func (r *ChatRepository) FindRecipients(ctx context.Context, userID, query string, limit int) ([]domainchat.Recipient, error) {
	if r == nil || r.pool == nil {
		return nil, errors.New("chat repository database pool is nil")
	}
	escaped := strings.NewReplacer("#", "##", "%", "#%", "_", "#_").Replace(query)
	rows, err := r.pool.Query(ctx, `
SELECT candidate.id::text, candidate.username
FROM public.users AS candidate
WHERE candidate.id <> $1::uuid
  AND candidate.status = 'ACTIVE'
  AND candidate.deleted_at IS NULL
  AND candidate.username ILIKE $2 ESCAPE '#'
  AND EXISTS (
      SELECT 1
      FROM public.user_connections AS connection
      WHERE connection.status = 'CONNECTED'
        AND connection.participant_low_id = LEAST($1::uuid, candidate.id)
        AND connection.participant_high_id = GREATEST($1::uuid, candidate.id)
  )
  AND EXISTS (
      SELECT 1 FROM public.users AS requester
      WHERE requester.id = $1::uuid
        AND requester.status = 'ACTIVE'
        AND requester.deleted_at IS NULL
  )
ORDER BY LOWER(candidate.username), candidate.id
LIMIT $3
`, userID, "%"+escaped+"%", limit)
	if err != nil {
		return nil, fmt.Errorf("find chat recipients: %w", err)
	}
	defer rows.Close()
	recipients := make([]domainchat.Recipient, 0)
	for rows.Next() {
		var recipient domainchat.Recipient
		if err := rows.Scan(&recipient.UserID, &recipient.Username); err != nil {
			return nil, fmt.Errorf("scan chat recipient: %w", err)
		}
		recipients = append(recipients, recipient)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate chat recipients: %w", err)
	}
	return recipients, nil
}

func (r *ChatRepository) CreateOrGetDirectConversation(ctx context.Context, userID, participantID string) (domainchat.Conversation, error) {
	if r == nil || r.pool == nil {
		return domainchat.Conversation{}, errors.New("chat repository database pool is nil")
	}
	tx, err := r.pool.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return domainchat.Conversation{}, fmt.Errorf("begin direct conversation: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()

	var connectionID string
	err = tx.QueryRow(ctx, `
SELECT connection.id::text
FROM public.user_connections AS connection
JOIN public.users AS requester
  ON requester.id = $1::uuid
 AND requester.status = 'ACTIVE' AND requester.deleted_at IS NULL
JOIN public.users AS recipient
  ON recipient.id = $2::uuid
 AND recipient.status = 'ACTIVE' AND recipient.deleted_at IS NULL
WHERE connection.participant_low_id = LEAST($1::uuid, $2::uuid)
  AND connection.participant_high_id = GREATEST($1::uuid, $2::uuid)
  AND connection.status = 'CONNECTED'
FOR UPDATE OF connection
`, userID, participantID).Scan(&connectionID)
	if errors.Is(err, pgx.ErrNoRows) {
		return domainchat.Conversation{}, domainchat.ErrNotConnected
	}
	if err != nil {
		return domainchat.Conversation{}, fmt.Errorf("verify connected Chat participants: %w", err)
	}

	var conversationID string
	err = tx.QueryRow(ctx, `
INSERT INTO public.chat_conversations (participant_low_id, participant_high_id)
VALUES (LEAST($1::uuid, $2::uuid), GREATEST($1::uuid, $2::uuid))
ON CONFLICT (participant_low_id, participant_high_id) DO NOTHING
RETURNING id::text
`, userID, participantID).Scan(&conversationID)
	if errors.Is(err, pgx.ErrNoRows) {
		err = tx.QueryRow(ctx, `
SELECT id::text
FROM public.chat_conversations
WHERE participant_low_id = LEAST($1::uuid, $2::uuid)
  AND participant_high_id = GREATEST($1::uuid, $2::uuid)
`, userID, participantID).Scan(&conversationID)
	}
	if err != nil {
		return domainchat.Conversation{}, fmt.Errorf("create or find direct conversation: %w", err)
	}
	if err := tx.Commit(ctx); err != nil {
		return domainchat.Conversation{}, fmt.Errorf("commit direct conversation: %w", err)
	}
	return r.findConversation(ctx, userID, conversationID)
}

func (r *ChatRepository) findConversation(ctx context.Context, userID, conversationID string) (domainchat.Conversation, error) {
	row := r.pool.QueryRow(ctx, `
SELECT c.id::text, other_user.id::text, other_user.username,
       c.created_at, COALESCE(c.last_message_at, c.created_at),
       latest.sender_id, latest.body, latest.sequence, latest.created_at,
       (SELECT COUNT(*)::int
        FROM public.chat_messages AS unread
        WHERE unread.conversation_id = c.id
          AND unread.sender_id <> $2::uuid
          AND unread.sequence > CASE
              WHEN c.participant_low_id = $2::uuid
                  THEN c.participant_low_read_sequence
              ELSE c.participant_high_read_sequence
          END),
       EXISTS (
           SELECT 1 FROM public.user_connections AS connection
           WHERE connection.status = 'CONNECTED'
             AND connection.participant_low_id = LEAST(c.participant_low_id, c.participant_high_id)
             AND connection.participant_high_id = GREATEST(c.participant_low_id, c.participant_high_id)
       )
FROM public.chat_conversations AS c
JOIN public.users AS requesting_user
  ON requesting_user.id = $2::uuid
 AND requesting_user.status = 'ACTIVE' AND requesting_user.deleted_at IS NULL
JOIN public.users AS other_user
  ON other_user.id = CASE WHEN c.participant_low_id = $2::uuid
                          THEN c.participant_high_id ELSE c.participant_low_id END
 AND other_user.status = 'ACTIVE' AND other_user.deleted_at IS NULL
LEFT JOIN LATERAL (
    SELECT sender_id::text AS sender_id, body, sequence, created_at
    FROM public.chat_messages
    WHERE conversation_id = c.id
    ORDER BY sequence DESC, id DESC LIMIT 1
) AS latest ON TRUE
WHERE c.id = $1::uuid
  AND ($2::uuid = c.participant_low_id OR $2::uuid = c.participant_high_id)
`, conversationID, userID)
	conversation, err := scanChatConversation(row)
	if errors.Is(err, pgx.ErrNoRows) {
		return domainchat.Conversation{}, domainchat.ErrConversationNotFound
	}
	if err != nil {
		return domainchat.Conversation{}, fmt.Errorf("read direct conversation: %w", err)
	}
	return conversation, nil
}

func (r *ChatRepository) ListConversations(ctx context.Context, userID string, before *domainchat.Cursor, limit int) ([]domainchat.Conversation, *domainchat.Cursor, error) {
	if r == nil || r.pool == nil {
		return nil, nil, errors.New("chat repository database pool is nil")
	}
	var rows pgx.Rows
	var err error
	if before == nil {
		rows, err = r.pool.Query(ctx, conversationListSQL, userID, limit+1)
	} else {
		rows, err = r.pool.Query(ctx, conversationListBeforeSQL, userID, before.At, before.ID, limit+1)
	}
	if err != nil {
		return nil, nil, fmt.Errorf("query chat conversations: %w", err)
	}
	defer rows.Close()
	items := make([]domainchat.Conversation, 0, limit+1)
	for rows.Next() {
		item, scanErr := scanChatConversation(rows)
		if scanErr != nil {
			return nil, nil, fmt.Errorf("scan chat conversation: %w", scanErr)
		}
		items = append(items, item)
	}
	if err := rows.Err(); err != nil {
		return nil, nil, fmt.Errorf("iterate chat conversations: %w", err)
	}
	var next *domainchat.Cursor
	if len(items) > limit {
		items = items[:limit]
		last := items[len(items)-1]
		next = &domainchat.Cursor{At: last.ActivityAt, ID: last.ID}
	}
	return items, next, nil
}

const conversationListSQL = `
SELECT c.id::text, other_user.id::text, other_user.username,
       c.created_at, COALESCE(c.last_message_at, c.created_at),
       latest.sender_id, latest.body, latest.sequence, latest.created_at,
       (SELECT COUNT(*)::int FROM public.chat_messages AS unread
        WHERE unread.conversation_id = c.id
          AND unread.sender_id <> $1::uuid
          AND unread.sequence > CASE
              WHEN c.participant_low_id = $1::uuid
                  THEN c.participant_low_read_sequence
              ELSE c.participant_high_read_sequence
          END),
       EXISTS (
           SELECT 1 FROM public.user_connections AS connection
           WHERE connection.status = 'CONNECTED'
             AND connection.participant_low_id = LEAST(c.participant_low_id, c.participant_high_id)
             AND connection.participant_high_id = GREATEST(c.participant_low_id, c.participant_high_id)
       )
FROM public.chat_conversations AS c
JOIN public.users AS requesting_user
  ON requesting_user.id = $1::uuid
 AND requesting_user.status = 'ACTIVE' AND requesting_user.deleted_at IS NULL
JOIN public.users AS other_user
  ON other_user.id = CASE WHEN c.participant_low_id = $1::uuid
                          THEN c.participant_high_id ELSE c.participant_low_id END
 AND other_user.status = 'ACTIVE' AND other_user.deleted_at IS NULL
LEFT JOIN LATERAL (
    SELECT sender_id::text AS sender_id, body, sequence, created_at
    FROM public.chat_messages WHERE conversation_id = c.id
    ORDER BY sequence DESC, id DESC LIMIT 1
) AS latest ON TRUE
WHERE ($1::uuid = c.participant_low_id OR $1::uuid = c.participant_high_id)
ORDER BY COALESCE(c.last_message_at, c.created_at) DESC, c.id DESC
LIMIT $2
`

const conversationListBeforeSQL = `
SELECT c.id::text, other_user.id::text, other_user.username,
       c.created_at, COALESCE(c.last_message_at, c.created_at),
       latest.sender_id, latest.body, latest.sequence, latest.created_at,
       (SELECT COUNT(*)::int FROM public.chat_messages AS unread
        WHERE unread.conversation_id = c.id
          AND unread.sender_id <> $1::uuid
          AND unread.sequence > CASE
              WHEN c.participant_low_id = $1::uuid
                  THEN c.participant_low_read_sequence
              ELSE c.participant_high_read_sequence
          END),
       EXISTS (
           SELECT 1 FROM public.user_connections AS connection
           WHERE connection.status = 'CONNECTED'
             AND connection.participant_low_id = LEAST(c.participant_low_id, c.participant_high_id)
             AND connection.participant_high_id = GREATEST(c.participant_low_id, c.participant_high_id)
       )
FROM public.chat_conversations AS c
JOIN public.users AS requesting_user
  ON requesting_user.id = $1::uuid
 AND requesting_user.status = 'ACTIVE' AND requesting_user.deleted_at IS NULL
JOIN public.users AS other_user
  ON other_user.id = CASE WHEN c.participant_low_id = $1::uuid
                          THEN c.participant_high_id ELSE c.participant_low_id END
 AND other_user.status = 'ACTIVE' AND other_user.deleted_at IS NULL
LEFT JOIN LATERAL (
    SELECT sender_id::text AS sender_id, body, sequence, created_at
    FROM public.chat_messages WHERE conversation_id = c.id
    ORDER BY sequence DESC, id DESC LIMIT 1
) AS latest ON TRUE
WHERE ($1::uuid = c.participant_low_id OR $1::uuid = c.participant_high_id)
  AND (COALESCE(c.last_message_at, c.created_at), c.id) < ($2::timestamptz, $3::uuid)
ORDER BY COALESCE(c.last_message_at, c.created_at) DESC, c.id DESC
LIMIT $4
`

func scanChatConversation(row interface{ Scan(...any) error }) (domainchat.Conversation, error) {
	var (
		item domainchat.Conversation
		otherID string
		otherUsername string
		previewSender pgtype.Text
		previewBody pgtype.Text
		previewSequence pgtype.Int8
		previewCreated pgtype.Timestamptz
	)
	if err := row.Scan(
		&item.ID, &otherID, &otherUsername, &item.CreatedAt, &item.ActivityAt,
		&previewSender, &previewBody, &previewSequence, &previewCreated, &item.UnreadCount, &item.IsConnected,
	); err != nil {
		return domainchat.Conversation{}, err
	}
	item.OtherParticipant = domainchat.Recipient{UserID: otherID, Username: otherUsername}
	if previewSender.Valid && previewBody.Valid && previewCreated.Valid {
		item.LastMessage = &domainchat.MessagePreview{
			SenderID: previewSender.String,
			Body: previewBody.String,
			Sequence: previewSequence.Int64,
			CreatedAt: previewCreated.Time.UTC(),
		}
	}
	item.CreatedAt = item.CreatedAt.UTC()
	item.ActivityAt = item.ActivityAt.UTC()
	return item, nil
}

func (r *ChatRepository) ListMessages(ctx context.Context, userID, conversationID string, before *domainchat.Cursor, limit int) ([]domainchat.Message, *domainchat.Cursor, error) {
	if r == nil || r.pool == nil {
		return nil, nil, errors.New("chat repository database pool is nil")
	}
	var rows pgx.Rows
	var err error
	if before == nil {
		rows, err = r.pool.Query(ctx, messageListSQL, conversationID, userID, limit+1)
	} else {
		rows, err = r.pool.Query(ctx, messageListBeforeSQL, conversationID, userID, before.Sequence, limit+1)
	}
	if err != nil {
		return nil, nil, fmt.Errorf("query chat messages: %w", err)
	}
	defer rows.Close()
	items := make([]domainchat.Message, 0, limit+1)
	for rows.Next() {
		var item domainchat.Message
		if err := rows.Scan(&item.ID, &item.ConversationID, &item.SenderID, &item.Body, &item.Sequence, &item.CreatedAt); err != nil {
			return nil, nil, fmt.Errorf("scan chat message: %w", err)
		}
		item.CreatedAt = item.CreatedAt.UTC()
		items = append(items, item)
	}
	if err := rows.Err(); err != nil {
		return nil, nil, fmt.Errorf("iterate chat messages: %w", err)
	}
	if len(items) == 0 {
		var exists bool
		err := r.pool.QueryRow(ctx, `
SELECT EXISTS (
    SELECT 1 FROM public.chat_conversations AS c
    JOIN public.users AS u ON u.id = $2::uuid
      AND u.status = 'ACTIVE' AND u.deleted_at IS NULL
    WHERE c.id = $1::uuid
      AND ($2::uuid = c.participant_low_id OR $2::uuid = c.participant_high_id)
)
`, conversationID, userID).Scan(&exists)
		if err != nil {
			return nil, nil, fmt.Errorf("verify chat conversation membership: %w", err)
		}
		if !exists {
			return nil, nil, domainchat.ErrConversationNotFound
		}
	}
	var next *domainchat.Cursor
	if len(items) > limit {
		items = items[:limit]
		last := items[len(items)-1]
		next = &domainchat.Cursor{ID: last.ID, Sequence: last.Sequence}
	}
	return items, next, nil
}

const messageListSQL = `
SELECT m.id::text, m.conversation_id::text, m.sender_id::text, m.body, m.sequence, m.created_at
FROM public.chat_messages AS m
JOIN public.chat_conversations AS c ON c.id = m.conversation_id
JOIN public.users AS u ON u.id = $2::uuid AND u.status = 'ACTIVE' AND u.deleted_at IS NULL
WHERE m.conversation_id = $1::uuid
  AND ($2::uuid = c.participant_low_id OR $2::uuid = c.participant_high_id)
ORDER BY m.sequence DESC, m.id DESC
LIMIT $3
`

const messageListBeforeSQL = `
SELECT m.id::text, m.conversation_id::text, m.sender_id::text, m.body, m.sequence, m.created_at
FROM public.chat_messages AS m
JOIN public.chat_conversations AS c ON c.id = m.conversation_id
JOIN public.users AS u ON u.id = $2::uuid AND u.status = 'ACTIVE' AND u.deleted_at IS NULL
WHERE m.conversation_id = $1::uuid
  AND ($2::uuid = c.participant_low_id OR $2::uuid = c.participant_high_id)
  AND m.sequence < $3::bigint
ORDER BY m.sequence DESC, m.id DESC
LIMIT $4
`

func (r *ChatRepository) SendMessage(ctx context.Context, userID, conversationID, clientMessageID, body string) (domainchat.Message, error) {
	if r == nil || r.pool == nil {
		return domainchat.Message{}, errors.New("chat repository database pool is nil")
	}
	tx, err := r.pool.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return domainchat.Message{}, fmt.Errorf("begin chat send transaction: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()

	// Serialize sends with conversation reads and lock the relationship after
	// the conversation. Disconnect takes the relationship lock and therefore
	// cannot race a successful message commit.
	var recipientID string
	err = tx.QueryRow(ctx, `
SELECT CASE WHEN c.participant_low_id = $2::uuid
            THEN c.participant_high_id ELSE c.participant_low_id END::text
FROM public.chat_conversations AS c
JOIN public.users AS sender
  ON sender.id = $2::uuid
 AND sender.status = 'ACTIVE' AND sender.deleted_at IS NULL
JOIN public.users AS recipient
  ON recipient.id = CASE WHEN c.participant_low_id = $2::uuid
                         THEN c.participant_high_id ELSE c.participant_low_id END
 AND recipient.status = 'ACTIVE' AND recipient.deleted_at IS NULL
WHERE c.id = $1::uuid
  AND ($2::uuid = c.participant_low_id OR $2::uuid = c.participant_high_id)
FOR UPDATE OF c
`, conversationID, userID).Scan(&recipientID)
	if errors.Is(err, pgx.ErrNoRows) {
		return domainchat.Message{}, domainchat.ErrConversationNotFound
	}
	if err != nil {
		return domainchat.Message{}, fmt.Errorf("lock chat conversation: %w", err)
	}

	var connectionID string
	err = tx.QueryRow(ctx, `
SELECT id::text
FROM public.user_connections
WHERE participant_low_id = LEAST($1::uuid, $2::uuid)
  AND participant_high_id = GREATEST($1::uuid, $2::uuid)
  AND status = 'CONNECTED'
FOR UPDATE
`, userID, recipientID).Scan(&connectionID)
	if errors.Is(err, pgx.ErrNoRows) {
		return domainchat.Message{}, domainchat.ErrNotConnected
	}
	if err != nil {
		return domainchat.Message{}, fmt.Errorf("lock Chat connection: %w", err)
	}

	var item domainchat.Message
	err = tx.QueryRow(ctx, `
SELECT id::text, conversation_id::text, sender_id::text, body, sequence, created_at
FROM public.chat_messages
WHERE conversation_id = $1::uuid
  AND sender_id = $2::uuid
  AND client_message_id = $3
`, conversationID, userID, clientMessageID).Scan(
		&item.ID, &item.ConversationID, &item.SenderID, &item.Body, &item.Sequence, &item.CreatedAt,
	)
	if err == nil {
		if item.Body != body {
			return domainchat.Message{}, domainchat.ErrIdempotencyConflict
		}
		if err := tx.Commit(ctx); err != nil {
			return domainchat.Message{}, fmt.Errorf("commit duplicate chat send transaction: %w", err)
		}
		item.CreatedAt = item.CreatedAt.UTC()
		return item, nil
	}
	if !errors.Is(err, pgx.ErrNoRows) {
		return domainchat.Message{}, fmt.Errorf("check chat send idempotency: %w", err)
	}

	var sequence int64
	err = tx.QueryRow(ctx, `
UPDATE public.chat_conversations
SET last_message_sequence = last_message_sequence + 1,
    updated_at = clock_timestamp()
WHERE id = $1::uuid
RETURNING last_message_sequence
`, conversationID).Scan(&sequence)
	if err != nil {
		return domainchat.Message{}, fmt.Errorf("allocate chat message sequence: %w", err)
	}

	err = tx.QueryRow(ctx, `
INSERT INTO public.chat_messages (
    conversation_id, sender_id, sequence, client_message_id, body
)
VALUES ($1::uuid, $2::uuid, $3, $4, $5)
RETURNING id::text, conversation_id::text, sender_id::text, body, sequence, created_at
`, conversationID, userID, sequence, clientMessageID, body).Scan(
		&item.ID, &item.ConversationID, &item.SenderID, &item.Body, &item.Sequence, &item.CreatedAt,
	)
	if err != nil {
		return domainchat.Message{}, fmt.Errorf("insert chat message: %w", err)
	}

	if _, err := tx.Exec(ctx, `
UPDATE public.chat_conversations
SET last_message_at = GREATEST(COALESCE(last_message_at, created_at), $2::timestamptz),
    updated_at = clock_timestamp()
WHERE id = $1::uuid
`, conversationID, item.CreatedAt); err != nil {
		return domainchat.Message{}, fmt.Errorf("update chat conversation activity: %w", err)
	}

	if err := recordSocialNotification(
		ctx,
		tx,
		recipientID,
		userID,
		domainNotification.EventMessageReceived,
		"chat-message:"+item.ID,
		"CHAT_CONVERSATION",
		conversationID,
		map[string]any{"message_sequence": item.Sequence},
	); err != nil {
		return domainchat.Message{}, err
	}

	if err := tx.Commit(ctx); err != nil {
		return domainchat.Message{}, fmt.Errorf("commit chat send transaction: %w", err)
	}
	item.CreatedAt = item.CreatedAt.UTC()
	return item, nil
}

func (r *ChatRepository) MarkConversationRead(
	ctx context.Context,
	userID string,
	conversationID string,
	throughSequence int64,
) error {
	if r == nil || r.pool == nil {
		return errors.New("chat repository database pool is nil")
	}
	tx, err := r.pool.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return fmt.Errorf("begin Chat read transaction: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()

	tag, err := tx.Exec(ctx, `
UPDATE public.chat_conversations AS c
SET participant_low_read_sequence = CASE
        WHEN c.participant_low_id = $2::uuid
            THEN GREATEST(
                c.participant_low_read_sequence,
                LEAST($3::bigint, c.last_message_sequence)
            )
        ELSE c.participant_low_read_sequence END,
    participant_high_read_sequence = CASE
        WHEN c.participant_high_id = $2::uuid
            THEN GREATEST(
                c.participant_high_read_sequence,
                LEAST($3::bigint, c.last_message_sequence)
            )
        ELSE c.participant_high_read_sequence END,
    updated_at = clock_timestamp()
FROM public.users AS u
WHERE c.id = $1::uuid
  AND (c.participant_low_id = $2::uuid OR c.participant_high_id = $2::uuid)
  AND u.id = $2::uuid AND u.status = 'ACTIVE' AND u.deleted_at IS NULL
`, conversationID, userID, throughSequence)
	if err != nil {
		return fmt.Errorf("mark Chat conversation read: %w", err)
	}
	if tag.RowsAffected() == 0 {
		return domainchat.ErrConversationNotFound
	}

	if _, err := tx.Exec(ctx, `
UPDATE public.user_notifications AS n
SET read_at = COALESCE(n.read_at, clock_timestamp())
WHERE n.recipient_user_id = $1::uuid
  AND n.event_type = 'MESSAGE_RECEIVED'
  AND n.resource_type = 'CHAT_CONVERSATION'
  AND n.resource_id = $2
  AND CASE
        WHEN jsonb_typeof(n.payload->'message_sequence') = 'number'
          THEN (n.payload->>'message_sequence')::bigint <= $3::bigint
        ELSE FALSE
      END
`, userID, conversationID, throughSequence); err != nil {
		return fmt.Errorf("mark Chat Activity notifications read: %w", err)
	}
	if err := tx.Commit(ctx); err != nil {
		return fmt.Errorf("commit Chat read transaction: %w", err)
	}
	return nil
}
