package sanitizer

import "errors"

var (
	ErrNoProfiles           = errors.New("sanitizer profiles cannot be empty")
	ErrInvalidProfileName   = errors.New("sanitizer profile name is invalid")
	ErrInvalidProfile       = errors.New("sanitizer profile configuration is invalid")
	ErrUnknownProfile       = errors.New("sanitizer profile does not exist")
	ErrValidatorUnavailable = errors.New("sanitizer validator is unavailable")
	ErrEngineExecution      = errors.New("sanitizer engine execution failed")
)
