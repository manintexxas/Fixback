# FIXBACK Chat Foundation

## Scope

The first Chat release supports private direct messages between exactly two
users. Messages are text-only. Photo attachments, shared posts, other media,
group chat, voice/video, presence, typing indicators, message editing/deletion,
and WebSocket delivery are outside this release.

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
| GET | /v1/chat/recipients?q=username-fragment | Search users eligible under the connection policy |
| POST | /v1/chat/conversations | Create or return the DM for participant_id |
| GET | /v1/chat/conversations?limit=20&cursor=opaque | List inbox |
| GET | /v1/chat/conversations/:conversationID/messages?limit=20&cursor=opaque | Read message history |
| POST | /v1/chat/conversations/:conversationID/messages | Send an idempotent text message |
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

## Connection policy dependency

The product decision is that only currently connected users may start or
continue sending messages. If either side disconnects, existing message history
remains readable, but sending is disabled and the composer is replaced with an
informational state.

The current repository does not yet contain a persistent user-connection
relationship or a production connection service. The existing Connect Point
code is an EXP fixture/reward flow, not an authoritative relationship source;
the profile UI also still labels Connect as unavailable. Therefore the
connection restriction must not be simulated with a client-only check or
implemented against the EXP fixture tables. Recipient filtering, conversation
creation, and message-send enforcement remain blocked until the authoritative
connection contract is available. The backend must enforce that contract at
all three operations when integrated.

## Frontend contract

The conversation page reuses the existing FIXBACK design tokens, AppMenuHeader,
AppUserAvatar, AppIconActionButton, and the same ContainerTransformSurface
used by the Post detail presentation. It does not introduce a separate theme,
avatar, header, or spacing system.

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
