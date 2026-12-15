package sanitizer

import "fmt"

type UsernameValidator struct {
	validator *Validator
}

func NewUsernameValidator() (*UsernameValidator, error) {
	validator, err := New(DefaultProfiles())
	if err != nil {
		return nil, fmt.Errorf(
			"initialize username validator: %w",
			err,
		)
	}

	return &UsernameValidator{
		validator: validator,
	}, nil
}

// ValidateUsername validates a canonical lowercase username.
//
// Sanitized performs the general character-category and length checks.
// FIXBACK adds an exact character allowlist because Sanitized's symbol
// category is intentionally broader than the username policy.
//
// Allowed characters:
//   - a-z
//   - 0-9
//   - dot
//   - underscore
//   - hyphen
func (v *UsernameValidator) ValidateUsername(
	input string,
) (bool, int, error) {
	if v == nil || v.validator == nil {
		return false, 0, ErrValidatorUnavailable
	}

	result, err := v.validator.Validate(ProfileUsername, input)
	if err != nil {
		return false, 0, fmt.Errorf(
			"validate username: %w",
			err,
		)
	}

	if !result.Valid {
		return false, result.TotalViolations, nil
	}

	violations := countInvalidUsernameCharacters(input)

	if violations > 0 {
		return false, violations, nil
	}

	return true, 0, nil
}

func countInvalidUsernameCharacters(input string) int {
	violations := 0

	for i := 0; i < len(input); i++ {
		if !isAllowedUsernameCharacter(input[i]) {
			violations++
		}
	}

	return violations
}

func isAllowedUsernameCharacter(char byte) bool {
	return (char >= 'a' && char <= 'z') ||
		(char >= '0' && char <= '9') ||
		char == '.' ||
		char == '_' ||
		char == '-'
}
