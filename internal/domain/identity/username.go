package identity

const (
	UsernameMinLength = 3
	UsernameMaxLength = 30
)

// NormalizeUsername converts ASCII uppercase letters to lowercase.
//
// It intentionally does not:
//   - trim whitespace;
//   - remove internal whitespace;
//   - remove symbols;
//   - perform Unicode normalization.
//
// Invalid characters must be rejected by the username validator.
func NormalizeUsername(input string) string {
	return normalizeASCII(input)
}

func normalizeASCII(input string) string {
	normalized := []byte(input)

	for i, char := range normalized {
		if char >= 'A' && char <= 'Z' {
			normalized[i] = char + ('a' - 'A')
		}
	}

	return string(normalized)
}
