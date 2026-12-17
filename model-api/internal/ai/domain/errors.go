package domain

import "fmt"

type ErrorCode string

const (
	ErrorInvalidInput         ErrorCode = "AI_INVALID_INPUT"
	ErrorProviderConfig       ErrorCode = "AI_PROVIDER_CONFIG"
	ErrorProviderUnavailable  ErrorCode = "AI_PROVIDER_UNAVAILABLE"
	ErrorProviderTimeout      ErrorCode = "AI_PROVIDER_TIMEOUT"
	ErrorProviderRateLimit    ErrorCode = "AI_PROVIDER_RATE_LIMIT"
	ErrorInvalidOutput        ErrorCode = "AI_INVALID_OUTPUT"
	ErrorRequestCancelled     ErrorCode = "AI_REQUEST_CANCELLED"
	ErrorInternal             ErrorCode = "AI_INTERNAL_ERROR"
)

// AIError is a provider-neutral typed error. The cause is available for
// errors.Is/errors.As, but generic Error() output never includes provider text.
type AIError struct {
	Code      ErrorCode
	Operation string
	Retryable bool
	Cause     error
}

func (e *AIError) Error() string {
	if e == nil {
		return ""
	}
	// Provider error text can contain response bodies or sensitive data.
	return fmt.Sprintf("%s during %s", e.Code, e.Operation)
}

func (e *AIError) Unwrap() error {
	if e == nil {
		return nil
	}
	return e.Cause
}

func NewAIError(code ErrorCode, operation string, retryable bool, cause error) *AIError {
	return &AIError{Code: code, Operation: operation, Retryable: retryable, Cause: cause}
}
