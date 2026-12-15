package sanitizer

import "fmt"

type PasswordValidator struct {
	validator *Validator
}

func NewPasswordValidator() (*PasswordValidator, error) {
	validator, err := New(DefaultProfiles())
	if err != nil {
		return nil, fmt.Errorf(
			"initialize password validator: %w",
			err,
		)
	}

	return &PasswordValidator{
		validator: validator,
	}, nil
}

// ValidatePasswordInput validates the ASCII-only password input
// accepted during login. It deliberately does not enforce the
// password creation complexity policy.
func (v *PasswordValidator) ValidatePasswordInput(
	input string,
) (bool, int, error) {
	return v.validate(ProfilePasswordInput, input)
}

// ValidateNewPassword validates a password that is being created
// or changed. It applies the complete password complexity policy.
func (v *PasswordValidator) ValidateNewPassword(
	input string,
) (bool, int, error) {
	return v.validate(ProfilePassword, input)
}

func (v *PasswordValidator) validate(
	profile ProfileName,
	input string,
) (bool, int, error) {
	if v == nil || v.validator == nil {
		return false, 0, ErrValidatorUnavailable
	}

	result, err := v.validator.Validate(profile, input)
	if err != nil {
		return false, 0, fmt.Errorf(
			"validate password: %w",
			err,
		)
	}

	if !result.Valid {
		return false, result.TotalViolations, nil
	}

	// Sanitized permits ASCII whitespace categories. FIXBACK only
	// permits the ordinary ASCII space, not tabs or line breaks.
	violations := countNonPrintableASCII(input)
	if violations > 0 {
		return false, violations, nil
	}

	return true, 0, nil
}

func countNonPrintableASCII(input string) int {
	violations := 0

	for i := 0; i < len(input); i++ {
		char := input[i]

		if char < 0x20 || char > 0x7E {
			violations++
		}
	}

	return violations
}
