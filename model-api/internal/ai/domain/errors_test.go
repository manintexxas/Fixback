package domain

import (
	"errors"
	"testing"
)

func TestAIErrorUnwrapsCause(t *testing.T) {
	cause := errors.New("provider timeout")
	err := NewAIError(ErrorProviderTimeout, "model1.generate", true, cause)
	if !errors.Is(err, cause) {
		t.Fatal("AIError should expose its cause through Unwrap")
	}
	if !err.Retryable {
		t.Fatal("expected timeout error to be retryable")
	}
}
