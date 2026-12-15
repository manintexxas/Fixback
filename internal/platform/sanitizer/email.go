package sanitizer

import (
	"fmt"

	"FB/internal/domain/identity"
)

type EmailValidator struct {
	validator *Validator
}

func NewEmailValidator() (*EmailValidator, error) {
	validator, err := New(DefaultProfiles())
	if err != nil {
		return nil, fmt.Errorf(
			"initialize email validator: %w",
			err,
		)
	}

	return &EmailValidator{
		validator: validator,
	}, nil
}

// ValidateEmail validates a canonical lowercase email address.
//
// The caller must normalize the input using identity.NormalizeEmail
// before invoking this method.
//
// Sanitized performs general ASCII character-category and length checks.
// FIXBACK performs the actual email syntax validation.
func (v *EmailValidator) ValidateEmail(
	input string,
) (bool, int, error) {
	if v == nil || v.validator == nil {
		return false, 0, ErrValidatorUnavailable
	}

	// Ensure the input has already passed canonicalization.
	if identity.NormalizeEmail(input) != input {
		return false, 1, nil
	}

	result, err := v.validator.Validate(ProfileEmail, input)
	if err != nil {
		return false, 0, fmt.Errorf(
			"validate email: %w",
			err,
		)
	}

	if !result.Valid {
		return false, result.TotalViolations, nil
	}

	if err := identity.ValidateEmailSyntax(input); err != nil {
		return false, 1, nil
	}

	return true, 0, nil
}
