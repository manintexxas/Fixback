package internaltest

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"sync"
	"testing"
	"time"

	"FB/internal/application/auth"
	"FB/internal/domain/identity"
	authpostgres "FB/internal/infrastructure/persistence/postgres"
	"FB/internal/platform/observability"
	"FB/internal/platform/sanitizer"
	"FB/internal/platform/security/password"
)

func newBatch2TestHarness(t *testing.T) *batch2LoginHarness {
	t.Helper()

	h, err := newBatch2LoginHarness()
	if err != nil {
		t.Fatalf("create login harness: %v", err)
	}
	return h
}

func assertBatch2LoginResult(t *testing.T, err, want error) {
	t.Helper()

	if !errors.Is(err, want) {
		t.Fatalf("error = %v, want errors.Is(_, %v)", err, want)
	}
}

func assertBatch2Metric(
	t *testing.T,
	h *batch2LoginHarness,
	wantOutcome string,
	wantReason string,
) {
	t.Helper()

	calls := h.metrics.snapshot()
	if len(calls) != 1 {
		t.Fatalf("metric calls = %d, want 1", len(calls))
	}
	if calls[0].outcome != wantOutcome {
		t.Errorf("metric outcome = %q, want %q", calls[0].outcome, wantOutcome)
	}
	if calls[0].reason != wantReason {
		t.Errorf("metric reason = %q, want %q", calls[0].reason, wantReason)
	}

	if calls[0].total < 0 ||
		calls[0].normalization < 0 ||
		calls[0].validation < 0 ||
		calls[0].repository < 0 ||
		calls[0].password < 0 {
		t.Errorf("metric contains a negative duration: %+v", calls[0])
	}
}

func TestBatch2LoginServiceRejectsMissingDependencies(t *testing.T) {
	passwords := newBatch2PasswordManagerMock()
	usernames := newBatch2UsernamePolicyMock()
	users := newBatch2UserRepositoryMock(identity.User{}, nil)

	tests := []struct {
		name      string
		users     auth.UserRepository
		passwords auth.PasswordManager
		usernames auth.UsernamePolicy
	}{
		{
			name:      "missing user repository",
			users:     nil,
			passwords: passwords,
			usernames: usernames,
		},
		{
			name:      "missing password manager",
			users:     users,
			passwords: nil,
			usernames: usernames,
		},
		{
			name:      "missing username policy",
			users:     users,
			passwords: passwords,
			usernames: nil,
		},
	}

	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			_, err := auth.NewLoginService(
				tc.users,
				tc.passwords,
				tc.usernames,
				nil,
				nil,
			)
			if err == nil {
				t.Fatal("NewLoginService() error = nil, want dependency error")
			}
		})
	}
}

func TestBatch2LoginServiceRejectsDummyHashInitializationFailure(t *testing.T) {
	passwords := newBatch2PasswordManagerMock()
	passwords.hashErr = errors.New("test hash initialization failure")

	_, err := auth.NewLoginService(
		newBatch2UserRepositoryMock(identity.User{}, nil),
		passwords,
		newBatch2UsernamePolicyMock(),
		nil,
		nil,
	)
	if err == nil {
		t.Fatal("NewLoginService() error = nil, want dummy hash initialization error")
	}

	hashCalls, _ := passwords.snapshot()
	if hashCalls != 1 {
		t.Fatalf("dummy hash calls = %d, want 1", hashCalls)
	}
}

