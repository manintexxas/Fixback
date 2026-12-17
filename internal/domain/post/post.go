package post

import (
	"errors"
	"strings"
	"time"
	"unicode/utf8"
)

const MaximumBodyRunes = 4000

var (
	ErrInvalidRequestID    = errors.New("invalid post client request ID")
	ErrInvalidBody         = errors.New("invalid post body")
	ErrBodyTooLong         = errors.New("post body is too long")
	ErrIdempotencyConflict = errors.New("post request ID was reused with different content")
)

type Status string

const (
	StatusDraft        Status = "DRAFT"
	StatusMediaPending Status = "MEDIA_PENDING"
	StatusProcessing   Status = "PROCESSING"
	StatusPublished    Status = "PUBLISHED"
	StatusSoftRejected Status = "SOFT_REJECTED"
	StatusRejected     Status = "REJECTED"
	StatusArchived     Status = "ARCHIVED"
)

type Post struct {
	ID        string    `json:"id"`
	AuthorID  string    `json:"-"`
	Body      *string   `json:"body"`
	Status    Status    `json:"status"`
	CreatedAt time.Time `json:"created_at"`
	UpdatedAt time.Time `json:"updated_at"`
}

func NormalizeBody(raw string) (*string, error) {
	if !utf8.ValidString(raw) {
		return nil, ErrInvalidBody
	}

	normalized := strings.TrimSpace(raw)
	if normalized == "" {
		return nil, nil
	}
	if utf8.RuneCountInString(normalized) > MaximumBodyRunes {
		return nil, ErrBodyTooLong
	}

	return &normalized, nil
}

func NormalizeClientRequestID(raw string) (string, error) {
	value := strings.TrimSpace(raw)
	if len(value) < 8 || len(value) > 128 {
		return "", ErrInvalidRequestID
	}

	for _, character := range value {
		if (character >= 'a' && character <= 'z') ||
			(character >= 'A' && character <= 'Z') ||
			(character >= '0' && character <= '9') ||
			character == '-' || character == '_' || character == '.' || character == ':' {
			continue
		}
		return "", ErrInvalidRequestID
	}

	return value, nil
}
