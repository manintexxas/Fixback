package social

import (
	"errors"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"
)

var (
	ErrPostNotFound    = errors.New("published post not found")
	ErrInvalidPostID   = errors.New("invalid post ID")
	ErrInvalidUsername = errors.New("invalid username")
	ErrInvalidComment  = errors.New("invalid comment")
	ErrProfileNotFound = errors.New("public profile not found")
)

const MaximumCommentRunes = 1000

type ConnectionState string

const (
	ConnectionNone            ConnectionState = "NONE"
	ConnectionOutgoingPending ConnectionState = "OUTGOING_PENDING"
	ConnectionSelf            ConnectionState = "SELF"
)

type Interactions struct {
	Liked        bool `json:"liked"`
	LikeCount    int  `json:"like_count"`
	CommentCount int  `json:"comment_count"`
	ShareCount   int  `json:"share_count"`
}

type Comment struct {
	ID             string    `json:"id"`
	AuthorUsername string    `json:"author_username"`
	AuthorInitials string    `json:"author_initials"`
	Message        string    `json:"message"`
	CreatedAt      time.Time `json:"created_at"`
}

type PublicProfileStatistics struct {
	Posts         int64 `json:"posts_count"`
	Contributions int64 `json:"contributions_count"`
	Connections   int64 `json:"connections_count"`
	Impact        int64 `json:"impact_count"`
}

type PublicProfile struct {
	Username        string                   `json:"username"`
	LocationLabel   string                   `json:"location_label"`
	ConnectionState ConnectionState           `json:"connection_state"`
	Statistics      PublicProfileStatistics  `json:"statistics"`
}

func NormalizePostID(raw string) (string, error) {
	value := strings.TrimSpace(raw)
	if value == "" || len(value) > 128 {
		return "", ErrInvalidPostID
	}
	for _, r := range value {
		if unicode.IsControl(r) || unicode.IsSpace(r) {
			return "", ErrInvalidPostID
		}
	}
	return value, nil
}

func NormalizeUsername(raw string) (string, error) {
	value := strings.ToLower(strings.TrimSpace(raw))
	if len(value) < 3 || len(value) > 30 {
		return "", ErrInvalidUsername
	}
	for _, r := range value {
		if (r >= 'a' && r <= 'z') || (r >= '0' && r <= '9') || r == '_' || r == '.' || r == '-' {
			continue
		}
		return "", ErrInvalidUsername
	}
	return value, nil
}

func NormalizeComment(raw string) (string, error) {
	if !utf8.ValidString(raw) {
		return "", ErrInvalidComment
	}
	value := strings.TrimSpace(raw)
	if value == "" || utf8.RuneCountInString(value) > MaximumCommentRunes {
		return "", ErrInvalidComment
	}
	for _, r := range value {
		if unicode.IsControl(r) && r != '\n' && r != '\t' {
			return "", ErrInvalidComment
		}
	}
	return value, nil
}
