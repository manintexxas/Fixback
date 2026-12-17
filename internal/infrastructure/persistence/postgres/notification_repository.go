package postgres

import (
	"context"
	"errors"
	"fmt"

	appNotification "FB/internal/application/notification"
	domainNotification "FB/internal/domain/notification"

	"github.com/jackc/pgx/v5/pgxpool"
)

type NotificationRepository struct {
	pool *pgxpool.Pool
}

var _ appNotification.Repository = (*NotificationRepository)(nil)

func NewNotificationRepository(pool *pgxpool.Pool) *NotificationRepository {
	return &NotificationRepository{pool: pool}
}

func (r *NotificationRepository) Publish(ctx context.Context, event domainNotification.Event) error {
	if r == nil || r.pool == nil {
		return errors.New("notification database pool is nil")
	}
	if err := event.Validate(); err != nil {
		return err
	}

	_, err := r.pool.Exec(ctx, `
INSERT INTO public.user_notifications (
    recipient_user_id, actor_user_id, event_type, category,
    resource_type, resource_id, idempotency_key, payload, fixture_run_id
)
SELECT recipient.id, actor.id, $3, $4,
       NULLIF($5, ''), NULLIF($6, ''), $7, COALESCE($8::jsonb, '{}'::jsonb),
       NULLIF($9, '')::uuid
FROM public.users AS recipient
LEFT JOIN public.users AS actor
       ON actor.id = NULLIF($2, '')::uuid
WHERE recipient.id = $1::uuid
  AND recipient.status = 'ACTIVE'
  AND recipient.deleted_at IS NULL
  AND ($2 = '' OR (actor.status = 'ACTIVE' AND actor.deleted_at IS NULL))
  AND (
      $9 = ''
      OR EXISTS (
          SELECT 1
          FROM public.user_experience_fixture_runs AS fixture
          WHERE fixture.id = $9::uuid
            AND fixture.created_by_user_id = recipient.id
      )
  )
ON CONFLICT (recipient_user_id, idempotency_key) DO NOTHING
`, event.RecipientUserID, event.ActorUserID, string(event.Type), string(event.Category),
		event.ResourceType, event.ResourceID, event.IdempotencyKey, payloadOrEmpty(event.Payload), event.FixtureRunID)
	if err != nil {
		return fmt.Errorf("publish notification event: %w", err)
	}
	return nil
}

func payloadOrEmpty(payload []byte) []byte {
	if len(payload) == 0 {
		return []byte(`{}`)
	}
	return payload
}

func (r *NotificationRepository) List(ctx context.Context, userID string, limit int) (domainNotification.Inbox, error) {
	if r == nil || r.pool == nil {
		return domainNotification.Inbox{}, errors.New("notification database pool is nil")
	}

	// Materialize a server-authoritative cooldown-complete event when the
	// account next opens Activity after the 14-day deadline.
	_, err := r.pool.Exec(ctx, `
INSERT INTO public.user_notifications (
    recipient_user_id, event_type, category, resource_type, resource_id,
    idempotency_key, payload
)
SELECT
    u.id,
    'USERNAME_CHANGE_AVAILABLE',
    'SYSTEM',
    'ACCOUNT',
    u.id::text,
    'username-cooldown-ready:' || u.username_last_changed_at::text,
    jsonb_build_object(
        'username', u.username,
        'available_at', u.username_last_changed_at + INTERVAL '336 hours'
    )
FROM public.users AS u
WHERE u.id = $1::uuid
  AND u.status = 'ACTIVE'
  AND u.deleted_at IS NULL
  AND u.username_last_changed_at IS NOT NULL
  AND u.username_last_changed_at + INTERVAL '336 hours' <= clock_timestamp()
ON CONFLICT (recipient_user_id, idempotency_key) DO NOTHING
`, userID)
	if err != nil {
		return domainNotification.Inbox{}, fmt.Errorf("materialize username cooldown notification: %w", err)
	}

	rows, err := r.pool.Query(ctx, `
SELECT
    n.id::text,
    n.event_type,
    n.category,
    n.actor_user_id::text,
    actor.username,
    n.resource_type,
    n.resource_id,
    n.payload,
    n.created_at,
    n.read_at
FROM public.user_notifications AS n
LEFT JOIN public.users AS actor ON actor.id = n.actor_user_id
WHERE n.recipient_user_id = $1::uuid
ORDER BY n.created_at DESC, n.id DESC
LIMIT $2
`, userID, limit)
	if err != nil {
		return domainNotification.Inbox{}, fmt.Errorf("query notification inbox: %w", err)
	}
	defer rows.Close()

	items := make([]domainNotification.Notification, 0)
	for rows.Next() {
		var item domainNotification.Notification
		var actorID, actorUsername, resourceType, resourceID *string
		if err := rows.Scan(
			&item.ID,
			&item.Type,
			&item.Category,
			&actorID,
			&actorUsername,
			&resourceType,
			&resourceID,
			&item.Payload,
			&item.CreatedAt,
			&item.ReadAt,
		); err != nil {
			return domainNotification.Inbox{}, fmt.Errorf("scan notification: %w", err)
		}
		item.ActorUserID = actorID
		item.ActorUsername = actorUsername
		item.ResourceType = resourceType
		item.ResourceID = resourceID
		if len(item.Payload) == 0 {
			item.Payload = []byte(`{}`)
		}
		items = append(items, item)
	}
	if err := rows.Err(); err != nil {
		return domainNotification.Inbox{}, fmt.Errorf("iterate notification inbox: %w", err)
	}

	var unreadCount int
	if err := r.pool.QueryRow(ctx, `
SELECT COUNT(*) FROM public.user_notifications
WHERE recipient_user_id = $1::uuid AND read_at IS NULL
`, userID).Scan(&unreadCount); err != nil {
		return domainNotification.Inbox{}, fmt.Errorf("count unread notifications: %w", err)
	}

	return domainNotification.Inbox{Items: items, UnreadCount: unreadCount}, nil
}

func (r *NotificationRepository) MarkRead(ctx context.Context, userID, notificationID string) error {
	if r == nil || r.pool == nil {
		return errors.New("notification database pool is nil")
	}
	tag, err := r.pool.Exec(ctx, `
UPDATE public.user_notifications
SET read_at = COALESCE(read_at, clock_timestamp())
WHERE id = $1::uuid AND recipient_user_id = $2::uuid
`, notificationID, userID)
	if err != nil {
		return fmt.Errorf("mark notification as read: %w", err)
	}
	if tag.RowsAffected() == 0 {
		return domainNotification.ErrNotificationNotFound
	}
	return nil
}

func (r *NotificationRepository) MarkAllRead(ctx context.Context, userID string) (int64, error) {
	if r == nil || r.pool == nil {
		return 0, errors.New("notification database pool is nil")
	}
	tag, err := r.pool.Exec(ctx, `
UPDATE public.user_notifications
SET read_at = clock_timestamp()
WHERE recipient_user_id = $1::uuid AND read_at IS NULL
`, userID)
	if err != nil {
		return 0, fmt.Errorf("mark all notifications as read: %w", err)
	}
	return tag.RowsAffected(), nil
}
