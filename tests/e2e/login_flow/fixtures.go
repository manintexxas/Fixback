package login_flow

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"os"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"
)

const (
	loginPath      = "/v1/auth/login"
	refreshPath    = "/v1/auth/refresh"
	logoutPath     = "/v1/auth/logout"
	logoutAllPath  = "/v1/auth/logout-all"
	maxResponseLen = 1 << 20
)

type suiteConfig struct {
	baseURL            string
	databaseURL        string
	username           string
	password           string
	refreshPepper      []byte
	rateLimitProbeMode string
	stressRequests     int
	stressConcurrency  int
}

type testEnvironment struct {
	cfg       suiteConfig
	client    *http.Client
	db        *postgresAudit
	account   testAccount
	startedAt time.Time

	mu               sync.Mutex
	familyIDs        map[string]struct{}
	rawSecrets       map[string]struct{}
	rawRefreshTokens map[string]struct{}
}

type tokenPair struct {
	AccessToken  string `json:"access_token"`
	RefreshToken string `json:"refresh_token"`
	TokenType    string `json:"token_type"`
	ExpiresIn    int64  `json:"expires_in"`
}

type apiEnvelope struct {
	Data    tokenPair `json:"data"`
	Error   string    `json:"error"`
	Message string    `json:"message"`
}

type httpResult struct {
	StatusCode int
	Header     http.Header
	Body       []byte
}

func loadSuiteConfig() (suiteConfig, error) {
	baseURL := strings.TrimSpace(os.Getenv("LOGIN_FLOW_BASE_URL"))
	if baseURL == "" {
		baseURL = "http://127.0.0.1:8080"
	}
	parsedURL, err := url.Parse(baseURL)
	if err != nil || parsedURL.Host == "" || (parsedURL.Scheme != "http" && parsedURL.Scheme != "https") {
		return suiteConfig{}, errors.New("LOGIN_FLOW_BASE_URL must be an absolute HTTP or HTTPS URL")
	}

	allowRemote := strings.EqualFold(os.Getenv("LOGIN_FLOW_ALLOW_REMOTE_TARGET"), "true")
	if !isLoopbackTarget(parsedURL) {
		if !allowRemote || parsedURL.Scheme != "https" {
			return suiteConfig{}, errors.New("non-loopback targets require HTTPS and LOGIN_FLOW_ALLOW_REMOTE_TARGET=true")
		}
	}

	username := os.Getenv("LOGIN_FLOW_TEST_USERNAME")
	password := os.Getenv("LOGIN_FLOW_TEST_PASSWORD")
	databaseURL := os.Getenv("LOGIN_FLOW_TEST_DATABASE_URL")
	refreshPepperEncoded := strings.TrimSpace(os.Getenv("LOGIN_FLOW_TEST_REFRESH_PEPPER"))
	refreshPepper, decodeErr := base64.StdEncoding.DecodeString(refreshPepperEncoded)
	if decodeErr != nil {
		return suiteConfig{}, errors.New("LOGIN_FLOW_TEST_REFRESH_PEPPER must be standard base64")
	}

	if username == "" || password == "" || databaseURL == "" || len(refreshPepper) < 32 {
		return suiteConfig{}, errors.New("LOGIN_FLOW_TEST_USERNAME, LOGIN_FLOW_TEST_PASSWORD, LOGIN_FLOW_TEST_DATABASE_URL, and a 32-byte LOGIN_FLOW_TEST_REFRESH_PEPPER are required")
	}
	if len(password) < 16 || strings.Contains(username, password) || strings.Contains(password, username) {
		return suiteConfig{}, errors.New("use a unique test password of at least 16 characters that does not contain or equal the test username")
	}

	stressRequests, err := envInt("LOGIN_FLOW_STRESS_REQUESTS", 0)
	if err != nil || stressRequests < 0 || stressRequests > 10000 {
		return suiteConfig{}, errors.New("LOGIN_FLOW_STRESS_REQUESTS must be between 0 and 10000")
	}
	stressConcurrency, err := envInt("LOGIN_FLOW_STRESS_CONCURRENCY", 4)
	if err != nil || stressConcurrency < 1 || stressConcurrency > 16 {
		return suiteConfig{}, errors.New("LOGIN_FLOW_STRESS_CONCURRENCY must be between 1 and 16")
	}

	rateLimitProbeMode := strings.ToLower(strings.TrimSpace(os.Getenv("LOGIN_FLOW_RATE_LIMIT_PROBE_MODE")))
	if rateLimitProbeMode != "" && rateLimitProbeMode != "pair" && rateLimitProbeMode != "ip" {
		return suiteConfig{}, errors.New("LOGIN_FLOW_RATE_LIMIT_PROBE_MODE must be empty, pair, or ip")
	}

	return suiteConfig{
		baseURL:            strings.TrimRight(baseURL, "/"),
		databaseURL:        databaseURL,
		username:           username,
		password:           password,
		refreshPepper:      refreshPepper,
		rateLimitProbeMode: rateLimitProbeMode,
		stressRequests:     stressRequests,
		stressConcurrency:  stressConcurrency,
	}, nil
}

