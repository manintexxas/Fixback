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
	"FB/internal/platform/sanitizer"
	recoverysecurity "FB/internal/platform/security/accountrecoverygrant"
	otpsecurity "FB/internal/platform/security/otp"
	"FB/internal/platform/security/password"
	authhandler "FB/internal/transport/http/handler"

	"github.com/gin-gonic/gin"
)

type recoveryE2EOTPEmailSender struct {
	mu    sync.Mutex
	codes []string
}

func (s *recoveryE2EOTPEmailSender) SendOTP(
	ctx context.Context,
	email string,
	purpose domainotp.Purpose,
	code string,
) error {
	if err := ctx.Err(); err != nil {
		return err
	}
	if email == "" || purpose != domainotp.PurposeAccountRecovery || len(code) != 6 {
		return errors.New("unexpected recovery OTP email payload")
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	s.codes = append(s.codes, code)
	return nil
}

func (s *recoveryE2EOTPEmailSender) latestCode() string {
	s.mu.Lock()
	defer s.mu.Unlock()
	if len(s.codes) == 0 {
		return ""
	}
	return s.codes[len(s.codes)-1]
}

// TestAccountRecoveryHTTPWorkerE2E exercises the real HTTP handlers,
// application services, PostgreSQL repositories, grant triggers, OTP worker,
// and login service. SMTP is replaced at the OTPEmailSender boundary so the
// test remains deterministic and does not require an external mail provider.
func TestAccountRecoveryHTTPWorkerE2E(t *testing.T) {
	f := newAuthPersistenceIntegrationFixture(t)
	ctx := f.ctx

	email := newAuthPersistenceIntegrationEmail(t)
	oldUsername := newAuthPersistenceTestUsername(t)
	hasher := password.NewArgon2id()
	oldPassword := "ExistingPassword123!"
	oldPasswordHash, err := hasher.Hash(oldPassword)
	if err != nil {
		t.Fatalf("hash existing password: %v", err)
	}

	// Password must be part of the initial registration insert. Migration
	// 000014 intentionally rejects password changes outside a recovery grant.
	registrationGrant, _, verifiedAt := f.createRegistrationGrant(
		t,
		email,
		authPersistenceTestGrantValidity,
	)
	registeredUser, err := f.registrations.CreateWithGrant(
		ctx,
		appauth.CreateRegisteredAccountCommand{
			Username:        oldUsername,
			Email:           email,
			PasswordHash:    oldPasswordHash,
			EmailVerifiedAt: verifiedAt,
			Grant: appauth.RegistrationGrantAuthorization{
				GrantID:   registrationGrant.ID,
				Email:     registrationGrant.Email,
				Digest:    append([]byte(nil), registrationGrant.Digest...),
				ExpiresAt: registrationGrant.ExpiresAt,
			},
		},
	)
	if err != nil {
		t.Fatalf("create registered recovery E2E account: %v", err)
	}
	userID := registeredUser.ID
	f.userIDs = append(f.userIDs, userID)

	usernameValidator, err := sanitizer.NewUsernameValidator()
	if err != nil {
		t.Fatalf("create username validator: %v", err)
	}
	passwordValidator, err := sanitizer.NewPasswordValidator()
	if err != nil {
		t.Fatalf("create password validator: %v", err)
	}

	logger := slog.New(slog.NewTextHandler(io.Discard, nil))
	otpHMACKey := []byte("otp-hmac-test-key-0123456789abcdef")
	deliveryKey := []byte("aes-delivery-test-key-0123456789")
	grantHMACKey := []byte("recovery-grant-test-key-0123456789")

	otpCodes, err := otpsecurity.NewHMACCodeManager(otpHMACKey)
	if err != nil {
		t.Fatalf("create OTP HMAC manager: %v", err)
	}
	protector, err := otpsecurity.NewAESGCMCodeProtector(
		map[string][]byte{"e2e-key-v1": deliveryKey},
		"e2e-key-v1",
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
	grantTokens, err := recoverysecurity.NewHMACTokenManager(grantHMACKey)
	if err != nil {
		t.Fatalf("create recovery grant token manager: %v", err)
	}
	grantService, err := appauth.NewAccountRecoveryGrantService(
		f.recoveryGrants,
		grantTokens,
		appauth.AccountRecoveryGrantConfig{TTL: 10 * time.Minute},
		logger,
	)
	if err != nil {
		t.Fatalf("create recovery grant service: %v", err)
	}
	recoveryService, err := appauth.NewRecoveryAccountService(
		NewRecoveryAccountRepository(f.pool),
		otpService,
		grantService,
		usernameValidator,
		passwordValidator,
		hasher,
		logger,
	)
	if err != nil {
		t.Fatalf("create recovery account service: %v", err)
	}
	recoveryHandler, err := authhandler.NewRecoveryHandler(
		recoveryService,
		logger,
		5*time.Second,
	)
	if err != nil {
		t.Fatalf("create recovery HTTP handler: %v", err)
	}

	sender := &recoveryE2EOTPEmailSender{}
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
	recoveryHandler.RegisterRoutes(engine)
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

	// Start the first recovery flow and deliver the OTP through the real
	// database outbox worker.
	status, response := postJSON("/v1/auth/recovery/start", map[string]any{
		"email": email,
	})
	if status != http.StatusOK {
		t.Fatalf("start recovery status = %d, response = %#v", status, response)
	}
	data, ok := response["data"].(map[string]any)
	if !ok || data["account_found"] != true {
		t.Fatalf("start recovery data = %#v, account_found must be true", response["data"])
	}
	firstChallenge, ok := data["challenge"].(map[string]any)
	if !ok {
		t.Fatalf("start response has no challenge state: %#v", data)
	}
	firstChallengeID, _ := firstChallenge["challenge_id"].(string)
	if firstChallengeID == "" {
		t.Fatal("start response has an empty challenge ID")
	}

	// Repeated resend taps while initial delivery is queued reuse the same job.
	for attempt := 0; attempt < 3; attempt++ {
		status, response = postJSON("/v1/auth/recovery/resend", map[string]any{
			"email": email,
		})
		if status != http.StatusOK {
			t.Fatalf("recovery resend while pending: status=%d response=%#v", status, response)
		}
		data, _ = response["data"].(map[string]any)
		if data["delivery_pending"] != true {
			t.Fatalf("recovery delivery should still be pending: %#v", data)
		}
	}
	var initialDeliveryRows int
	if err := f.pool.QueryRow(
		ctx,
		"SELECT count(*) FROM public.auth_email_otp_deliveries WHERE challenge_id = $1::uuid",
		firstChallengeID,
	).Scan(&initialDeliveryRows); err != nil {
		t.Fatalf("count initial recovery deliveries: %v", err)
	}
	if initialDeliveryRows != 1 {
		t.Fatalf("repeated recovery resend created %d delivery rows, want 1", initialDeliveryRows)
	}

	processed, err := worker.ProcessOne(ctx)
	if err != nil || !processed {
		t.Fatalf("process initial OTP delivery: processed=%t err=%v", processed, err)
	}
	firstCode := sender.latestCode()
	if firstCode == "" {
		t.Fatal("worker did not deliver the first OTP to the test sender")
	}

	// A resend during cooldown returns normal state, not a rate-limit response.
	status, response = postJSON("/v1/auth/recovery/resend", map[string]any{
		"email": email,
	})
	if status != http.StatusOK {
		t.Fatalf("recovery resend during cooldown: status=%d response=%#v", status, response)
	}
	data, _ = response["data"].(map[string]any)
	if data["delivery_pending"] != false || data["countdown_started"] != true {
		t.Fatalf("recovery cooldown state = %#v", data)
	}
	status, response = postJSON("/v1/auth/recovery/status", map[string]any{
		"email": email,
	})
	if status != http.StatusOK {
		t.Fatalf("read recovery delivery status: status=%d response=%#v", status, response)
	}

	// Simulate a process interruption after OTP verification but before grant
	// issuance. Re-entering recovery must supersede that verified challenge and
	// deliver a fresh OTP, never reconstruct a grant from the email alone.
	if _, err := otpService.Verify(
		ctx,
		firstChallengeID,
		domainotp.PurposeAccountRecovery,
		firstCode,
	); err != nil {
		t.Fatalf("verify first OTP before simulated interruption: %v", err)
	}

	status, response = postJSON("/v1/auth/recovery/start", map[string]any{
		"email": email,
	})
	if status != http.StatusOK {
		t.Fatalf("restart recovery status = %d, response = %#v", status, response)
	}
	data, ok = response["data"].(map[string]any)
	if !ok {
		t.Fatalf("restart recovery response data = %#v", response["data"])
	}
	secondChallenge, ok := data["challenge"].(map[string]any)
	if !ok {
		t.Fatalf("restart response has no challenge state: %#v", data)
	}
	secondChallengeID, _ := secondChallenge["challenge_id"].(string)
	if secondChallengeID == "" || secondChallengeID == firstChallengeID {
		t.Fatalf("restart challenge ID = %q, want a new challenge distinct from %q", secondChallengeID, firstChallengeID)
	}
	oldChallenge, err := f.otpChallenges.FindByID(ctx, firstChallengeID)
	if err != nil {
		t.Fatalf("load superseded first challenge: %v", err)
	}
	if oldChallenge.Status != domainotp.StatusSuperseded {
		t.Fatalf("first challenge status = %q, want SUPERSEDED", oldChallenge.Status)
	}

	processed, err = worker.ProcessOne(ctx)
	if err != nil || !processed {
		t.Fatalf("process replacement OTP delivery: processed=%t err=%v", processed, err)
	}
	secondCode := sender.latestCode()
	if secondCode == "" || secondCode == firstCode {
		t.Fatalf("replacement OTP = %q, want a fresh non-empty code", secondCode)
	}

	status, response = postJSON("/v1/auth/recovery/verify", map[string]any{
		"email": email,
		"code":  secondCode,
	})
	if status != http.StatusOK {
		t.Fatalf("verify recovery OTP status = %d, response = %#v", status, response)
	}
	data, ok = response["data"].(map[string]any)
	if !ok {
		t.Fatalf("verify response data = %#v", response["data"])
	}
	recoveryGrant, _ := data["recovery_grant"].(string)
	if recoveryGrant == "" {
		t.Fatal("verification response did not include a recovery grant")
	}

	// A second verification attempt after the grant has been issued must not
	// retrieve or reconstruct the grant merely by knowing the account email.
	status, response = postJSON("/v1/auth/recovery/verify", map[string]any{
		"email": email,
		"code":  "000000",
	})
	if status == http.StatusOK {
		t.Fatalf("re-verifying a consumed challenge unexpectedly returned success: %#v", response)
	}

	status, response = postJSON("/v1/auth/recovery/current-username", map[string]any{
		"recovery_grant": recoveryGrant,
	})
	if status != http.StatusOK {
		t.Fatalf("load current username status = %d, response = %#v", status, response)
	}
	data, ok = response["data"].(map[string]any)
	if !ok || data["username"] != oldUsername {
		t.Fatalf("current username response = %#v, want %q", response["data"], oldUsername)
	}
	if data["username_change_restricted"] != false {
		t.Fatalf("new account should not be under username cooldown: %#v", data)
	}
	if _, ok := data["server_now"].(string); !ok {
		t.Fatalf("current username response omitted backend server time: %#v", data)
	}

	// Keep one active refresh session so the test proves password recovery
	// revokes sessions as part of the credential-update transaction.
	sessionID := newAuthPersistenceTestUUID(t)
	familyID := newAuthPersistenceTestUUID(t)
	if _, err := f.pool.Exec(
		ctx,
		"INSERT INTO public.refresh_sessions (id, user_id, family_id, generation, token_hash) VALUES ($1::uuid, $2::uuid, $3::uuid, 0, $4)",
		sessionID,
		userID,
		familyID,
		authPersistenceTestDigest("recovery-e2e-session:"+sessionID),
	); err != nil {
		t.Fatalf("create active refresh session: %v", err)
	}

	newUsername := newAuthPersistenceTestUsername(t)
	newPassword := "FreshRecovery123!"
	status, response = postJSON("/v1/auth/recovery/credentials", map[string]any{
		"recovery_grant": recoveryGrant,
		"new_username":  newUsername,
		"new_password":  newPassword,
	})
	if status != http.StatusOK {
		t.Fatalf("update recovery credentials status = %d, response = %#v", status, response)
	}

	var sessionRevoked bool
	if err := f.pool.QueryRow(
		ctx,
		"SELECT revoked_at IS NOT NULL AND revocation_reason = 'SECURITY' FROM public.refresh_sessions WHERE id = $1::uuid",
		sessionID,
	).Scan(&sessionRevoked); err != nil {
		t.Fatalf("read recovered account session state: %v", err)
	}
	if !sessionRevoked {
		t.Fatal("password recovery did not revoke the active refresh session")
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
		t.Fatalf("create login service for post-recovery verification: %v", err)
	}
	if _, err := loginService.Authenticate(ctx, newUsername, newPassword); err != nil {
		t.Fatalf("login with recovered credentials: %v", err)
	}
	if _, err := loginService.Authenticate(ctx, oldUsername, oldPassword); !errors.Is(err, appauth.ErrInvalidCredentials) {
		t.Fatalf("login with old credentials error = %v, want ErrInvalidCredentials", err)
	}
}
