package handler

import (
	"encoding/json"
	"net/http"
	"time"
	"net/http/httptest"
	"testing"

	domainotp "FB/internal/domain/otp"

	"github.com/gin-gonic/gin"
)

func newOTPErrorTestContext() (*gin.Context, *httptest.ResponseRecorder) {
	gin.SetMode(gin.TestMode)
	recorder := httptest.NewRecorder()
	context, _ := gin.CreateTestContext(recorder)
	context.Request = httptest.NewRequest(http.MethodPost, "/", nil)
	return context, recorder
}

func assertOTPErrorResponse(
	t *testing.T,
	recorder *httptest.ResponseRecorder,
	expectedStatus int,
	expectedCode string,
	expectRetryAfter bool,
) {
	t.Helper()

	if recorder.Code != expectedStatus {
		t.Fatalf("status = %d, want %d; body=%s", recorder.Code, expectedStatus, recorder.Body.String())
	}

	var payload map[string]any
	if err := json.Unmarshal(recorder.Body.Bytes(), &payload); err != nil {
		t.Fatalf("decode error response: %v", err)
	}
	if payload["error"] != expectedCode {
		t.Fatalf("error = %v, want %q", payload["error"], expectedCode)
	}
	_, hasRetryAfter := payload["retry_after_seconds"]
	if hasRetryAfter != expectRetryAfter {
		t.Fatalf("retry_after_seconds present = %t, want %t", hasRetryAfter, expectRetryAfter)
	}
}

func TestRegistrationOTPResendErrorsKeepPermanentLimitsOutOfRateLimit(t *testing.T) {
	t.Run("resend quota exhausted is a conflict without retry timer", func(t *testing.T) {
		context, recorder := newOTPErrorTestContext()
		(&RegistrationHandler{}).writeError(context, domainotp.ErrResendLimit, "resend")
		assertOTPErrorResponse(t, recorder, http.StatusConflict, "otp_resend_limit_reached", false)
	})

	t.Run("temporary verification lock returns its remaining cooldown", func(t *testing.T) {
		context, recorder := newOTPErrorTestContext()
		(&RegistrationHandler{}).writeError(context, domainotp.NewChallengeLockedError(60*time.Second), "verify")
		assertOTPErrorResponse(t, recorder, http.StatusTooManyRequests, "too_many_requests", true)
		var payload map[string]any
		if err := json.Unmarshal(recorder.Body.Bytes(), &payload); err != nil {
			t.Fatalf("decode lock response: %v", err)
		}
		if payload["retry_after_seconds"] != float64(60) {
			t.Fatalf("retry_after_seconds = %v, want 60", payload["retry_after_seconds"])
		}
	})

	 t.Run("expired verification lock is a conflict without retry timer", func(t *testing.T) {
		context, recorder := newOTPErrorTestContext()
		(&RegistrationHandler{}).writeError(context, domainotp.ErrChallengeLocked, "verify")
		assertOTPErrorResponse(t, recorder, http.StatusConflict, "otp_challenge_locked", false)
	})
}

func TestRecoveryOTPResendErrorsKeepPermanentLimitsOutOfRateLimit(t *testing.T) {
	t.Run("resend quota exhausted is a conflict without retry timer", func(t *testing.T) {
		context, recorder := newOTPErrorTestContext()
		(&RecoveryHandler{}).writeError(context, domainotp.ErrResendLimit, "resend")
		assertOTPErrorResponse(t, recorder, http.StatusConflict, "otp_resend_limit_reached", false)
	})

	t.Run("temporary verification lock returns its remaining cooldown", func(t *testing.T) {
		context, recorder := newOTPErrorTestContext()
		(&RecoveryHandler{}).writeError(context, domainotp.NewChallengeLockedError(60*time.Second), "verify")
		assertOTPErrorResponse(t, recorder, http.StatusTooManyRequests, "too_many_requests", true)
		var payload map[string]any
		if err := json.Unmarshal(recorder.Body.Bytes(), &payload); err != nil {
			t.Fatalf("decode lock response: %v", err)
		}
		if payload["retry_after_seconds"] != float64(60) {
			t.Fatalf("retry_after_seconds = %v, want 60", payload["retry_after_seconds"])
		}
	})

	 t.Run("expired verification lock is a conflict without retry timer", func(t *testing.T) {
		context, recorder := newOTPErrorTestContext()
		(&RecoveryHandler{}).writeError(context, domainotp.ErrChallengeLocked, "verify")
		assertOTPErrorResponse(t, recorder, http.StatusConflict, "otp_challenge_locked", false)
	})
}