func loadTargetOnly() (string, error) {
	baseURL := strings.TrimSpace(os.Getenv("LOGIN_FLOW_BASE_URL"))
	if baseURL == "" {
		baseURL = "http://127.0.0.1:8080"
	}
	parsedURL, err := url.Parse(baseURL)
	if err != nil || parsedURL.Host == "" || (parsedURL.Scheme != "http" && parsedURL.Scheme != "https") {
		return "", errors.New("LOGIN_FLOW_BASE_URL must be an absolute HTTP or HTTPS URL")
	}
	if !isLoopbackTarget(parsedURL) {
		if !strings.EqualFold(os.Getenv("LOGIN_FLOW_ALLOW_REMOTE_TARGET"), "true") || parsedURL.Scheme != "https" {
			return "", errors.New("non-loopback targets require HTTPS and LOGIN_FLOW_ALLOW_REMOTE_TARGET=true")
		}
	}
	return strings.TrimRight(baseURL, "/"), nil
}

func isLoopbackTarget(u *url.URL) bool {
	host := strings.Trim(strings.ToLower(u.Hostname()), "[]")
	if host == "localhost" {
		return true
	}
	ip := net.ParseIP(host)
	return ip != nil && ip.IsLoopback()
}

func envInt(key string, fallback int) (int, error) {
	value := strings.TrimSpace(os.Getenv(key))
	if value == "" {
		return fallback, nil
	}
	return strconv.Atoi(value)
}

func newHTTPClient() *http.Client {
	transport := &http.Transport{
		Proxy: nil,
		DialContext: (&net.Dialer{
			Timeout:   3 * time.Second,
			KeepAlive: 30 * time.Second,
		}).DialContext,
		MaxIdleConns:        16,
		MaxIdleConnsPerHost: 8,
		IdleConnTimeout:     30 * time.Second,
	}
	return &http.Client{
		Transport: transport,
		Timeout:   12 * time.Second,
		CheckRedirect: func(_ *http.Request, _ []*http.Request) error {
			return http.ErrUseLastResponse
		},
	}
}

func newTestEnvironment(t *testing.T) *testEnvironment {
	t.Helper()

	cfg, err := loadSuiteConfig()
	if err != nil {
		t.Fatal(err)
	}

	ctx, cancel := context.WithTimeout(context.Background(), 8*time.Second)
	defer cancel()

	db, err := openPostgresAudit(ctx, cfg.databaseURL)
	if err != nil {
		t.Fatalf("open dedicated login-flow test database: %v", err)
	}

	account, err := db.findActiveUser(ctx, cfg.username)
	if err != nil {
		_ = db.close(context.Background())
		t.Fatalf("load configured test account: %v", err)
	}

	e := &testEnvironment{
		cfg:       cfg,
		client:    newHTTPClient(),
		db:        db,
		account:   account,
		startedAt: time.Now().UTC(),
		familyIDs: make(map[string]struct{}),
		rawSecrets: map[string]struct{}{
			cfg.password: {},
			base64.StdEncoding.EncodeToString(cfg.refreshPepper): {},
			hex.EncodeToString(cfg.refreshPepper):                {},
		},
		rawRefreshTokens: make(map[string]struct{}),
	}
	t.Cleanup(func() {
		if err := e.db.close(context.Background()); err != nil {
			t.Errorf("close test database connection: %v", err)
		}
		if transport, ok := e.client.Transport.(*http.Transport); ok {
			transport.CloseIdleConnections()
		}
	})

	return e
}

