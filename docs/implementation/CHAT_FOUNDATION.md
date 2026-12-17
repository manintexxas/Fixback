# FIXBACK Chat and Activity E2E

## Scope

The first Chat release supports private direct messages between exactly two
users. Messages are text-only. Photo attachments, shared posts, other media,
group chat, voice/video, presence, typing indicators, message editing/deletion,
and WebSocket delivery are outside this release.

Chat is integrated into the authenticated FIXBACK application and the existing
Message tab. The existing static MessagePage remains as a fallback for isolated
widget previews that do not supply the authenticated Chat controller.

## Identity invariant

All relationships use immutable `public.users.id` UUID values:

- `user_connections` participant UUIDs and requester UUID.
- `chat_conversations.participant_low_id` and `participant_high_id`.
- `chat_messages.sender_id`.

Participant UUIDs are stored in canonical sorted order. Usernames are resolved
from `public.users` only when building a response. A username change cannot
break, duplicate, or reassign a connection, conversation, or message.

## Authoritative Connect relationship

Migration `000029_user_connections` creates the persistent relationship
source. It is deliberately independent of the EXP Connect Point reward and
fixture tables. A Connect Point reward is not proof that two accounts are
currently connected.

Each unordered user pair has one relationship row:

- `PENDING`: a request has been sent and is awaiting the other participant.
- `CONNECTED`: the request was accepted. Both users may start or continue
  sending Chat messages.
- `DISCONNECTED`: the relationship ended. The prior Chat conversation and
  message history remain readable, but new messages are rejected.

Only the recipient of a pending request may accept or decline it. Either
participant may disconnect an accepted relationship. A disconnected pair may
send a new request later.

## Backend layout

- `internal/domain/chat`: Chat and connection models, validation, and errors.
- `internal/application/chat`: use cases and repository contract.
- `internal/infrastructure/persistence/postgres/chat_repository.go`: message,
  conversation, read-state and connected-recipient persistence.
- `internal/infrastructure/persistence/postgres/chat_connection_repository.go`:
  Connect request, acceptance, decline, disconnect, and recipient discovery.
- `internal/transport/http/handler/chat.go`: authenticated HTTP endpoints.
- `internal/bootstrap/chat.go`: Chat module composition.
- `cmd/api/main.go`: registers Chat routes on the shared API engine.

## HTTP endpoints

All endpoints require the existing FIXBACK user access token. The actor ID is
always obtained from the verified token, never accepted from the request body.

| Method | Path | Purpose |
|---|---|---|
| GET | `/v1/connections/recipients?q=username-fragment` | Find active accounts that are not already pending or connected |
| POST | `/v1/connections/requests` | Send a Connect request |
| POST | `/v1/connections/:connectionID/accept` | Accept an incoming request |
| POST | `/v1/connections/:connectionID/decline` | Decline an incoming request |
| DELETE | `/v1/connections/:connectionID` | Disconnect an accepted relationship |
| GET | `/v1/chat/recipients?q=username-fragment` | Search only currently connected accounts |
| POST | `/v1/chat/conversations` | Create or return the direct conversation for `participant_id` |
| GET | `/v1/chat/conversations?limit=20&cursor=opaque` | List the authenticated user's inbox |
| GET | `/v1/chat/conversations/:conversationID/messages?limit=20&cursor=opaque` | Read message history |
| POST | `/v1/chat/conversations/:conversationID/messages` | Send an idempotent text message |
| POST | `/v1/chat/conversations/:conversationID/read` | Advance the participant's read marker |

Connect request body:

    {"recipient_id":"recipient-user-uuid"}

Create conversation body:

    {"participant_id":"recipient-user-uuid"}

Send message body:

    {"client_message_id":"client-generated-unique-id","body":"Message body"}

Mark-read body:

    {"through_sequence":17}

## Notification and transaction contract

Migration `000030_message_received_notifications` extends the existing
Unified Activity event constraints with `MESSAGE_RECEIVED` in the `SOCIAL`
category.

The Chat write transaction inserts the message and the recipient's Activity
notification together. If either write fails, neither is committed. The
notification contains only:

- The sender's immutable actor UUID.
- The recipient UUID.
- Event type `MESSAGE_RECEIVED`.
- Resource type `CHAT_CONVERSATION` and conversation UUID.
- A stable `chat-message:<message-id>` idempotency key.
- The message sequence number.