func TestBatch2LoginSuccess(t *testing.T) {
	h := newBatch2TestHarness(t)

	got, err := h.service.Authenticate(
		context.Background(),
		"OriginalCaseUser",
		"correct-password",
	)
	if err != nil {
		t.Fatalf("Authenticate() error = %v", err)
	}
	if got.ID != "batch-2-user-id" ||
		got.Username != "originalcaseuser" {
		t.Fatalf("Authenticate() user = %+v, unexpected identity", got)
	}

	calls, usernames := h.users.snapshot()
	if calls != 1 ||
		len(usernames) != 1 ||
		usernames[0] != "originalcaseuser" {
		t.Fatalf(
			"repository calls = %d, usernames = %#v",
			calls,
			usernames,
		)
	}

	hashCalls, verifyCalls := h.passwords.snapshot()
	if hashCalls != 1 {
		t.Fatalf("dummy hash initialization calls = %d, want 1", hashCalls)
	}
	if len(verifyCalls) != 1 {
		t.Fatalf("password verify calls = %d, want 1", len(verifyCalls))
	}
	if verifyCalls[0].encoded != "batch-2-stored-password-hash" ||
		verifyCalls[0].plain != "correct-password" {
		t.Fatalf("password verify call = %+v, unexpected arguments", verifyCalls[0])
	}

	assertBatch2Metric(t, h, "success", "LOGIN_SUCCESS")
}

func TestBatch2LoginPasswordMismatchUsesGenericCredentialError(t *testing.T) {
	h := newBatch2TestHarness(t)
	h.passwords.verifyFn = func(encoded, plain string) (bool, error) {
		return false, nil
	}

	_, err := h.service.Authenticate(
		context.Background(),
		"OriginalCaseUser",
		"wrong-password",
	)
	assertBatch2LoginResult(t, err, auth.ErrInvalidCredentials)

	_, verifyCalls := h.passwords.snapshot()
	if len(verifyCalls) != 1 ||
		verifyCalls[0].encoded != "batch-2-stored-password-hash" {
		t.Fatalf(
			"password verify calls = %+v, want stored hash verification",
			verifyCalls,
		)
	}

	assertBatch2Metric(t, h, "rejected", "PASSWORD_MISMATCH")
}

func TestBatch2LoginUnknownUsernameUsesDummyPasswordVerification(t *testing.T) {
	h := newBatch2TestHarness(t)
	h.users.err = identity.ErrUserNotFound

	_, err := h.service.Authenticate(
		context.Background(),
		"UnknownUser",
		"submitted-password",
	)
	assertBatch2LoginResult(t, err, auth.ErrInvalidCredentials)

	_, verifyCalls := h.passwords.snapshot()
	if len(verifyCalls) != 1 {
		t.Fatalf("password verify calls = %d, want 1 dummy verification", len(verifyCalls))
	}
	if verifyCalls[0].encoded != "batch-2-dummy-hash" ||
		verifyCalls[0].plain != "submitted-password" {
		t.Fatalf("dummy verify call = %+v", verifyCalls[0])
	}

	assertBatch2Metric(t, h, "rejected", "USER_NOT_FOUND")
}

func TestBatch2LoginInvalidUsernameUsesDummyPasswordVerification(t *testing.T) {
	h := newBatch2TestHarness(t)
	h.usernames.valid = false
	h.usernames.violations = 2

	_, err := h.service.Authenticate(
		context.Background(),
		"invalid username",
		"submitted-password",
	)
	assertBatch2LoginResult(t, err, auth.ErrInvalidCredentials)

	repositoryCalls, _ := h.users.snapshot()
	if repositoryCalls != 0 {
		t.Fatalf("repository calls = %d, want 0 for invalid username", repositoryCalls)
	}

	_, verifyCalls := h.passwords.snapshot()
	if len(verifyCalls) != 1 ||
		verifyCalls[0].encoded != "batch-2-dummy-hash" {
		t.Fatalf(
			"password verify calls = %+v, want dummy hash verification",
			verifyCalls,
		)
	}

	assertBatch2Metric(t, h, "rejected", "USERNAME_INVALID")
}