func (e *testEnvironment) requestJSON(
	ctx context.Context,
	method string,
	path string,
	payload any,
	extraHeaders map[string]string,
) (httpResult, error) {
	body, err := json.Marshal(payload)
	if err != nil {
		return httpResult{}, fmt.Errorf("marshal request: %w", err)
	}
	return e.requestBytes(ctx, method, path, body, extraHeaders)
}

func (e *testEnvironment) requestBytes(
	ctx context.Context,
	method string,
	path string,
	body []byte,
	extraHeaders map[string]string,
) (httpResult, error) {
	requestURL := e.cfg.baseURL + path
	request, err := http.NewRequestWithContext(ctx, method, requestURL, bytes.NewReader(body))
	if err != nil {
		return httpResult{}, fmt.Errorf("create HTTP request: %w", err)
	}
	request.Header.Set("Accept", "application/json")
	request.Header.Set("Content-Type", "application/json")
	for key, value := range extraHeaders {
		request.Header.Set(key, value)
	}

	response, err := e.client.Do(request)
	if err != nil {
		return httpResult{}, fmt.Errorf("send %s %s: %w", method, path, err)
	}
	defer response.Body.Close()

	limited := io.LimitReader(response.Body, maxResponseLen+1)
	responseBody, err := io.ReadAll(limited)
	if err != nil {
		return httpResult{}, fmt.Errorf("read HTTP response: %w", err)
	}
	if len(responseBody) > maxResponseLen {
		return httpResult{}, fmt.Errorf("HTTP response exceeded %d bytes", maxResponseLen)
	}

	return httpResult{
		StatusCode: response.StatusCode,
		Header:     response.Header.Clone(),
		Body:       responseBody,
	}, nil
}

func (e *testEnvironment) login(ctx context.Context, username, password string) (httpResult, tokenPair, error) {
	return e.loginWithTracking(ctx, username, password, true)
}

func (e *testEnvironment) loginUntracked(ctx context.Context, username, password string) (httpResult, tokenPair, error) {
	return e.loginWithTracking(ctx, username, password, false)
}

func (e *testEnvironment) loginWithTracking(ctx context.Context, username, password string, track bool) (httpResult, tokenPair, error) {
	result, err := e.requestJSON(ctx, http.MethodPost, loginPath, map[string]string{
		"username": username,
		"password": password,
	}, nil)
	if err != nil {
		return httpResult{}, tokenPair{}, err
	}
	if result.StatusCode != http.StatusOK {
		return result, tokenPair{}, nil
	}

	pair, err := tokenPairFrom(result.Body)
	if err != nil {
		return result, tokenPair{}, err
	}
	if track {
		e.recordPair(pair)
	}
	return result, pair, nil
}

func (e *testEnvironment) refresh(ctx context.Context, refreshToken string) (httpResult, tokenPair, error) {
	return e.refreshWithTracking(ctx, refreshToken, true)
}

func (e *testEnvironment) refreshUntracked(ctx context.Context, refreshToken string) (httpResult, tokenPair, error) {
	return e.refreshWithTracking(ctx, refreshToken, false)
}

func (e *testEnvironment) refreshWithTracking(ctx context.Context, refreshToken string, track bool) (httpResult, tokenPair, error) {
	result, err := e.requestJSON(ctx, http.MethodPost, refreshPath, map[string]string{
		"refresh_token": refreshToken,
	}, nil)
	if err != nil {
		return httpResult{}, tokenPair{}, err
	}
	if result.StatusCode != http.StatusOK {
		return result, tokenPair{}, nil
	}

	pair, err := tokenPairFrom(result.Body)
	if err != nil {
		return result, tokenPair{}, err
	}
	if track {
		e.recordPair(pair)
	}
	return result, pair, nil
}

