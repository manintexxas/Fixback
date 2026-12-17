package postgres

import (
	"context"
	"encoding/json"
	"fmt"

	domainNotification "FB/internal/domain/notification"

	"github.com/jackc/pgx/v5"
)

func recordSystemNotification(
	ctx context.Context,
	tx pgx.Tx,
	recipientID string,
	eventType domainNotification.EventType,
	idempotencyKey string,
	resourceType string,
	resourceID string,
	payload any,
	fixtureRunID string,
) error {
	if tx == nil {
		return fmt.Errorf("notification transaction is required")
	}
	encoded, err := json.Marshal(payload)
	if err != nil {
		return fmt.Errorf("encode system notification payload: %w", err)
	}
	_, err = tx.Exec(ctx, `
INSERT INTO public.user_notifications (
    recipient_user_id, event_type, category, resource_type, resource_id,
    idempotency_key, payload, fixture_run_id
)
VALUES (
    $1::uuid, $2, 'SYSTEM', NULLIF($3, ''), NULLIF($4, ''),
    $5, $6::jsonb, NULLIF($7, '')::uuid
)
ON CONFLICT (recipient_user_id, idempotency_key) DO NOTHING
`, recipientID, string(eventType), resourceType, resourceID, idempotencyKey, encoded, fixtureRunID)
	if err != nil {
		return fmt.Errorf("persist system notification: %w", err)
	}
	return nil
}


// recordSocialNotification writes a social event in the originating business
// transaction. The event is visible in Activity only if that transaction commits.
func recordSocialNotification(
	ctx context.Context,
	tx pgx.Tx,
	recipientID string,
	actorID string,
	eventType domainNotification.EventType,
	idempotencyKey string,
	resourceType string,
	resourceID string,
	payload any,
) error {
	if tx == nil {
		return fmt.Errorf("notification transaction is required")
	}
	encoded, err := json.Marshal(payload)
	if err != nil {
		return fmt.Errorf("encode social notification payload: %w", err)
	}
	event := domainNotification.Event{
		RecipientUserID: recipientID,
		ActorUserID: actorID,
		Type: eventType,
		Category: domainNotification.CategorySocial,
		ResourceType: resourceType,
		ResourceID: resourceID,
		IdempotencyKey: idempotencyKey,
		Payload: encoded,
	}
	if err := event.Validate(); err != nil {
		return err
	}
	_, err = tx.Exec(ctx, `
INSERT INTO public.user_notifications (
    recipient_user_id, actor_user_id, event_type, category,
    resource_type, resource_id, idempotency_key, payload
)
VALUES ($1::uuid, $2::uuid, $3, 'SOCIAL', NULLIF($4, ''), NULLIF($5, ''), $6, $7::jsonb)
ON CONFLICT (recipient_user_id, idempotency_key) DO NOTHING
`, recipientID, actorID, string(eventType), resourceType, resourceID, idempotencyKey, encoded)
	if err != nil {
		return fmt.Errorf("persist social notification: %w", err)
	}
	return nil
}