func TestBatch2LoginInactiveAccountUsesGenericCredentialError(t *testing.T) {
	h := newBatch2TestHarness(t)
	h.users.user.Status = identity.AccountStatusSuspended

	_, err := h.service.Authenticate(
		context.Background(),
		"OriginalCaseUser",
		"correct-password",
	)
	assertBatch2LoginResult(t, err, auth.ErrInvalidCredentials)

	_, verifyCalls := h.passwords.snapshot()
	if len(verifyCalls) != 1 {
		t.Fatalf(
			"password verify calls = %d, want 1 before account-status rejection",
			len(verifyCalls),
		)
	}

	assertBatch2Metric(t, h, "rejected", "ACCOUNT_NOT_ACTIVE")
}

func TestBatch2LoginEmptyPasswordRejectedBeforeLookup(t *testing.T) {
	h := newBatch2TestHarness(t)

	_, err := h.service.Authenticate(
		context.Background(),
		"OriginalCaseUser",
		"",
	)
	assertBatch2LoginResult(t, err, auth.ErrInvalidCredentials)

	validationCalls, _ := h.usernames.snapshot()
	repositoryCalls, _ := h.users.snapshot()
	_, verifyCalls := h.passwords.snapshot()

	if validationCalls != 0 ||
		repositoryCalls != 0 ||
		len(verifyCalls) != 0 {
		t.Fatalf(
			"empty password should stop early: validation=%d repository=%d verify=%d",
			validationCalls,
			repositoryCalls,
			len(verifyCalls),
		)
	}

	assertBatch2Metric(t, h, "rejected", "PASSWORD_INPUT_INVALID")
}

func TestBatch2LoginUsernameValidatorFailureIsUnavailable(t *testing.T) {
	h := newBatch2TestHarness(t)
	h.usernames.err = errors.New("validator engine unavailable")

	_, err := h.service.Authenticate(
		context.Background(),
		"OriginalCaseUser",
		"submitted-password",
	)
	assertBatch2LoginResult(t, err, auth.ErrLoginUnavailable)

	repositoryCalls, _ := h.users.snapshot()
	_, verifyCalls := h.passwords.snapshot()

	if repositoryCalls != 0 || len(verifyCalls) != 0 {
		t.Fatalf(
			"validator failure continued: repository=%d verify=%d",
			repositoryCalls,
			len(verifyCalls),
		)
	}

	assertBatch2Metric(t, h, "internal_error", "USERNAME_VALIDATOR_ERROR")
}

func TestBatch2LoginRepositoryFailureIsUnavailable(t *testing.T) {
	h := newBatch2TestHarness(t)
	h.users.err = errors.New("database connection detail must remain internal")

	_, err := h.service.Authenticate(
		context.Background(),
		"OriginalCaseUser",
		"submitted-password",
	)
	assertBatch2LoginResult(t, err, auth.ErrLoginUnavailable)

	_, verifyCalls := h.passwords.snapshot()
	if len(verifyCalls) != 0 {
		t.Fatalf(
			"password verify calls = %d, want 0 after repository failure",
			len(verifyCalls),
		)
	}

	assertBatch2Metric(t, h, "internal_error", "REPOSITORY_ERROR")
}

func TestBatch2LoginInvalidStoredPasswordHashIsUnavailable(t *testing.T) {
	h := newBatch2TestHarness(t)
	h.passwords.verifyFn = func(string, string) (bool, error) {
		return false, password.ErrInvalidHash
	}

	_, err := h.service.Authenticate(
		context.Background(),
		"OriginalCaseUser",
		"submitted-password",
	)
	assertBatch2LoginResult(t, err, auth.ErrLoginUnavailable)
	assertBatch2Metric(t, h, "internal_error", "PASSWORD_HASH_INVALID")
}

func TestBatch2LoginDummyVerificationFailureIsUnavailable(t *testing.T) {
	h := newBatch2TestHarness(t)
	h.users.err = identity.ErrUserNotFound
	h.passwords.verifyFn = func(string, string) (bool, error) {
		return false, password.ErrInvalidHash
	}

	_, err := h.service.Authenticate(
		context.Background(),
		"UnknownUser",
		"submitted-password",
	)
	assertBatch2LoginResult(t, err, auth.ErrLoginUnavailable)
	assertBatch2Metric(t, h, "internal_error", "DUMMY_VERIFICATION_ERROR")
}

