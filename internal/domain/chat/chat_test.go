package chat

import (
	"strings"
	"testing"
	"time"
)

func TestNormalizeMessage(t *testing.T) {
	got, err := NormalizeMessage("  halo dunia  ")
	if err != nil { t.Fatalf("NormalizeMessage() error = %v", err) }
	if got != "halo dunia" { t.Fatalf("NormalizeMessage() = %q", got) }
	if _, err := NormalizeMessage("   "); err != ErrInvalidMessage {
		t.Fatalf("empty message error = %v", err)
	}
	if _, err := NormalizeMessage(strings.Repeat("a", MaximumMessageRunes+1)); err != ErrMessageTooLong {
		t.Fatalf("long message error = %v", err)
	}
	if _, err := NormalizeMessage(strings.Repeat("界", MaximumMessageRunes)); err != nil {
		t.Fatalf("Unicode message at limit rejected: %v", err)
	}
}

func TestNormalizeClientMessageID(t *testing.T) {
	got, err := NormalizeClientMessageID("  client-msg_123  ")
	if err != nil { t.Fatalf("NormalizeClientMessageID() error = %v", err) }
	if got != "client-msg_123" { t.Fatalf("normalized ID = %q", got) }
	for _, invalid := range []string{"short", "contains spaces", "invalid/slash", strings.Repeat("x", 129)} {
		if _, err := NormalizeClientMessageID(invalid); err != ErrInvalidClientMessageID {
			t.Errorf("NormalizeClientMessageID(%q) error = %v", invalid, err)
		}
	}
}

func TestValidateCursor(t *testing.T) {
	validID := "11111111-1111-4111-8111-111111111111"
	if err := ValidateCursor(nil); err != nil { t.Fatalf("nil cursor error = %v", err) }
	valid := &Cursor{At: time.Date(2026, 12, 17, 0, 0, 0, 0, time.UTC), ID: validID}
	if err := ValidateCursor(valid); err != nil { t.Fatalf("valid cursor rejected: %v", err) }
	if err := ValidateCursor(&Cursor{ID: validID}); err != ErrInvalidCursor {
		t.Fatalf("empty cursor error = %v", err)
	}
	if err := ValidateCursor(&Cursor{ID: validID, Sequence: 7}); err != nil {
		t.Fatalf("valid sequence cursor rejected: %v", err)
	}
	if err := ValidateCursor(&Cursor{ID: validID, At: time.Now(), Sequence: 7}); err != ErrInvalidCursor {
		t.Fatalf("mixed cursor error = %v", err)
	}
	if err := ValidateCursor(&Cursor{At: time.Now(), ID: "not-a-uuid"}); err != ErrInvalidCursor {
		t.Fatalf("invalid ID cursor error = %v", err)
	}
}

func TestNormalizePageSize(t *testing.T) {
	cases := []struct{ input, want int }{
		{0, 20}, {-1, 20}, {1, 1}, {20, 20},
		{MaximumPageSize, MaximumPageSize}, {MaximumPageSize + 1, MaximumPageSize},
	}
	for _, test := range cases {
		if got := NormalizePageSize(test.input); got != test.want {
			t.Errorf("NormalizePageSize(%d) = %d, want %d", test.input, got, test.want)
		}
	}
}

func TestRecipientQueryLength(t *testing.T) {
	if _, err := NormalizeRecipientQuery("x"); err != ErrInvalidRecipientQuery {
		t.Fatalf("short query error = %v", err)
	}
	if _, err := NormalizeRecipientQuery("  ro  "); err != nil {
		t.Fatalf("valid query error = %v", err)
	}
}
