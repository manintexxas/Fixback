package registration

import "errors"

var (
	ErrInvalidRegistrationRequest = errors.New(
		"invalid registration request",
	)

	ErrInvalidUsername = errors.New(
		"invalid username",
	)

	ErrInvalidPassword = errors.New(
		"invalid password",
	)

	ErrUsernameAlreadyTaken = errors.New(
		"username already taken",
	)

	ErrEmailAlreadyRegistered = errors.New(
		"email already registered",
	)

	ErrRegistrationUnavailable = errors.New(
		"registration service unavailable",
	)
)