func TestBatch2LoginHonorsCanceledContext(t *testing.T) {
	h := newBatch2TestHarness(t)

	ctx, cancel := context.WithCancel(context.Background())
	cancel()

	_, err := h.service.Authenticate(
		ctx,
		"OriginalCaseUser",
		"submitted-password",
	)
	assertBatch2LoginResult(t, err, auth.ErrLoginUnavailable)

	repositoryCalls, _ := h.users.snapshot()
	if repositoryCalls != 1 {
		t.Fatalf("repository calls = %d, want 1", repositoryCalls)
	}

	_, verifyCalls := h.passwords.snapshot()
	if len(verifyCalls) != 0 {
		t.Fatalf(
			"password verify calls = %d, want 0 after canceled repository request",
			len(verifyCalls),
		)
	}

	assertBatch2Metric(t, h, "internal_error", "REPOSITORY_ERROR")
}

func TestBatch2LoginLogsDoNotContainCredentialsOrPasswordHash(t *testing.T) {
	h := newBatch2TestHarness(t)
	h.users.user.ID = "internal-user-id"
	h.users.user.Username = "private-username-value"
	h.users.user.PasswordHash = "private-password-hash-value"

	_, err := h.service.Authenticate(
		context.Background(),
		"private-username-value",
		"private-password-value",
	)
	if err != nil {
		t.Fatalf("Authenticate() error = %v", err)
	}

	logOutput := h.logBuffer.String()

	for _, secret := range []string{
		"private-username-value",
		"private-password-value",
		"private-password-hash-value",
	} {
		if strings.Contains(logOutput, secret) {
			t.Errorf("log contains sensitive value %q: %s", secret, logOutput)
		}
	}

	if !strings.Contains(logOutput, "LOGIN_SUCCESS") {
		t.Errorf("log missing stable reason code: %s", logOutput)
	}
	if !strings.Contains(logOutput, "internal-user-id") {
		t.Errorf("successful log missing user ID correlation: %s", logOutput)
	}
}

func TestBatch2UsernameValidatorUsesUsernameProfile(t *testing.T) {
	validator, err := sanitizer.NewUsernameValidator()
	if err != nil {
		t.Fatalf("NewUsernameValidator() error = %v", err)
	}

	tests := []struct {
		name  string
		input string
		valid bool
	}{
		{name: "letters and numbers", input: "Fixback2026", valid: true},
		{name: "symbol characters", input: "Fixback_User-01", valid: true},
		{name: "whitespace is not enabled", input: "Fixback User", valid: false},
		{name: "empty username", input: "", valid: false},
		{
			name:  "username exceeds configured profile length",
			input: strings.Repeat("a", 65),
			valid: false,
		},
	}

	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			valid, violations, err := validator.ValidateUsername(tc.input)
			if err != nil {
				t.Fatalf("ValidateUsername() error = %v", err)
			}
			if valid != tc.valid {
				t.Fatalf(
					"ValidateUsername() valid = %t, want %t (violations=%d)",
					valid,
					tc.valid,
					violations,
				)
			}
			if !valid && violations == 0 {
				t.Fatal("invalid username returned zero violations")
			}
		})
	}
}

func TestBatch2AuthRepositoryRejectsNilPool(t *testing.T) {
	var nilRepository *authpostgres.AuthRepository
	if _, err := nilRepository.FindByUsername(context.Background(), "User"); err == nil {
		t.Fatal("nil repository returned no error")
	}

	repository := authpostgres.NewAuthRepository(nil)
	if _, err := repository.FindByUsername(context.Background(), "User"); err == nil {
		t.Fatal("repository with nil pool returned no error")
	}
}

