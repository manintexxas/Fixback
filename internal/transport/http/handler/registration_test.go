package handler

import (
	"bytes"
	"context"
	"encoding/json"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	appauth "FB/internal/application/auth"
	"FB/internal/domain/identity"
	domainotp "FB/internal/domain/otp"

	"github.com/gin-gonic/gin"
)

type registrationWorkflowFake struct {
	startEmail string
	resendEmail string
	resendErr error
	verifyEmail string
	verifyCode string
	completed appauth.RegistrationRequest
}

func (f *registrationWorkflowFake) Start(_ context.Context, email string) (appauth.RegistrationStartResult, error) {
	f.startEmail = email
	return appauth.RegistrationStartResult{
		EmailAvailable: true,
		Challenge: appauth.OTPChallengeState{
			ChallengeID: "challenge-1",
			Purpose: domainotp.PurposeRegistration,
			Status: domainotp.StatusDeliveryPending,
			DeliveryPending: true,
			DeliveryStatus: domainotp.DeliveryQueued,
			ResendCooldownSeconds: 30,
		},
	}, nil
}

func (f *registrationWorkflowFake) Resend(_ context.Context, email string) (appauth.OTPChallengeState, error) {
	f.resendEmail = email
	if f.resendErr != nil {
		return appauth.OTPChallengeState{}, f.resendErr
	}
	return appauth.OTPChallengeState{
		ChallengeID: "challenge-1",
		Purpose: domainotp.PurposeRegistration,
		Status: domainotp.StatusDeliveryPending,
		DeliveryPending: true,
		DeliveryStatus: domainotp.DeliveryQueued,
		ResendCooldownSeconds: 30,
	}, nil
}

func (f *registrationWorkflowFake) LoadOTPState(_ context.Context, email string) (appauth.OTPChallengeState, error) {
	return appauth.OTPChallengeState{
		ChallengeID: "challenge-1",
		Purpose: domainotp.PurposeRegistration,
		Status: domainotp.StatusDeliveryPending,
		DeliveryPending: true,
		DeliveryStatus: domainotp.DeliveryProcessing,
	}, nil
}

func (f *registrationWorkflowFake) Verify(_ context.Context, email, code string) (appauth.RegistrationGrantCredential, error) {
	f.verifyEmail = email
	f.verifyCode = code
	return appauth.RegistrationGrantCredential{
		Token: "registration-grant-test",
		ExpiresAt: time.Date(2026, 12, 16, 10, 10, 0, 0, time.UTC),
		ServerNow: time.Date(2026, 12, 16, 10, 0, 0, 0, time.UTC),
	}, nil
}

func (f *registrationWorkflowFake) Complete(_ context.Context, request appauth.RegistrationRequest) (identity.User, error) {
	f.completed = request
	return identity.User{
		ID: "user-1",
		Username: request.Username,
		Status: identity.AccountStatusActive,
	}, nil
}

type registrationSessionManagerFake struct {
	userID string
	rememberMe bool
}

func (f *registrationSessionManagerFake) Start(_ context.Context, userID string, rememberMe bool) (appauth.TokenPair, error) {
	f.userID = userID
	f.rememberMe = rememberMe
	return appauth.TokenPair{
		AccessToken: "access-token",
		RefreshToken: "refresh-token",
		TokenType: "Bearer",
		ExpiresIn: 900,
	}, nil
}

func (f *registrationSessionManagerFake) Logout(context.Context, string) error {
	return nil
}

