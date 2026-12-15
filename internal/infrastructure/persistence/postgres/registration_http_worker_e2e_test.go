package postgres

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"sync"
	"testing"
	"time"

	appauth "FB/internal/application/auth"
	domainotp "FB/internal/domain/otp"
	registrationsecurity "FB/internal/platform/security/registrationgrant"
	otpsecurity "FB/internal/platform/security/otp"
	"FB/internal/platform/security/password"
	"FB/internal/platform/security/token"
	"FB/internal/platform/sanitizer"
	authhandler "FB/internal/transport/http/handler"

	"github.com/gin-gonic/gin"
)

type registrationE2EOTPEmailSender struct {
	mu    sync.Mutex
	codes []string
}

func (s *registrationE2EOTPEmailSender) SendOTP(
	ctx context.Context,
	email string,
	purpose domainotp.Purpose,
	code string,
) error {
	if err := ctx.Err(); err != nil {
		return err
	}
	if email == "" || purpose != domainotp.PurposeRegistration || len(code) != 6 {
		return errors.New("unexpected registration OTP email payload")
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	s.codes = append(s.codes, code)
	return nil
}

func (s *registrationE2EOTPEmailSender) latestCode() string {
	s.mu.Lock()
	defer s.mu.Unlock()
	if len(s.codes) == 0 {
		return ""
	}
	return s.codes[len(s.codes)-1]
}

// TestRegistrationHTTPWorkerE2E exercises the real registration HTTP handler,
// application workflow, PostgreSQL repositories and triggers, OTP outbox
// worker, registration grant, account creation, and refresh-session creation.
// The SMTP boundary is replaced by a deterministic sender; this test does not
// claim delivery to an external mailbox.
func TestRegistrationHTTPWorkerE2E(t *testing.T) {
	f := newAuthPersistenceIntegrationFixture(t)
	ctx := f.ctx

	email := newAuthPersistenceIntegrationEmail(t)
	username := newAuthPersistenceTestUsername(t)
	plainPassword := "RegistrationE2E123!"
	hasher := password.NewArgon2id()

	usernameValidator, err := sanitizer.NewUsernameValidator()
	if err != nil {
		t.Fatalf("create username validator: %v", err)
	}
	passwordValidator, err := sanitizer.NewPasswordValidator()
	if err != nil {
		t.Fatalf("create password validator: %v", err)
	}

	logger := slog.New(slog.NewTextHandler(io.Discard, nil))
	otpHMACKey := []byte("otp-hmac-registration-e2e-key-012345")
	deliveryKey := []byte("0123456789abcdef0123456789abcdef")
	grantHMACKey := []byte("registration-grant-e2e-key-0123456789")
	jwtSigningKey := []byte("jwt-signing-registration-e2e-key-012345")
	refreshPepper := []byte("refresh-pepper-registration-e2e-key-01")

	otpCodes, err := otpsecurity.NewHMACCodeManager(otpHMACKey)
	if err != nil {
		t.Fatalf("create OTP HMAC manager: %v", err)
	}
	protector, err := otpsecurity.NewAESGCMCodeProtector(
		map[string][]byte{"registration-e2e-v1": deliveryKey},
		"registration-e2e-v1",
	)
	if err != nil {
		t.Fatalf("create OTP AES-GCM protector: %v", err)
	}
	otpService, err := appauth.NewOTPChallengeService(
		f.otpChallenges,
		otpCodes,
		protector,
		appauth.OTPChallengeConfig{
			CodeTTL:               5 * time.Minute,
			MaxAttempts:           5,
			ResendCooldown:        30 * time.Second,
			MaxResends:            2,
			DeliveryRetryCooldown: 30 * time.Second,
		},
		logger,
	)
	if err != nil {
		t.Fatalf("create OTP challenge service: %v", err)
	}

	grantTokens, err := registrationsecurity.NewHMACTokenManager(grantHMACKey)
	if err != nil {
		t.Fatalf("create registration grant token manager: %v", err)
	}
	grantService, err := appauth.NewRegistrationGrantService(
		f.registrationGrants,
		grantTokens,
		appauth.RegistrationGrantConfig{TTL: 10 * time.Minute},
		logger,
	)
	if err != nil {
		t.Fatalf("create registration grant service: %v", err)
	}

	registrationRepository := NewRegistrationRepository(f.pool)
	registrationService, err := appauth.NewRegistrationService(
		registrationRepository,
		grantService,
		hasher,
		usernameValidator,
		passwordValidator,
		logger,
	)
	if err != nil {
		t.Fatalf("create registration account service: %v", err)
	}
	registrationFlow, err := appauth.NewRegistrationFlowService(
		registrationRepository,
		otpService,
		grantService,
		registrationService,
		logger,
	)
	if err != nil {
		t.Fatalf("create registration workflow: %v", err)
	}

	accessTokens, err := token.NewJWTManager(jwtSigningKey, "fixback-test", "fixback-user-api")
	if err != nil {
		t.Fatalf("create access token manager: %v", err)
	}
	refreshTokens, err := token.NewRefreshTokenManager(refreshPepper)
	if err != nil {
		t.Fatalf("create refresh token manager: %v", err)
	}
	standardTTL := 8 * time.Hour
	rememberMeTTL := 30 * 24 * time.Hour
	sessionService, err := appauth.NewSessionService(
		NewSessionRepository(f.pool),
		accessTokens,
		refreshTokens,
		logger,
		appauth.SessionLifetimeConfig{
			StandardRefreshTTL:   standardTTL,
			RememberMeRefreshTTL: rememberMeTTL,
		},
	)
	if err != nil {
		t.Fatalf("create session service: %v", err)
	}

	registrationHandler, err := authhandler.NewRegistrationHandler(
		registrationFlow,
		sessionService,
		logger,
		5*time.Second,
	)
	if err != nil {
		t.Fatalf("create registration HTTP handler: %v", err)
	}

	sender := &registrationE2EOTPEmailSender{}
	worker, err := appauth.NewOTPDeliveryWorker(
		f.otpDeliveries,
		protector,
		sender,
		appauth.OTPDeliveryWorkerConfig{
			CodeTTL:       5 * time.Minute,
			LeaseDuration: 45 * time.Second,
			PollInterval:  time.Second,
			SendTimeout:   5 * time.Second,
			MaxAttempts:   3,
			RetryBase:     time.Second,
			RetryMax:      10 * time.Second,
		},
		logger,
	)
	if err != nil {
		t.Fatalf("create OTP delivery worker: %v", err)
	}

	gin.SetMode(gin.TestMode)
	engine := gin.New()
	registrationHandler.RegisterRoutes(engine)
	server := httptest.NewServer(engine)
	defer server.Close()

	postJSON := func(path string, body map[string]any) (int, map[string]any) {
		t.Helper()
		encoded, encodeErr := json.Marshal(body)
		if encodeErr != nil {
			t.Fatalf("encode %s request: %v", path, encodeErr)
		}
		request, requestErr := http.NewRequestWithContext(
			ctx,
			http.MethodPost,
			server.URL+path,
			bytes.NewReader(encoded),
		)
		if requestErr != nil {
			t.Fatalf("create %s request: %v", path, requestErr)
		}
		request.Header.Set("Content-Type", "application/json")
		response, requestErr := http.DefaultClient.Do(request)
		if requestErr != nil {
			t.Fatalf("send %s request: %v", path, requestErr)
		}
		defer response.Body.Close()

		var payload map[string]any
		if decodeErr := json.NewDecoder(response.Body).Decode(&payload); decodeErr != nil {
			t.Fatalf("decode %s response: %v", path, decodeErr)
		}
		return response.StatusCode, payload
	}

	status, response := postJSON("/v1/auth/registration/start", map[string]any{
		"email": email,
	})
	if status != http.StatusOK {
		t.Fatalf("start registration status = %d, response = %#v", status, response)
	}
	data, ok := response["data"].(map[string]any)
	if !ok || data["email_available"] != true {
		t.Fatalf("start registration data = %#v", response["data"])
	}
	challenge, ok := data["challenge"].(map[string]any)
	if !ok {
		t.Fatalf("registration start returned no challenge: %#v", data)
	}
	challengeID, _ := challenge["challenge_id"].(string)
	if challengeID == "" {
		t.Fatal("registration start returned an empty challenge ID")
	}
	f.challengeIDs = append(f.challengeIDs, challengeID)

	var queuedDeliveryCount int
	if err := f.pool.QueryRow(
		ctx,
		"SELECT count(*) FROM public.auth_email_otp_deliveries WHERE challenge_id = $1::uuid AND status = 'QUEUED'",
		challengeID,
	).Scan(&queuedDeliveryCount); err != nil {
		t.Fatalf("count queued registration deliveries: %v", err)
	}
	if queuedDeliveryCount != 1 {
		t.Fatalf("queued registration deliveries = %d, want 1", queuedDeliveryCount)
	}

	// Repeated resend taps while initial delivery is queued reuse the same job.
	for attempt := 0; attempt < 3; attempt++ {
		status, response = postJSON("/v1/auth/registration/resend", map[string]any{
			"email": email,
		})
		if status != http.StatusOK {
			t.Fatalf("resend while delivery pending: status=%d response=%#v", status, response)
		}
		data, _ := response["data"].(map[string]any)
		if data["delivery_pending"] != true {
			t.Fatalf("resend while queued should remain pending: %#v", data)
		}
	}
	if err := f.pool.QueryRow(
		ctx,
		"SELECT count(*) FROM public.auth_email_otp_deliveries WHERE challenge_id = $1::uuid",
		challengeID,
	).Scan(&queuedDeliveryCount); err != nil {
		t.Fatalf("count registration deliveries after repeated resend: %v", err)
	}
	if queuedDeliveryCount != 1 {
		t.Fatalf("repeated resend created %d delivery rows, want exactly 1", queuedDeliveryCount)
	}

	processed, err := worker.ProcessOne(ctx)
	if err != nil || !processed {
		t.Fatalf("process registration OTP delivery: processed=%t err=%v", processed, err)
	}
	code := sender.latestCode()
	if code == "" {
		t.Fatal("registration OTP worker did not send a code to the test sender")
	}

	// A resend during the post-delivery cooldown returns normal state (200).
	status, response = postJSON("/v1/auth/registration/resend", map[string]any{
		"email": email,
	})
	if status != http.StatusOK {
		t.Fatalf("resend during cooldown: status=%d response=%#v", status, response)
	}
	data, _ = response["data"].(map[string]any)
	if data["delivery_pending"] != false || data["countdown_started"] != true {
		t.Fatalf("delivered challenge should expose cooldown state: %#v", data)
	}
	status, response = postJSON("/v1/auth/registration/status", map[string]any{
		"email": email,
	})
	if status != http.StatusOK {
		t.Fatalf("read registration delivery status: status=%d response=%#v", status, response)
	}

	status, response = postJSON("/v1/auth/registration/verify", map[string]any{
		"email": email,
		"code":  code,
	})
	if status != http.StatusOK {
		t.Fatalf("verify registration OTP status = %d, response = %#v", status, response)
	}
	data, ok = response["data"].(map[string]any)
	if !ok {
		t.Fatalf("registration verify response data = %#v", response["data"])
	}
	registrationGrant, _ := data["registration_grant"].(string)
	if registrationGrant == "" {
		t.Fatal("registration verification did not return a grant")
	}

	status, response = postJSON("/v1/auth/registration/complete", map[string]any{
		"email":             email,
		"registration_grant": registrationGrant,
		"username":          username,
		"password":          plainPassword,
		"remember_me":       true,
	})
	if status != http.StatusCreated {
		t.Fatalf("complete registration status = %d, response = %#v", status, response)
	}
	data, ok = response["data"].(map[string]any)
	if !ok {
		t.Fatalf("registration complete response data = %#v", response["data"])
	}
	accessToken, _ := data["access_token"].(string)
	refreshToken, _ := data["refresh_token"].(string)
	tokenType, _ := data["token_type"].(string)
	expiresIn, _ := data["expires_in"].(float64)
	userResponse, _ := data["user"].(map[string]any)
	userID, _ := userResponse["id"].(string)
	returnedUsername, _ := userResponse["username"].(string)
	if accessToken == "" || refreshToken == "" || tokenType != "Bearer" ||
		int64(expiresIn) != int64((15*time.Minute).Seconds()) ||
		userID == "" || returnedUsername != username {
		t.Fatalf("unexpected registration session response: %#v", data)
	}
	f.userIDs = append(f.userIDs, userID)

	refreshHash, err := refreshTokens.Hash(refreshToken)
	if err != nil {
		t.Fatalf("hash returned refresh token: %v", err)
	}
	var (
		refreshLifetimeSeconds int64
		originalExpiresAt       time.Time
	)
	err = f.pool.QueryRow(
		ctx,
		"SELECT EXTRACT(EPOCH FROM (expires_at - created_at))::bigint, expires_at FROM public.refresh_sessions WHERE token_hash = $1",
		refreshHash,
	).Scan(&refreshLifetimeSeconds, &originalExpiresAt)
	if err != nil {
		t.Fatalf("read created refresh-session expiry: %v", err)
	}
	if refreshLifetimeSeconds != int64(rememberMeTTL.Seconds()) {
		t.Fatalf("refresh-session lifetime = %d seconds, want %d", refreshLifetimeSeconds, int64(rememberMeTTL.Seconds()))
	}

	rotatedTokens, err := sessionService.Refresh(ctx, refreshToken)
	if err != nil {
		t.Fatalf("rotate remembered refresh token: %v", err)
	}
	rotatedHash, err := refreshTokens.Hash(rotatedTokens.RefreshToken)
	if err != nil {
		t.Fatalf("hash rotated refresh token: %v", err)
	}
	var rotatedExpiresAt time.Time
	if err := f.pool.QueryRow(
		ctx,
		"SELECT expires_at FROM public.refresh_sessions WHERE token_hash = $1",
		rotatedHash,
	).Scan(&rotatedExpiresAt); err != nil {
		t.Fatalf("read rotated refresh-session expiry: %v", err)
	}
	if !rotatedExpiresAt.Equal(originalExpiresAt) {
		t.Fatalf("refresh rotation changed absolute expiry: got %s, want %s", rotatedExpiresAt, originalExpiresAt)
	}
	if rotatedTokens.ExpiresIn != int64((15*time.Minute).Seconds()) {
		t.Fatalf("rotated access-token TTL = %d, want 900 seconds", rotatedTokens.ExpiresIn)
	}

	loginService, err := appauth.NewLoginService(
		NewAuthRepository(f.pool),
		hasher,
		usernameValidator,
		passwordValidator,
		logger,
		nil,
	)
	if err != nil {
		t.Fatalf("create login service: %v", err)
	}
	if _, err := loginService.Authenticate(ctx, username, plainPassword); err != nil {
		t.Fatalf("authenticate newly registered account: %v", err)
	}

	status, response = postJSON("/v1/auth/registration/complete", map[string]any{
		"email":             email,
		"registration_grant": registrationGrant,
		"username":          newAuthPersistenceTestUsername(t),
		"password":          plainPassword,
		"remember_me":       false,
	})
	if status == http.StatusCreated {
		t.Fatalf("consumed registration grant unexpectedly created another account: %#v", response)
	}
}