func TestBatch2Argon2idHashAndVerify(t *testing.T) {
	manager := password.NewArgon2id()

	encoded, err := manager.Hash("correct horse battery staple")
	if err != nil {
		t.Fatalf("Hash() error = %v", err)
	}
	if !strings.HasPrefix(encoded, "$argon2id$v=19$m=19456,t=2,p=1$") {
		t.Fatalf("hash does not use the configured Argon2id PHC format: %q", encoded)
	}

	matched, err := manager.Verify(encoded, "correct horse battery staple")
	if err != nil {
		t.Fatalf("Verify(correct password) error = %v", err)
	}
	if !matched {
		t.Fatal("Verify(correct password) = false, want true")
	}

	matched, err = manager.Verify(encoded, "incorrect password")
	if err != nil {
		t.Fatalf("Verify(incorrect password) error = %v", err)
	}
	if matched {
		t.Fatal("Verify(incorrect password) = true, want false")
	}

	secondHash, err := manager.Hash("correct horse battery staple")
	if err != nil {
		t.Fatalf("second Hash() error = %v", err)
	}
	if encoded == secondHash {
		t.Fatal("same password produced identical hashes; salt should be random")
	}
}

func TestBatch2Argon2idRejectsInvalidHashInputs(t *testing.T) {
	manager := password.NewArgon2id()

	tests := []struct {
		name  string
		hash  string
		plain string
	}{
		{name: "empty encoded hash", hash: "", plain: "password"},
		{
			name:  "wrong algorithm",
			hash:  "$scrypt$v=19$m=19456,t=2,p=1$YWJjZGVmZ2hpamtsbW5vcA$YWJjZGVmZ2hpamtsbW5vcHFyc3R1dnd4eXowMTIzNDU",
			plain: "password",
		},
		{
			name:  "wrong version",
			hash:  "$argon2id$v=18$m=19456,t=2,p=1$YWJjZGVmZ2hpamtsbW5vcA$YWJjZGVmZ2hpamtsbW5vcHFyc3R1dnd4eXowMTIzNDU",
			plain: "password",
		},
		{name: "invalid base64", hash: "$argon2id$v=19$m=19456,t=2,p=1$%%%$%%%", plain: "password"},
		{
			name:  "memory exceeds maximum",
			hash:  "$argon2id$v=19$m=999999,t=2,p=1$YWJjZGVmZ2hpamtsbW5vcA$YWJjZGVmZ2hpamtsbW5vcHFyc3R1dnd4eXowMTIzNDU",
			plain: "password",
		},
		{
			name:  "iterations exceed maximum",
			hash:  "$argon2id$v=19$m=19456,t=11,p=1$YWJjZGVmZ2hpamtsbW5vcA$YWJjZGVmZ2hpamtsbW5vcHFyc3R1dnd4eXowMTIzNDU",
			plain: "password",
		},
		{
			name:  "parallelism exceeds maximum",
			hash:  "$argon2id$v=19$m=19456,t=2,p=9$YWJjZGVmZ2hpamtsbW5vcA$YWJjZGVmZ2hpamtsbW5vcHFyc3R1dnd4eXowMTIzNDU",
			plain: "password",
		},
		{
			name:  "memory too small for parallelism",
			hash:  "$argon2id$v=19$m=8,t=1,p=2$YWJjZGVmZ2hpamtsbW5vcA$YWJjZGVmZ2hpamtsbW5vcHFyc3R1dnd4eXowMTIzNDU",
			plain: "password",
		},
		{
			name:  "duplicate parameter",
			hash:  "$argon2id$v=19$m=19456,m=19456,t=2,p=1$YWJjZGVmZ2hpamtsbW5vcA$YWJjZGVmZ2hpamtsbW5vcHFyc3R1dnd4eXowMTIzNDU",
			plain: "password",
		},
		{
			name:  "unknown parameter",
			hash:  "$argon2id$v=19$m=19456,t=2,p=1,x=1$YWJjZGVmZ2hpamtsbW5vcA$YWJjZGVmZ2hpamtsbW5vcHFyc3R1dnd4eXowMTIzNDU",
			plain: "password",
		},
		{
			name:  "salt too short",
			hash:  "$argon2id$v=19$m=19456,t=2,p=1$YQ$YWJjZGVmZ2hpamtsbW5vcHFyc3R1dnd4eXowMTIzNDU",
			plain: "password",
		},
		{
			name:  "key too short",
			hash:  "$argon2id$v=19$m=19456,t=2,p=1$YWJjZGVmZ2hpamtsbW5vcA$YWJjZGVmZ2hpamts",
			plain: "password",
		},
	}

	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			_, err := manager.Verify(tc.hash, tc.plain)
			if !errors.Is(err, password.ErrInvalidHash) {
				t.Fatalf("Verify() error = %v, want ErrInvalidHash", err)
			}
		})
	}
}

