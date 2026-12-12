package sanitizer

import "fmt"

type UsernameValidator struct {
	validator *Validator
}

func NewUsernameValidator() (*UsernameValidator, error) {
	validator, err := New(DefaultProfiles())
	if err != nil {
		return nil, fmt.Errorf("initialize username validator: %w", err)
	}

	return &UsernameValidator{
		validator: validator,
	}, nil
}

// ValidateUsername validates a username using the registered username profile.
func (v *UsernameValidator) ValidateUsername(
	input string,
) (bool, int, error) {
	if v == nil || v.validator == nil {
		return false, 0, ErrValidatorUnavailable
	}

	result, err := v.validator.Validate(ProfileUsername, input)
	if err != nil {
		return false, 0, fmt.Errorf("validate username: %w", err)
	}

	return result.Valid, result.TotalViolations, nil
}