Message text is never copied into the notification payload. Duplicate retries
with the same client message ID return the original stored message and do not
create a second Activity notification, including if the Connect relationship
was disconnected after the original send succeeded.

A Connect request writes `CONNECTION_REQUESTED` to the recipient in the same
transaction as the relationship. Accepting writes `CONNECTION_ACCEPTED` to
the requester in the same transaction as the state transition.

Opening a conversation advances its per-user read watermark and marks the
corresponding `MESSAGE_RECEIVED` Activity notifications read in the same
transaction. The Activity tap opens the referenced conversation.

## Safety and behavior

- A caller can access a conversation only when its UUID is one of the two
  participant UUIDs.
- Recipient search and conversation creation require a current
  `CONNECTED` relationship.
- Message sending rechecks and locks the relationship at the database write
  boundary. A stale Flutter screen cannot bypass a disconnect.
- The message transaction and disconnect operation serialize on the
  relationship row. A message is either committed before disconnect or
  rejected after disconnect.
- A disconnected participant can still read the existing conversation and
  message history. The composer becomes an informational disconnected state.
- Message bodies are trimmed, non-empty, valid UTF-8, and limited to 4,000
  Unicode code points.
- A client message ID is unique per conversation and sender. Reusing it with
  the same body returns the original message; using it with different content
  returns a conflict.
- Inbox cursors use descending activity order. Message history uses the
  monotonic per-conversation sequence cursor, with a maximum page size of 50.
- Read state is maintained separately for each participant. The client sends
  the highest message sequence returned to the open conversation view; newer
  messages arriving after that page was loaded remain unread.
- Unexpected failures are logged with stable reason codes, without message
  bodies or access tokens.

## Flutter integration

- `ChatApi`, `ChatRepository`, and `ChatController` use the existing
  authenticated `ApiClient` and current access-token provider.
- The Message tab loads the authenticated conversation inbox. It provides
  separate actions to search already-connected users for a conversation and
  discover other active users to send a Connect request.
- Incoming Connect requests are rendered in the existing Activity interface,
  where the recipient can accept or decline.
- Accepting a request refreshes the relationship and enables the recipient
  to start a conversation with that account.
- The Message tab refreshes its inbox on authenticated app entry and when the
  Message tab is selected. Activity loads from the same persistent unified
  notification API.
- Tapping a `MESSAGE_RECEIVED` Activity item opens its conversation. Loading
  the conversation advances the server-side read watermark and clears matching
  message notifications.
- No OS push notifications, WebSocket, or periodic background polling are
  included in this release.

The conversation UI reuses existing FIXBACK theme tokens and shared shell
components, including `AppMenuHeader`, `AppUserAvatar`,
`AppIconActionButton`, and `ContainerTransformSurface`. It does not create a
separate theme, avatar, header, or spacing system.

## Migrations

- `000028_user_notifications`: existing unified Activity inbox, already
  integrated in `main`.
- `000029_user_connections`: authoritative Connect relationships.
- `000030_message_received_notifications`: adds the message event type to
  Unified Activity constraints.
- `000100_chat_direct_messages`: direct conversation and message persistence.

Apply migrations in ascending version order to a dedicated development or test
database. The CI workflow applies all migrations to an isolated PostgreSQL
test database before running Chat integration tests. The test helper itself
does not create, migrate, truncate, or reset a database.

## E2E verification

The PostgreSQL E2E test
`TestChatConnectMessageActivityPostgreSQLE2E` exercises this sequence:

1. Search for an account that is not connected.
2. Verify that conversation creation is rejected before Connect.
3. Create a Connect request and verify the recipient's Activity event.
4. Verify the pending request does not appear in Chat recipient search.
5. Accept the request and verify the requester's Activity event.
6. Verify both accounts can now discover each other and create a direct chat.
7. Send a text message and verify the receiver's `MESSAGE_RECEIVED` record.
8. Retry the same client message ID and verify no duplicate notification.
9. Open the conversation and verify the Activity notification is marked read.
10. Disconnect and verify historical messages remain readable while new sends
    are rejected.

The Chat workflow additionally runs Go unit/HTTP tests, `go vet`, Flutter
analysis, and the Flutter test suite.
