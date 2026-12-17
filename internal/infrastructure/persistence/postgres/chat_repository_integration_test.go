package postgres

import (
	"context"
	"encoding/json"
	"errors"
	"testing"
	"time"

	domainchat "FB/internal/domain/chat"
)

func TestChatConnectMessageActivityPostgreSQLE2E(t *testing.T) {
	fixture := newAuthPersistenceIntegrationFixture(t)
	ctx := fixture.ctx
	requesterID, _, _ := fixture.createRegisteredUser(t)
	recipientID, _, recipientUsername := fixture.createRegisteredUser(t)

	// The fixture owns the users and notifications. Chat conversations use
	// RESTRICT references, so remove those test-owned rows before fixture
	// cleanup attempts to delete the accounts.
	t.Cleanup(func() {
		cleanupCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		if _, err := fixture.pool.Exec(cleanupCtx, `
DELETE FROM public.chat_conversations
WHERE participant_low_id IN ($1::uuid, $2::uuid)
   OR participant_high_id IN ($1::uuid, $2::uuid)
`, requesterID, recipientID); err != nil {
			t.Errorf("delete Chat test conversations: %v", err)
		}
	})

	repository := NewChatRepository(fixture.pool)

	candidates, err := repository.FindConnectionRecipients(ctx, requesterID, recipientUsername, 20)
	if err != nil {
		t.Fatalf("find Connect recipients: %v", err)
	}
	if len(candidates) != 1 || candidates[0].UserID != recipientID {
		t.Fatalf("Connect candidates = %+v, want recipient %s", candidates, recipientID)
	}

	if _, err := repository.CreateOrGetDirectConversation(ctx, requesterID, recipientID); !errors.Is(err, domainchat.ErrNotConnected) {
		t.Fatalf("create conversation before Connect error = %v, want ErrNotConnected", err)
	}

	connection, err := repository.RequestConnection(ctx, requesterID, recipientID)
	if err != nil {
		t.Fatalf("request Connect: %v", err)
	}
	if connection.Status != "PENDING" || connection.RequestedByUserID != requesterID {
		t.Fatalf("connection request = %+v, want PENDING from requester", connection)
	}

	var requestNotifications int
	if err := fixture.pool.QueryRow(ctx, `
SELECT COUNT(*)
FROM public.user_notifications
WHERE recipient_user_id = $1::uuid
  AND event_type = 'CONNECTION_REQUESTED'
  AND resource_id = $2
`, recipientID, connection.ID).Scan(&requestNotifications); err != nil {
		t.Fatalf("count incoming Connect Activity notification: %v", err)
	}
	if requestNotifications != 1 {
		t.Fatalf("incoming Connect Activity notifications = %d, want 1", requestNotifications)
	}

	if _, err := repository.FindRecipients(ctx, requesterID, recipientUsername, 20); err != nil {
		t.Fatalf("search Chat recipients before acceptance: %v", err)
	} else {
		recipients, _ := repository.FindRecipients(ctx, requesterID, recipientUsername, 20)
		if len(recipients) != 0 {
			t.Fatalf("Chat recipients before acceptance = %+v, want none", recipients)
		}
	}

	accepted, err := repository.AcceptConnection(ctx, recipientID, connection.ID)
	if err != nil {
		t.Fatalf("accept Connect request: %v", err)
	}
	if accepted.Status != "CONNECTED" {
		t.Fatalf("accepted connection status = %q, want CONNECTED", accepted.Status)
	}

	var acceptedNotifications int
	if err := fixture.pool.QueryRow(ctx, `
SELECT COUNT(*)
FROM public.user_notifications
WHERE recipient_user_id = $1::uuid
  AND actor_user_id = $2::uuid
  AND event_type = 'CONNECTION_ACCEPTED'
  AND resource_id = $3
`, requesterID, recipientID, connection.ID).Scan(&acceptedNotifications); err != nil {
		t.Fatalf("count Connect accepted Activity notification: %v", err)
	}
	if acceptedNotifications != 1 {
		t.Fatalf("Connect accepted Activity notifications = %d, want 1", acceptedNotifications)
	}

	recipients, err := repository.FindRecipients(ctx, requesterID, recipientUsername, 20)
	if err != nil {
		t.Fatalf("find connected Chat recipients: %v", err)
	}
	if len(recipients) != 1 || recipients[0].UserID != recipientID {
		t.Fatalf("connected Chat recipients = %+v, want recipient %s", recipients, recipientID)
	}

	conversation, err := repository.CreateOrGetDirectConversation(ctx, requesterID, recipientID)
	if err != nil {
		t.Fatalf("create connected direct conversation: %v", err)
	}
	if !conversation.IsConnected {
		t.Fatal("new direct conversation is not marked connected")
	}

	message, err := repository.SendMessage(ctx, requesterID, conversation.ID, "client-message-0001", "Hello from FIXBACK")
	if err != nil {
		t.Fatalf("send Chat message: %v", err)
	}
	if message.Sequence != 1 {
		t.Fatalf("first message sequence = %d, want 1", message.Sequence)
	}

	var messageNotificationCount int
	var payloadBytes []byte
	if err := fixture.pool.QueryRow(ctx, `
SELECT COUNT(*), COALESCE(MAX(payload)::text, '{}')::bytea
FROM public.user_notifications
WHERE recipient_user_id = $1::uuid
  AND event_type = 'MESSAGE_RECEIVED'
  AND resource_type = 'CHAT_CONVERSATION'
  AND resource_id = $2
`, recipientID, conversation.ID).Scan(&messageNotificationCount, &payloadBytes); err != nil {
		// Read payload separately below. Keep the count assertion isolated from
		// JSON text conversion for PostgreSQL driver portability.
		t.Fatalf("read incoming message Activity notification: %v", err)
	}
	if messageNotificationCount != 1 {
		t.Fatalf("MESSAGE_RECEIVED notifications = %d, want 1", messageNotificationCount)
	}
	_ = payloadBytes

	var storedActorID, storedIdempotencyKey string
	var storedPayload map[string]any
	if err := fixture.pool.QueryRow(ctx, `
SELECT actor_user_id::text, idempotency_key, payload
FROM public.user_notifications
WHERE recipient_user_id = $1::uuid
  AND event_type = 'MESSAGE_RECEIVED'
  AND resource_id = $2
`, recipientID, conversation.ID).Scan(&storedActorID, &storedIdempotencyKey, &storedPayload); err != nil {
		t.Fatalf("read persisted message Activity payload: %v", err)
	}
	if storedActorID != requesterID || storedIdempotencyKey != "chat-message:"+message.ID {
		t.Fatalf("message notification actor/key = (%s, %s)", storedActorID, storedIdempotencyKey)
	}
	if storedPayload["message_sequence"] != float64(1) {
		t.Fatalf("message notification payload = %v, want sequence 1", storedPayload)
	}
	encodedPayload, err := json.Marshal(storedPayload)
	if err != nil {
		t.Fatalf("marshal message notification payload: %v", err)
	}
	if string(encodedPayload) == "" {
		t.Fatal("message notification payload is empty")
	}

	// Idempotent retries return the original message and do not emit a second
	// Activity notification.
	replayed, err := repository.SendMessage(ctx, requesterID, conversation.ID, "client-message-0001", "Hello from FIXBACK")
	if err != nil {
		t.Fatalf("retry Chat message: %v", err)
	}
	if replayed.ID != message.ID {
		t.Fatalf("replayed message ID = %s, want %s", replayed.ID, message.ID)
	}
	if err := fixture.pool.QueryRow(ctx, `
SELECT COUNT(*)
FROM public.user_notifications
WHERE recipient_user_id = $1::uuid
  AND event_type = 'MESSAGE_RECEIVED'
  AND resource_id = $2
`, recipientID, conversation.ID).Scan(&messageNotificationCount); err != nil {
		t.Fatalf("recount message Activity notifications: %v", err)
	}
	if messageNotificationCount != 1 {
		t.Fatalf("message Activity notifications after retry = %d, want 1", messageNotificationCount)
	}

	if err := repository.MarkConversationRead(ctx, recipientID, conversation.ID, message.Sequence); err != nil {
		t.Fatalf("mark Chat conversation read: %v", err)
	}
	var messageReadAt *time.Time
	if err := fixture.pool.QueryRow(ctx, `
SELECT read_at
FROM public.user_notifications
WHERE recipient_user_id = $1::uuid
  AND event_type = 'MESSAGE_RECEIVED'
  AND resource_id = $2
`, recipientID, conversation.ID).Scan(&messageReadAt); err != nil {
		t.Fatalf("read message Activity notification state: %v", err)
	}
	if messageReadAt == nil {
		t.Fatal("opening Chat conversation did not mark MESSAGE_RECEIVED as read")
	}

	if err := repository.DisconnectConnection(ctx, recipientID, connection.ID); err != nil {
		t.Fatalf("disconnect Chat participants: %v", err)
	}
	conversation, err = repository.findConversation(ctx, requesterID, conversation.ID)
	if err != nil {
		t.Fatalf("read disconnected conversation: %v", err)
	}
	if conversation.IsConnected {
		t.Fatal("conversation remains marked connected after disconnect")
	}
	messages, _, err := repository.ListMessages(ctx, requesterID, conversation.ID, nil, 20)
	if err != nil {
		t.Fatalf("read history after disconnect: %v", err)
	}
	if len(messages) != 1 || messages[0].ID != message.ID {
		t.Fatalf("history after disconnect = %+v, want original message", messages)
	}

	if _, err := repository.SendMessage(ctx, requesterID, conversation.ID, "client-message-0002", "This must not be sent"); !errors.Is(err, domainchat.ErrNotConnected) {
		t.Fatalf("send after disconnect error = %v, want ErrNotConnected", err)
	}
}
