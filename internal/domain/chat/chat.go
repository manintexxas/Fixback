package chat

import (
	"errors"
	"regexp"
	"strings"
	"time"
	"unicode/utf8"
)

const (
	MaximumMessageRunes = 4000
	MaximumPageSize = 50
	MinimumRecipientQueryRunes = 2
	MaximumRecipientQueryRunes = 64
)

var (
	ErrInvalidUserID = errors.New("invalid chat user ID")
	ErrInvalidConversationID = errors.New("invalid chat conversation ID")
	ErrInvalidParticipant = errors.New("invalid chat participant")
	ErrSelfConversation = errors.New("cannot start a conversation with yourself")
	ErrUserNotFound = errors.New("chat user not found")
	ErrConversationNotFound = errors.New("chat conversation not found")
	ErrInvalidMessage = errors.New("invalid chat message")
	ErrMessageTooLong = errors.New("chat message is too long")
	ErrInvalidClientMessageID = errors.New("invalid chat client message ID")
	ErrIdempotencyConflict = errors.New("chat client message ID was reused with different content")
	ErrInvalidRecipientQuery = errors.New("invalid chat recipient query")
	ErrInvalidCursor = errors.New("invalid chat pagination cursor")
	ErrInvalidReadSequence = errors.New("invalid chat read sequence")
	ErrNotConnected = errors.New("users are not connected")
	ErrConnectionNotFound = errors.New("connection not found")
	ErrConnectionPending = errors.New("connection request is already pending")
	ErrAlreadyConnected = errors.New("users are already connected")
	ErrConnectionNotPending = errors.New("connection request is not pending")
	ErrConnectionForbidden = errors.New("user cannot act on this connection request")
)

var uuidPattern = regexp.MustCompile("(?i)^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$")

type Recipient struct {
	UserID string `json:"user_id"`
	Username string `json:"username"`
}

// Conversation relationships use immutable user UUIDs. Usernames are resolved
// from users only when a response is read and are never persisted as keys.
type Conversation struct {
	ID string `json:"id"`
	OtherParticipant Recipient `json:"other_participant"`
	LastMessage *MessagePreview `json:"last_message,omitempty"`
	UnreadCount int `json:"unread_count"`
	CreatedAt time.Time `json:"created_at"`
	ActivityAt time.Time `json:"activity_at"`
	IsConnected bool `json:"is_connected"`
}

type ConnectionCandidate struct {
	UserID string `json:"user_id"`
	Username string `json:"username"`
}

type Connection struct {
	ID string `json:"id"`
	ParticipantLowID string `json:"participant_low_id"`
	ParticipantHighID string `json:"participant_high_id"`
	RequestedByUserID string `json:"requested_by_user_id"`
	Status string `json:"status"`
	RequestedAt time.Time `json:"requested_at"`
	AcceptedAt *time.Time `json:"accepted_at,omitempty"`
}

type MessagePreview struct {
	SenderID string `json:"sender_id"`
	Body string `json:"body"`
	Sequence int64 `json:"sequence"`
	CreatedAt time.Time `json:"created_at"`
}

type Message struct {
	ID string `json:"id"`
	ConversationID string `json:"conversation_id"`
	SenderID string `json:"sender_id"`
	Body string `json:"body"`
	Sequence int64 `json:"sequence"`
	CreatedAt time.Time `json:"created_at"`
}

type Cursor struct {
	At time.Time `json:"at"`
	ID string `json:"id"`
	Sequence int64 `json:"sequence,omitempty"`
}

func ValidateUserID(raw string) error {
	if !uuidPattern.MatchString(strings.TrimSpace(raw)) {
		return ErrInvalidUserID
	}
	return nil
}

func ValidateConversationID(raw string) error {
	if !uuidPattern.MatchString(strings.TrimSpace(raw)) {
		return ErrInvalidConversationID
	}
	return nil
}

func NormalizeRecipientQuery(raw string) (string, error) {
	value := strings.TrimSpace(raw)
	if !utf8.ValidString(value) {
		return "", ErrInvalidRecipientQuery
	}
	count := utf8.RuneCountInString(value)
	if count < MinimumRecipientQueryRunes || count > MaximumRecipientQueryRunes {
		return "", ErrInvalidRecipientQuery
	}
	return value, nil
}

func NormalizeMessage(raw string) (string, error) {
	if !utf8.ValidString(raw) {
		return "", ErrInvalidMessage
	}
	value := strings.TrimSpace(raw)
	if value == "" {
		return "", ErrInvalidMessage
	}
	if utf8.RuneCountInString(value) > MaximumMessageRunes {
		return "", ErrMessageTooLong
	}
	return value, nil
}

func NormalizeClientMessageID(raw string) (string, error) {
	value := strings.TrimSpace(raw)
	if len(value) < 8 || len(value) > 128 {
		return "", ErrInvalidClientMessageID
	}
	for _, character := range value {
		if (character >= 'a' && character <= 'z') ||
			(character >= 'A' && character <= 'Z') ||
			(character >= '0' && character <= '9') ||
			character == '-' || character == '_' || character == '.' || character == ':' {
			continue
		}
		return "", ErrInvalidClientMessageID
	}
	return value, nil
}

func ValidateCursor(cursor *Cursor) error {
	if cursor == nil {
		return nil
	}
	if ValidateConversationID(cursor.ID) != nil {
		return ErrInvalidCursor
	}
	// Inbox cursors use the activity timestamp. Message cursors use the
	// monotonic sequence. The two cursor formats must not be mixed.
	if cursor.Sequence > 0 && cursor.At.IsZero() {
		return nil
	}
	if cursor.Sequence == 0 && !cursor.At.IsZero() {
		return nil
	}
	return ErrInvalidCursor
}

func NormalizePageSize(limit int) int {
	if limit < 1 {
		return 20
	}
	if limit > MaximumPageSize {
		return MaximumPageSize
	}
	return limit
}
