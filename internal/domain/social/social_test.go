package social

import (
	"errors"
	"strings"
	"testing"
)

func TestNormalizeUsername(t *testing.T) {
	got, err := NormalizeUsername("  Endruw_01-01 ")
	if err != nil {
		t.Fatalf("NormalizeUsername() error = %v", err)
	}
	if got != "endruw_01-01" {
		t.Fatalf("NormalizeUsername() = %q, want endruw_01-01", got)
	}
	for _, value := range []string{"ab", "has space", strings.Repeat("a", 31), "invalid/name"} {
		if _, err := NormalizeUsername(value); !errors.Is(err, ErrInvalidUsername) {
			t.Errorf("NormalizeUsername(%q) error = %v, want ErrInvalidUsername", value, err)
		}
	}
}

func TestNormalizeComment(t *testing.T) {
	got, err := NormalizeComment("  Jalan berlubang 🚧  ")
	if err != nil {
		t.Fatalf("NormalizeComment() error = %v", err)
	}
	if got != "Jalan berlubang 🚧" {
		t.Fatalf("NormalizeComment() = %q", got)
	}
	if _, err := NormalizeComment(" \n \t "); !errors.Is(err, ErrInvalidComment) {
		t.Fatalf("blank comment error = %v, want ErrInvalidComment", err)
	}
	if _, err := NormalizeComment(strings.Repeat("x", MaximumCommentRunes+1)); !errors.Is(err, ErrInvalidComment) {
		t.Fatalf("oversized comment error = %v, want ErrInvalidComment", err)
	}
}

func TestNormalizePostID(t *testing.T) {
	if got, err := NormalizePostID(" post-mock-123 "); err != nil || got != "post-mock-123" {
		t.Fatalf("NormalizePostID() = %q, %v", got, err)
	}
	if _, err := NormalizePostID("bad\nid"); !errors.Is(err, ErrInvalidPostID) {
		t.Fatalf("control character error = %v, want ErrInvalidPostID", err)
	}
}
