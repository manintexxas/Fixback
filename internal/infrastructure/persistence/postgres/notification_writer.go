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
