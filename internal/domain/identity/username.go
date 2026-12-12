package identity

// NormalizeUsername converts ASCII uppercase letters to lowercase.
// Validation must be performed separately using the username policy.
func NormalizeUsername(input string) string {
	normalized := []byte(input)

	for i, char := range normalized {
		if char >= 'A' && char <= 'Z' {
			normalized[i] = char + ('a' - 'A')
		}
	}

	return string(normalized)
}
