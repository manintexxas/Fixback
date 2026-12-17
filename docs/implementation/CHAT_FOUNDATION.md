# FIXBACK Chat Foundation

## Scope

The first Chat release supports private direct messages between exactly two
users. Group chat, attachments, voice/video, presence, typing indicators,
message editing/deletion, and WebSocket delivery are outside this foundation.

## Identity invariant

All relationships use immutable public.users.id UUID values:

- chat_conversations.participant_low_id
- chat_conversations.participant_high_id
- chat_messages.sender_id

The participant UUIDs are stored in canonical sorted order and protected by a
unique constraint. A username is resolved from public.users only when building
a response. A username change therefore cannot break, duplicate, or reassign a
conversation or message.

## Backend layout

- internal/domain/chat: domain models, validation, and error definitions.
- internal/application/chat: use cases and repository contract.
- internal/infrastructure/persistence/postgres/chat_repository.go: SQL persistence.
- internal/transport/http/handler/chat.go: authenticated HTTP endpoints.
- internal/bootstrap/chat.go: module composition, not yet wired to the API entry point.

## HTTP endpoints

All endpoints require the existing user access token.

| Method | Path | Purpose |
|---|---|---|
| GET | /v1/chat/recipients?q=username-fragment | Search active accounts by display username |
| POST | /v1/chat/conversations | Create or return the DM for participant_id |
| GET | /v1/chat/conversations?limit=20&cursor=opaque | List inbox |
| GET | /v1/chat/conversations/:conversationID/messages?limit=20&cursor=opaque | Read message history |
| POST | /v1/chat/conversations/:conversationID/messages | Send an idempotent message |
| POST | /v1/chat/conversations/:conversationID/read | Advance the current participant's read marker |

### Create conversation request

    {"participant_id":"recipient-user-uuid"}

### Send message request

    {"client_message_id":"client-generated-unique-id","body":"Message body"}

## Safety and behavior

- Sender identity always comes from the authenticated JWT principal.
- A caller can access a conversation only when its UUID is one of the two
  participant UUIDs.
- The server rejects self-conversations and inactive/deleted recipients.
- Message bodies are trimmed, non-empty, valid UTF-8, and limited to 4,000
  Unicode code points.
- A client message ID is unique per conversation and sender. Retrying the same
  ID and same body returns the original message; reusing the ID with different
  content returns a conflict.
- Inbox uses descending activity-time cursors. Message history uses the
  monotonic per-conversation sequence cursor, with a maximum page size of 50.
- Send and mark-read operations lock the conversation row and share the same
  sequence watermark, preventing a timestamp race from hiding unread messages.
- Read state is maintained separately for each participant. The client sends
  the highest message sequence returned to the open conversation view; newer
  messages arriving after that page was loaded remain unread.
- Recipient search returns only user UUID and current display username. A
  username is never used as a relationship key.
- Unexpected failures are logged with a stable reason code and without message
  bodies or access tokens.

## Migration

The initial Chat schema uses migration version 000100 to keep its feature
migration namespace apart from the current Post implementation sequence.
Confirm the migration runner's ordering and check for a competing version
before merging this branch.

## Integration intentionally deferred

This branch does not modify the following shared files:

- cmd/api/main.go
- internal/transport/http/router/router.go
- mobile/user/lib/main.dart
- mobile/user/lib/app/fixback_app.dart
- mobile/user/lib/app/app_entry_point.dart
- mobile/user/lib/app/shell/app_shell.dart
- the existing message_page.dart

At final integration, create the handler with bootstrap.NewChatHandler,
register its routes on the shared Gin engine, and inject the Flutter Chat API
into the existing Message tab. These shared files remain untouched while the
Post flow is under active development.
