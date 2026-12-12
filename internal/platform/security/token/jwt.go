package token

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"strings"
	"time"
)

const (
	DefaultAccessTokenTTL = 15 * time.Minute
	maxAccessTokenLength  = 4096
)

var ErrInvalidAccessToken = errors.New("invalid access token")

type jwtHeader struct {
	Algorithm string `json:"alg"`
	Type      string `json:"typ"`
}

type jwtPayload struct {
	Issuer          string `json:"iss"`
	Audience        string `json:"aud"`
	Subject         string `json:"sub"`
	SessionFamilyID string `json:"sid"`
	TokenID         string `json:"jti"`
	IssuedAt        int64  `json:"iat"`
	ExpiresAt       int64  `json:"exp"`
}

type Claims struct {
	Subject         string
	SessionFamilyID string
	TokenID         string
	IssuedAt        time.Time
	ExpiresAt       time.Time
}

type JWTManager struct {
	key      []byte
	issuer   string
	audience string
	ttl      time.Duration
}

func NewJWTManager(
	key []byte,
	issuer string,
	audience string,
) (*JWTManager, error) {
	if len(key) < 32 {
		return nil, errors.New("JWT signing key must contain at least 32 bytes")
	}
	if strings.TrimSpace(issuer) == "" {
		return nil, errors.New("JWT issuer is required")
	}
	if strings.TrimSpace(audience) == "" {
		return nil, errors.New("JWT audience is required")
	}

	return &JWTManager{
		key:      append([]byte(nil), key...),
		issuer:   issuer,
		audience: audience,
		ttl:      DefaultAccessTokenTTL,
	}, nil
}

// Issue signs an access token for one user and one refresh-session family.
// tokenID must be generated before the database transaction is committed.
func (m *JWTManager) Issue(
	userID string,
	sessionFamilyID string,
	tokenID string,
	issuedAt time.Time,
) string {
	header := jwtHeader{
		Algorithm: "HS256",
		Type:      "JWT",
	}

	payload := jwtPayload{
		Issuer:          m.issuer,
		Audience:        m.audience,
		Subject:         userID,
		SessionFamilyID: sessionFamilyID,
		TokenID:         tokenID,
		IssuedAt:        issuedAt.Unix(),
		ExpiresAt:       issuedAt.Add(m.ttl).Unix(),
	}

	headerJSON, _ := json.Marshal(header)
	payloadJSON, _ := json.Marshal(payload)

	unsigned := base64.RawURLEncoding.EncodeToString(headerJSON) + "." +
		base64.RawURLEncoding.EncodeToString(payloadJSON)

	mac := hmac.New(sha256.New, m.key)
	_, _ = mac.Write([]byte(unsigned))

	return unsigned + "." + base64.RawURLEncoding.EncodeToString(mac.Sum(nil))
}

// Verify validates the token signature, algorithm, issuer, audience, and time claims.
func (m *JWTManager) Verify(raw string) (Claims, error) {
	if m == nil || len(raw) == 0 || len(raw) > maxAccessTokenLength {
		return Claims{}, ErrInvalidAccessToken
	}

	parts := strings.Split(raw, ".")
	if len(parts) != 3 {
		return Claims{}, ErrInvalidAccessToken
	}

	var header jwtHeader
	if err := decodeJSONSegment(parts[0], &header); err != nil {
		return Claims{}, ErrInvalidAccessToken
	}

	if header.Algorithm != "HS256" || header.Type != "JWT" {
		return Claims{}, ErrInvalidAccessToken
	}

	providedSignature, err := base64.RawURLEncoding.DecodeString(parts[2])
	if err != nil || len(providedSignature) != sha256.Size {
		return Claims{}, ErrInvalidAccessToken
	}

	unsigned := parts[0] + "." + parts[1]

	mac := hmac.New(sha256.New, m.key)
	_, _ = mac.Write([]byte(unsigned))

	if !hmac.Equal(providedSignature, mac.Sum(nil)) {
		return Claims{}, ErrInvalidAccessToken
	}

	var payload jwtPayload
	if err := decodeJSONSegment(parts[1], &payload); err != nil {
		return Claims{}, ErrInvalidAccessToken
	}

	if payload.Issuer != m.issuer ||
		payload.Audience != m.audience ||
		payload.Subject == "" ||
		payload.SessionFamilyID == "" ||
		payload.TokenID == "" ||
		payload.IssuedAt <= 0 ||
		payload.ExpiresAt <= payload.IssuedAt ||
		payload.ExpiresAt-payload.IssuedAt > int64(m.ttl.Seconds()) {
		return Claims{}, ErrInvalidAccessToken
	}

	now := time.Now().Unix()
	const clockSkewSeconds = 30

	if payload.ExpiresAt <= now || payload.IssuedAt > now+clockSkewSeconds {
		return Claims{}, ErrInvalidAccessToken
	}

	return Claims{
		Subject:         payload.Subject,
		SessionFamilyID: payload.SessionFamilyID,
		TokenID:         payload.TokenID,
		IssuedAt:        time.Unix(payload.IssuedAt, 0).UTC(),
		ExpiresAt:       time.Unix(payload.ExpiresAt, 0).UTC(),
	}, nil
}

func (m *JWTManager) TTL() time.Duration {
	if m == nil {
		return 0
	}
	return m.ttl
}

func decodeJSONSegment(segment string, destination any) error {
	decoded, err := base64.RawURLEncoding.DecodeString(segment)
	if err != nil {
		return fmt.Errorf("decode JWT segment: %w", err)
	}

	if err := json.Unmarshal(decoded, destination); err != nil {
		return fmt.Errorf("decode JWT JSON: %w", err)
	}

	return nil
}
