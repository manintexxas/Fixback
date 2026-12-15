package identity

import (
	"errors"
	"fmt"
	"strings"
	"unicode/utf8"
)

const (
	EmailMaxLength            = 254
	EmailLocalPartMaxLength   = 64
	EmailDomainMaxLength      = 253
	EmailDomainLabelMaxLength = 63
)

var ErrInvalidEmailSyntax = errors.New("invalid email syntax")

// NormalizeEmail trims surrounding whitespace and converts ASCII uppercase
// letters into lowercase.
//
// FIXBACK stores the complete email address in lowercase, including
// the local part, according to its canonical identity policy.
//
// Internal whitespace is not removed.
func NormalizeEmail(input string) string {
	return normalizeASCII(strings.TrimSpace(input))
}

// ValidateEmailSyntax validates the supported ASCII email syntax.
//
// Supported format:
//   - exactly one @;
//   - non-empty local part and domain;
//   - local part uses unquoted dot-atom characters;
//   - local part cannot start/end with a dot;
//   - consecutive dots are rejected;
//   - domain contains at least two labels;
//   - domain labels contain ASCII letters, numbers, and hyphens;
//   - domain labels cannot start/end with a hyphen.
func ValidateEmailSyntax(input string) error {
	if input == "" {
		return invalidEmail("address is empty")
	}

	if !utf8.ValidString(input) {
		return invalidEmail("address contains malformed UTF-8")
	}

	if len(input) > EmailMaxLength {
		return invalidEmail("address exceeds maximum length")
	}

	for i := 0; i < len(input); i++ {
		if input[i] > 127 {
			return invalidEmail("only ASCII email addresses are supported")
		}
	}

	atIndex := strings.IndexByte(input, '@')

	if atIndex <= 0 {
		return invalidEmail("missing local part or separator")
	}

	if strings.IndexByte(input[atIndex+1:], '@') >= 0 {
		return invalidEmail("multiple separators")
	}

	localPart := input[:atIndex]
	domain := input[atIndex+1:]

	if len(localPart) > EmailLocalPartMaxLength {
		return invalidEmail("local part exceeds maximum length")
	}

	if domain == "" {
		return invalidEmail("domain is empty")
	}

	if len(domain) > EmailDomainMaxLength {
		return invalidEmail("domain exceeds maximum length")
	}

	if err := validateEmailLocalPart(localPart); err != nil {
		return err
	}

	if err := validateEmailDomain(domain); err != nil {
		return err
	}

	return nil
}

func validateEmailLocalPart(localPart string) error {
	if localPart == "" {
		return invalidEmail("local part is empty")
	}

	previousDot := true

	for i := 0; i < len(localPart); i++ {
		char := localPart[i]

		if char == '.' {
			if previousDot {
				return invalidEmail("invalid dot placement in local part")
			}

			previousDot = true
			continue
		}

		if !isAllowedEmailLocalByte(char) {
			return invalidEmail("local part contains unsupported characters")
		}

		previousDot = false
	}

	if previousDot {
		return invalidEmail("local part cannot end with a dot")
	}

	return nil
}

func validateEmailDomain(domain string) error {
	labels := strings.Split(domain, ".")

	if len(labels) < 2 {
		return invalidEmail("domain must contain at least two labels")
	}

	for _, label := range labels {
		if label == "" {
			return invalidEmail("domain contains an empty label")
		}

		if len(label) > EmailDomainLabelMaxLength {
			return invalidEmail("domain label exceeds maximum length")
		}

		if label[0] == '-' || label[len(label)-1] == '-' {
			return invalidEmail("domain label cannot start or end with a hyphen")
		}

		for i := 0; i < len(label); i++ {
			if !isASCIILetterOrNumber(label[i]) && label[i] != '-' {
				return invalidEmail("domain label contains unsupported characters")
			}
		}
	}

	return nil
}

func isAllowedEmailLocalByte(char byte) bool {
	if isASCIILetterOrNumber(char) {
		return true
	}

	switch char {
	case '!', '#', '$', '%', '&', '\'', '*',
		'+', '-', '/', '=', '?', '^', '_',
		'`', '{', '|', '}', '~':
		return true
	default:
		return false
	}
}

func isASCIILetterOrNumber(char byte) bool {
	return (char >= 'a' && char <= 'z') ||
		(char >= 'A' && char <= 'Z') ||
		(char >= '0' && char <= '9')
}

func invalidEmail(reason string) error {
	return fmt.Errorf("%w: %s", ErrInvalidEmailSyntax, reason)
}