func TestRegistrationHandlerRegistersAndServesAllRoutes(t *testing.T) {
	gin.SetMode(gin.TestMode)

	workflow := &registrationWorkflowFake{}
	sessions := &registrationSessionManagerFake{}
	logger := slog.New(slog.NewTextHandler(io.Discard, nil))

	handler, err := NewRegistrationHandler(workflow, sessions, logger, 2*time.Second)
	if err != nil {
		t.Fatalf("create registration handler: %v", err)
	}

	engine := gin.New()
	handler.RegisterRoutes(engine)

	t.Run("start queues initial OTP delivery", func(t *testing.T) {
		response := performRegistrationRequest(
			t, engine, http.MethodPost, "/v1/auth/registration/start",
			`{"email":"new@example.test"}`,
		)
		if response.Code != http.StatusOK {
			t.Fatalf("status = %d, want %d; body=%s", response.Code, http.StatusOK, response.Body.String())
		}
		if workflow.startEmail != "new@example.test" {
			t.Fatalf("start email = %q", workflow.startEmail)
		}
		var payload struct {
			Data struct {
				EmailAvailable bool `json:"email_available"`
				Challenge struct {
					DeliveryPending bool `json:"delivery_pending"`
				} `json:"challenge"`
			} `json:"data"`
		}
		if err := json.Unmarshal(response.Body.Bytes(), &payload); err != nil {
			t.Fatalf("decode start response: %v", err)
		}
		if !payload.Data.EmailAvailable || !payload.Data.Challenge.DeliveryPending {
			t.Fatalf("unexpected start response: %+v", payload.Data)
		}
	})

	t.Run("status reads the current delivery state", func(t *testing.T) {
		response := performRegistrationRequest(
			t, engine, http.MethodPost, "/v1/auth/registration/status",
			`{"email":"new@example.test"}`,
		)
		if response.Code != http.StatusOK {
			t.Fatalf("status = %d, want %d; body=%s", response.Code, http.StatusOK, response.Body.String())
		}
		var payload struct {
			Data struct {
				DeliveryPending bool `json:"delivery_pending"`
				DeliveryStatus string `json:"delivery_status"`
			} `json:"data"`
		}
		if err := json.Unmarshal(response.Body.Bytes(), &payload); err != nil {
			t.Fatalf("decode status response: %v", err)
		}
		if !payload.Data.DeliveryPending || payload.Data.DeliveryStatus != string(domainotp.DeliveryProcessing) {
			t.Fatalf("unexpected status response: %+v", payload.Data)
		}
	})

	t.Run("resend cooldown is not classified as rate limiting", func(t *testing.T) {
		workflow.resendErr = domainotp.ErrResendCooldown
		response := performRegistrationRequest(
			t, engine, http.MethodPost, "/v1/auth/registration/resend",
			`{"email":"new@example.test"}`,
		)
		workflow.resendErr = nil
		if response.Code != http.StatusConflict {
			t.Fatalf("status = %d, want %d; body=%s", response.Code, http.StatusConflict, response.Body.String())
		}
		var payload map[string]string
		if err := json.Unmarshal(response.Body.Bytes(), &payload); err != nil {
			t.Fatalf("decode cooldown response: %v", err)
		}
		if payload["error"] != "otp_resend_cooldown" {
			t.Fatalf("error = %q, want otp_resend_cooldown", payload["error"])
		}
	})

	t.Run("verify returns registration grant", func(t *testing.T) {
		response := performRegistrationRequest(
			t, engine, http.MethodPost, "/v1/auth/registration/verify",
			`{"email":"new@example.test","code":"123456"}`,
		)
		if response.Code != http.StatusOK {
			t.Fatalf("status = %d, want %d; body=%s", response.Code, http.StatusOK, response.Body.String())
		}
		if workflow.verifyEmail != "new@example.test" || workflow.verifyCode != "123456" {
			t.Fatalf("unexpected verification command: email=%q code=%q", workflow.verifyEmail, workflow.verifyCode)
		}
		var payload struct {
			Data struct {
				Grant string `json:"registration_grant"`
			} `json:"data"`
		}
		if err := json.Unmarshal(response.Body.Bytes(), &payload); err != nil {
			t.Fatalf("decode verify response: %v", err)
		}
		if payload.Data.Grant != "registration-grant-test" {
			t.Fatalf("registration grant = %q", payload.Data.Grant)
		}
	})

	t.Run("resend returns delivery state", func(t *testing.T) {
		response := performRegistrationRequest(
			t, engine, http.MethodPost, "/v1/auth/registration/resend",
			`{"email":"new@example.test"}`,
		)
		if response.Code != http.StatusOK {
			t.Fatalf("status = %d, want %d; body=%s", response.Code, http.StatusOK, response.Body.String())
		}
		if workflow.resendEmail != "new@example.test" {
			t.Fatalf("resend email = %q", workflow.resendEmail)
		}
	})

	t.Run("complete creates account and applies remember-me", func(t *testing.T) {
		response := performRegistrationRequest(
			t, engine, http.MethodPost, "/v1/auth/registration/complete",
			`{"email":"new@example.test","registration_grant":"registration-grant-test","username":"new_user","password":"StrongPass123!","remember_me":true}`,
		)
		if response.Code != http.StatusCreated {
			t.Fatalf("status = %d, want %d; body=%s", response.Code, http.StatusCreated, response.Body.String())
		}
		if workflow.completed.Email != "new@example.test" ||
			workflow.completed.GrantToken != "registration-grant-test" ||
			workflow.completed.Username != "new_user" ||
			workflow.completed.Password != "StrongPass123!" {
			t.Fatalf("unexpected registration command: %+v", workflow.completed)
		}
		if sessions.userID != "user-1" || !sessions.rememberMe {
			t.Fatalf("session start user=%q rememberMe=%v", sessions.userID, sessions.rememberMe)
		}
		var payload struct {
			Data struct {
				AccessToken string `json:"access_token"`
				RefreshToken string `json:"refresh_token"`
				User struct {
					ID string `json:"id"`
					Username string `json:"username"`
				} `json:"user"`
			} `json:"data"`
		}
		if err := json.Unmarshal(response.Body.Bytes(), &payload); err != nil {
			t.Fatalf("decode complete response: %v", err)
		}
		if payload.Data.AccessToken != "access-token" ||
			payload.Data.RefreshToken != "refresh-token" ||
			payload.Data.User.ID != "user-1" ||
			payload.Data.User.Username != "new_user" {
			t.Fatalf("unexpected complete response: %+v", payload.Data)
		}
	})
}

func performRegistrationRequest(
	t *testing.T,
	engine http.Handler,
	method string,
	path string,
	body string,
) *httptest.ResponseRecorder {
	t.Helper()
	request := httptest.NewRequest(method, path, bytes.NewBufferString(body))
	request.Header.Set("Content-Type", "application/json")
	response := httptest.NewRecorder()
	engine.ServeHTTP(response, request)
	return response
}
