package profile

import (
	"errors"
	"strings"
	"testing"
)

func TestNormalizeProfileLocation(t *testing.T) {
	tests := []struct {
		name    string
		input   string
		want    string
		wantErr bool
	}{
		{name: "trims surrounding whitespace", input: "  Jakarta Timur  ", want: "Jakarta Timur"},
		{name: "empty value clears location", input: "   ", want: ""},
		{name: "accepts unicode labels", input: "Kota Yogyakarta", want: "Kota Yogyakarta"},
		{name: "accepts exactly maximum runes", input: strings.Repeat("a", MaxProfileLocationRunes), want: strings.Repeat("a", MaxProfileLocationRunes)},
		{name: "rejects too many runes", input: strings.Repeat("a", MaxProfileLocationRunes+1), wantErr: true},
		{name: "rejects line breaks", input: "Jakarta\nTimur", wantErr: true},
		{name: "rejects embedded control characters", input: "Jakarta\x00Timur", wantErr: true},
	}

	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got, err := NormalizeProfileLocation(test.input)
			if test.wantErr {
				if !errors.Is(err, ErrInvalidProfileLocation) {
					t.Fatalf("error = %v, want ErrInvalidProfileLocation", err)
				}
				return
			}
			if err != nil {
				t.Fatalf("NormalizeProfileLocation() error = %v", err)
			}
			if got != test.want {
				t.Fatalf("location = %q, want %q", got, test.want)
			}
		})
	}
}