func (e *testEnvironment) logout(ctx context.Context, refreshToken string) (httpResult, error) {
	return e.requestJSON(ctx, http.MethodPost, logoutPath, map[string]string{
		"refresh_token": refreshToken,
	}, nil)
}

func (e *testEnvironment) logoutAll(ctx context.Context, accessToken string) (httpResult, error) {
	return e.requestJSON(ctx, http.MethodPost, logoutAllPath, map[string]string{}, map[string]string{
		"Authorization": "Bearer " + accessToken,
	})
}

func (e *testEnvironment) recordSensitiveValue(value string) {
	if value == "" {
		return
	}
	e.mu.Lock()
	e.rawSecrets[value] = struct{}{}
	e.mu.Unlock()
}

func (e *testEnvironment) recordPair(pair tokenPair) {
	familyID := sessionFamilyFromAccessToken(pair.AccessToken)
	if familyID == "" {
		return
	}
	e.mu.Lock()
	e.familyIDs[familyID] = struct{}{}
	e.rawSecrets[pair.AccessToken] = struct{}{}
	e.rawSecrets[pair.RefreshToken] = struct{}{}
	e.rawRefreshTokens[pair.RefreshToken] = struct{}{}
	e.mu.Unlock()
}

func (e *testEnvironment) recordedFamilies() []string {
	e.mu.Lock()
	defer e.mu.Unlock()
	families := make([]string, 0, len(e.familyIDs))
	for familyID := range e.familyIDs {
		families = append(families, familyID)
	}
	return families
}

func (e *testEnvironment) recordedRefreshTokens() []string {
	e.mu.Lock()
	defer e.mu.Unlock()
	tokens := make([]string, 0, len(e.rawRefreshTokens))
	for token := range e.rawRefreshTokens {
		tokens = append(tokens, token)
	}
	return tokens
}

func (e *testEnvironment) recordedSecrets() []string {
	e.mu.Lock()
	defer e.mu.Unlock()
	secrets := make([]string, 0, len(e.rawSecrets))
	for secret := range e.rawSecrets {
		secrets = append(secrets, secret)
	}
	return secrets
}

func tokenPairFrom(body []byte) (tokenPair, error) {
	var envelope apiEnvelope
	if err := json.Unmarshal(body, &envelope); err != nil {
		return tokenPair{}, fmt.Errorf("decode token response: %w", err)
	}
	if envelope.Data.AccessToken == "" || envelope.Data.RefreshToken == "" {
		return tokenPair{}, errors.New("successful authentication response omitted access_token or refresh_token")
	}
	return envelope.Data, nil
}

func sessionFamilyFromAccessToken(accessToken string) string {
	parts := strings.Split(accessToken, ".")
	if len(parts) != 3 {
		return ""
	}
	payload, err := base64.RawURLEncoding.DecodeString(parts[1])
	if err != nil {
		return ""
	}
	var claims struct {
		SessionFamilyID string `json:"sid"`
	}
	if err := json.Unmarshal(payload, &claims); err != nil {
		return ""
	}
	return claims.SessionFamilyID
}

func mustLogin(t testing.TB, e *testEnvironment, username, password string) tokenPair {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	result, pair, err := e.login(ctx, username, password)
	if err != nil {
		t.Fatal(err)
	}
	if result.StatusCode != http.StatusOK {
		t.Fatalf("login returned HTTP %d: %s", result.StatusCode, string(result.Body))
	}
	assertTokenPair(t, pair)
	familyID := sessionFamilyFromAccessToken(pair.AccessToken)
	verifyContext, verifyCancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer verifyCancel()
	if err := e.db.assertFamilyPersisted(verifyContext, e.account, familyID); err != nil {
		t.Fatal(err)
	}
	return pair
}

