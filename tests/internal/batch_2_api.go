package internaltest

import (
	"bytes"
	"context"
	"log/slog"
	"sync"
	"time"

	"FB/internal/application/auth"
	"FB/internal/domain/identity"
)

type batch2UserRepositoryMock struct {
	mu        sync.Mutex
	user      identity.User
	err       error
	calls     int
	usernames []string
}

func newBatch2UserRepositoryMock(
	user identity.User,
	err error,
) *batch2UserRepositoryMock {
	return &batch2UserRepositoryMock{
		user: user,
		err:  err,
	}
}

func (m *batch2UserRepositoryMock) FindByUsername(
	ctx context.Context,
	username string,
) (identity.User, error) {
	m.mu.Lock()

	m.calls++
	m.usernames = append(m.usernames, username)

	user := m.user
	err := m.err

	m.mu.Unlock()

	if ctxErr := ctx.Err(); ctxErr != nil {
		return identity.User{}, ctxErr
	}
	if err != nil {
		return identity.User{}, err
	}

	return user, nil
}

func (m *batch2UserRepositoryMock) snapshot() (int, []string) {
	m.mu.Lock()
	defer m.mu.Unlock()

	return m.calls, append([]string(nil), m.usernames...)
}

type batch2PasswordVerifyCall struct {
	encoded string
	plain   string
}

type batch2PasswordManagerMock struct {
	mu sync.Mutex

	hashResult string
	hashErr    error
	hashCalls  int

	verifyFn    func(encoded, plain string) (bool, error)
	verifyCalls []batch2PasswordVerifyCall
}

func newBatch2PasswordManagerMock() *batch2PasswordManagerMock {
	return &batch2PasswordManagerMock{
		hashResult: "batch-2-dummy-hash",
		verifyFn: func(string, string) (bool, error) {
			return true, nil
		},
	}
}

func (m *batch2PasswordManagerMock) Hash(
	plain string,
) (string, error) {
	m.mu.Lock()
	defer m.mu.Unlock()

	m.hashCalls++

	return m.hashResult, m.hashErr
}

func (m *batch2PasswordManagerMock) Verify(
	encoded string,
	plain string,
) (bool, error) {
	m.mu.Lock()

	m.verifyCalls = append(
		m.verifyCalls,
		batch2PasswordVerifyCall{
			encoded: encoded,
			plain:   plain,
		},
	)

	verifyFn := m.verifyFn

	m.mu.Unlock()

	if verifyFn == nil {
		return false, nil
	}

	return verifyFn(encoded, plain)
}

func (m *batch2PasswordManagerMock) snapshot() (
	int,
	[]batch2PasswordVerifyCall,
) {
	m.mu.Lock()
	defer m.mu.Unlock()

	return m.hashCalls, append(
		[]batch2PasswordVerifyCall(nil),
		m.verifyCalls...,
	)
}

type batch2UsernamePolicyMock struct {
	mu sync.Mutex

	valid      bool
	violations int
	err        error
	calls      int
	inputs     []string
}

func newBatch2UsernamePolicyMock() *batch2UsernamePolicyMock {
	return &batch2UsernamePolicyMock{valid: true}
}

func (m *batch2UsernamePolicyMock) ValidateUsername(
	input string,
) (bool, int, error) {
	m.mu.Lock()
	defer m.mu.Unlock()

	m.calls++
	m.inputs = append(m.inputs, input)

	return m.valid, m.violations, m.err
}

func (m *batch2UsernamePolicyMock) snapshot() (int, []string) {
	m.mu.Lock()
	defer m.mu.Unlock()

	return m.calls, append([]string(nil), m.inputs...)
}

type batch2MetricsCall struct {
	outcome       string
	reason        string
	total         time.Duration
	normalization time.Duration
	validation    time.Duration
	repository    time.Duration
	password      time.Duration
}

type batch2LoginMetricsSpy struct {
	mu    sync.Mutex
	calls []batch2MetricsCall
}

func (m *batch2LoginMetricsSpy) RecordLogin(
	outcome string,
	reason string,
	total time.Duration,
	normalization time.Duration,
	validation time.Duration,
	repository time.Duration,
	password time.Duration,
) {
	m.mu.Lock()
	defer m.mu.Unlock()

	m.calls = append(
		m.calls,
		batch2MetricsCall{
			outcome:       outcome,
			reason:        reason,
			total:         total,
			normalization: normalization,
			validation:    validation,
			repository:    repository,
			password:      password,
		},
	)
}

func (m *batch2LoginMetricsSpy) snapshot() []batch2MetricsCall {
	m.mu.Lock()
	defer m.mu.Unlock()

	return append([]batch2MetricsCall(nil), m.calls...)
}

type batch2LoginHarness struct {
	service   *auth.LoginService
	users     *batch2UserRepositoryMock
	passwords *batch2PasswordManagerMock
	usernames *batch2UsernamePolicyMock
	metrics   *batch2LoginMetricsSpy
	logBuffer *bytes.Buffer
}

func newBatch2LoginHarness() (*batch2LoginHarness, error) {
	user := identity.User{
		ID:           "batch-2-user-id",
		Username:     "originalcaseuser",
		PasswordHash: "batch-2-stored-password-hash",
		Status:       identity.AccountStatusActive,
	}

	h := &batch2LoginHarness{
		users:     newBatch2UserRepositoryMock(user, nil),
		passwords: newBatch2PasswordManagerMock(),
		usernames: newBatch2UsernamePolicyMock(),
		metrics:   &batch2LoginMetricsSpy{},
		logBuffer: &bytes.Buffer{},
	}

	logger := slog.New(
		slog.NewTextHandler(
			h.logBuffer,
			&slog.HandlerOptions{
				Level: slog.LevelDebug,
			},
		),
	)

	service, err := auth.NewLoginService(
		h.users,
		h.passwords,
		h.usernames,
		logger,
		h.metrics,
	)
	if err != nil {
		return nil, err
	}

	h.service = service

	return h, nil
}