func TestBatch2Argon2idPasswordLimits(t *testing.T) {
	manager := password.NewArgon2id()

	if _, err := manager.Hash(""); !errors.Is(err, password.ErrEmptyPassword) {
		t.Fatalf("Hash(empty) error = %v, want ErrEmptyPassword", err)
	}

	tooLong := strings.Repeat("a", 1025)
	if _, err := manager.Hash(tooLong); !errors.Is(err, password.ErrPasswordTooLong) {
		t.Fatalf("Hash(too long) error = %v, want ErrPasswordTooLong", err)
	}

	matched, err := manager.Verify("not-a-valid-hash", "")
	if err != nil || matched {
		t.Fatalf("Verify(empty password) = (%t, %v), want (false, nil)", matched, err)
	}

	matched, err = manager.Verify("not-a-valid-hash", tooLong)
	if err != nil || matched {
		t.Fatalf("Verify(too long password) = (%t, %v), want (false, nil)", matched, err)
	}
}

func TestBatch2AuthMetricsRecordsCountersAndDurations(t *testing.T) {
	metrics := observability.NewAuthMetrics()

	metrics.RecordLogin(
		"success",
		"LOGIN_SUCCESS",
		10*time.Millisecond,
		time.Millisecond,
		2*time.Millisecond,
		3*time.Millisecond,
	)
	metrics.RecordLogin(
		"rejected",
		"USERNAME_INVALID",
		20*time.Millisecond,
		2*time.Millisecond,
		0,
		time.Millisecond,
	)
	metrics.RecordLogin(
		"rejected",
		"USER_NOT_FOUND",
		30*time.Millisecond,
		2*time.Millisecond,
		5*time.Millisecond,
		10*time.Millisecond,
	)
	metrics.RecordLogin(
		"rejected",
		"PASSWORD_MISMATCH",
		40*time.Millisecond,
		time.Millisecond,
		3*time.Millisecond,
		20*time.Millisecond,
	)
	metrics.RecordLogin(
		"rejected",
		"ACCOUNT_NOT_ACTIVE",
		50*time.Millisecond,
		time.Millisecond,
		3*time.Millisecond,
		30*time.Millisecond,
	)
	metrics.RecordLogin(
		"unexpected",
		"UNMAPPED_REASON",
		60*time.Millisecond,
		0,
		0,
		0,
	)

	got := metrics.Snapshot()
	if got.Attempts != 6 ||
		got.Succeeded != 1 ||
		got.Rejected != 4 ||
		got.InternalErrors != 1 {
		t.Fatalf("outcome counters = %+v, unexpected values", got)
	}

	if got.InvalidUsername != 1 ||
		got.UserNotFound != 1 ||
		got.PasswordMismatch != 1 ||
		got.InactiveAccount != 1 {
		t.Fatalf("reason counters = %+v, unexpected values", got)
	}
	if got.TotalDuration.Count != 6 {
		t.Fatalf("total duration count = %d, want 6", got.TotalDuration.Count)
	}
	if got.TotalDuration.SumNS != uint64(210*time.Millisecond) {
		t.Fatalf(
			"total duration sum = %d ns, want %d ns",
			got.TotalDuration.SumNS,
			210*time.Millisecond,
		)
	}
}