func assertTokenPair(t testing.TB, pair tokenPair) {
	t.Helper()
	if pair.AccessToken == "" || pair.RefreshToken == "" {
		t.Fatal("token pair must contain both access and refresh tokens")
	}
	if pair.AccessToken == pair.RefreshToken {
		t.Fatal("access and refresh tokens must be different credentials")
	}
	if pair.TokenType != "Bearer" {
		t.Fatalf("token_type must be Bearer, got %q", pair.TokenType)
	}
	if pair.ExpiresIn <= 0 || pair.ExpiresIn > int64((15*time.Minute).Seconds()) {
		t.Fatalf("expires_in must be positive and no greater than 15 minutes, got %d", pair.ExpiresIn)
	}
	refreshBytes, err := base64.RawURLEncoding.DecodeString(pair.RefreshToken)
	if err != nil || len(refreshBytes) != 32 || base64.RawURLEncoding.EncodeToString(refreshBytes) != pair.RefreshToken {
		t.Fatal("refresh token must be a canonical base64url encoding of 32 random bytes")
	}

	parts := strings.Split(pair.AccessToken, ".")
	if len(parts) != 3 {
		t.Fatal("access token must have the three segments of a signed JWT")
	}
	headerJSON, err := base64.RawURLEncoding.DecodeString(parts[0])
	if err != nil {
		t.Fatalf("decode access-token header: %v", err)
	}
	var header struct {
		Algorithm string `json:"alg"`
		Type      string `json:"typ"`
	}
	if err := json.Unmarshal(headerJSON, &header); err != nil {
		t.Fatalf("decode access-token header JSON: %v", err)
	}
	if header.Algorithm != "HS256" || header.Type != "JWT" {
		t.Fatalf("unexpected access-token algorithm/type: alg=%q typ=%q", header.Algorithm, header.Type)
	}
	payloadJSON, err := base64.RawURLEncoding.DecodeString(parts[1])
	if err != nil {
		t.Fatalf("decode access-token claims: %v", err)
	}
	var claims struct {
		Issuer          string `json:"iss"`
		Audience        string `json:"aud"`
		Subject         string `json:"sub"`
		SessionFamilyID string `json:"sid"`
		TokenID         string `json:"jti"`
		IssuedAt        int64  `json:"iat"`
		ExpiresAt       int64  `json:"exp"`
	}
	if err := json.Unmarshal(payloadJSON, &claims); err != nil {
		t.Fatalf("decode access-token claims JSON: %v", err)
	}
	now := time.Now().Unix()
	if claims.Issuer == "" || claims.Audience == "" || claims.Subject == "" || claims.SessionFamilyID == "" || claims.TokenID == "" {
		t.Fatal("access token is missing a required issuer, audience, subject, family, or token identifier")
	}
	if claims.IssuedAt <= 0 || claims.IssuedAt > now+30 || claims.ExpiresAt <= now || claims.ExpiresAt <= claims.IssuedAt || claims.ExpiresAt-claims.IssuedAt > int64((15*time.Minute).Seconds()) {
		t.Fatal("access token has invalid or excessive lifetime claims")
	}
}

func oppositeASCIICase(value string) (string, bool) {
	var builder strings.Builder
	builder.Grow(len(value))
	changed := false
	for i := 0; i < len(value); i++ {
		c := value[i]
		switch {
		case c >= 'a' && c <= 'z':
			builder.WriteByte(c - ('a' - 'A'))
			changed = true
		case c >= 'A' && c <= 'Z':
			builder.WriteByte(c + ('a' - 'A'))
			changed = true
		default:
			builder.WriteByte(c)
		}
	}
	return builder.String(), changed
}

func randomSuffix() (string, error) {
	var raw [8]byte
	if _, err := rand.Read(raw[:]); err != nil {
		return "", err
	}
	return hex.EncodeToString(raw[:]), nil
}

func canonicalJSON(body []byte) ([]byte, error) {
	var value any
	if err := json.Unmarshal(body, &value); err != nil {
		return nil, err
	}
	return json.Marshal(value)
}