func TestBatch2AuthMetricsInfinityBucketCountsEachObservationOnce(t *testing.T) {
	metrics := observability.NewAuthMetrics()
	metrics.RecordLogin(
		"success",
		"LOGIN_SUCCESS",
		10*time.Millisecond,
		0,
		0,
		0,
	)

	got := metrics.Snapshot().TotalDuration
	if got.Buckets[9] != 1 {
		t.Fatalf(
			"+Inf bucket = %d, want 1 for one observation; all buckets = %v",
			got.Buckets[9],
			got.Buckets,
		)
	}
}

func TestBatch2AuthMetricsConcurrentRecording(t *testing.T) {
	metrics := observability.NewAuthMetrics()

	const workers = 16
	const recordsPerWorker = 100

	var wg sync.WaitGroup
	wg.Add(workers)

	for worker := 0; worker < workers; worker++ {
		go func() {
			defer wg.Done()

			for i := 0; i < recordsPerWorker; i++ {
				metrics.RecordLogin(
					"success",
					"LOGIN_SUCCESS",
					10*time.Millisecond,
					2*time.Millisecond,
					3*time.Millisecond,
					4*time.Millisecond,
				)
			}
		}()
	}

	wg.Wait()

	got := metrics.Snapshot()
	want := uint64(workers * recordsPerWorker)

	if got.Attempts != want ||
		got.Succeeded != want ||
		got.TotalDuration.Count != want {
		t.Fatalf(
			"concurrent metrics snapshot = %+v, want %d successful attempts",
			got,
			want,
		)
	}
}

func TestBatch2LoginErrorMessagesRemainGeneric(t *testing.T) {
	tests := []struct {
		name string
		err  error
	}{
		{name: "invalid credentials", err: auth.ErrInvalidCredentials},
		{name: "service unavailable", err: auth.ErrLoginUnavailable},
	}

	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			if strings.Contains(strings.ToLower(tc.err.Error()), "not found") ||
				strings.Contains(strings.ToLower(tc.err.Error()), "suspended") ||
				strings.Contains(strings.ToLower(tc.err.Error()), "disabled") {
				t.Fatalf("public error reveals account state: %v", tc.err)
			}
		})
	}
}

func TestBatch2LoginMetricsRemainSingleRecordPerAttempt(t *testing.T) {
	h := newBatch2TestHarness(t)

	_, firstErr := h.service.Authenticate(
		context.Background(),
		"OriginalCaseUser",
		"password-one",
	)
	_, secondErr := h.service.Authenticate(
		context.Background(),
		"OriginalCaseUser",
		"password-two",
	)

	if firstErr != nil || secondErr != nil {
		t.Fatalf(
			"Authenticate() errors = (%v, %v), want nil",
			firstErr,
			secondErr,
		)
	}

	calls := h.metrics.snapshot()
	if len(calls) != 2 {
		t.Fatalf("metrics records = %d, want 2 (one per attempt)", len(calls))
	}
}

func TestBatch2LoginFailureLogDoesNotContainRepositoryError(t *testing.T) {
	h := newBatch2TestHarness(t)
	h.users.err = fmt.Errorf(
		"postgres://secret-user:secret-password@db.internal:5432/private: %w",
		errors.New("connection refused"),
	)

	_, err := h.service.Authenticate(
		context.Background(),
		"OriginalCaseUser",
		"submitted-password",
	)
	assertBatch2LoginResult(t, err, auth.ErrLoginUnavailable)

	logOutput := h.logBuffer.String()

	for _, secret := range []string{
		"secret-user",
		"secret-password",
		"db.internal",
		"connection refused",
	} {
		if strings.Contains(logOutput, secret) {
			t.Errorf("log leaked repository error detail %q: %s", secret, logOutput)
		}
	}
}
