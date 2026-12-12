package token

import (
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"errors"
	"fmt"
)

const refreshTokenBytes = 32

type RefreshTokenManager struct {
	pepper []byte
}

func NewRefreshTokenManager(pepper []byte) (*RefreshTokenManager, error) {
	if len(pepper) < 32 {
		return nil, errors.New("refresh token pepper must contain at least 32 bytes")
	}

	return &RefreshTokenManager{
		pepper: append([]byte(nil), pepper...),
	}, nil
}

func (m *RefreshTokenManager) Generate() (string, []byte, error) {
	if m == nil {
		return "", nil, errors.New("refresh token manager is unavailable")
	}

	randomBytes := make([]byte, refreshTokenBytes)

	if _, err := rand.Read(randomBytes); err != nil {
		return "", nil, fmt.Errorf("generate refresh token: %w", err)
	}

	raw := base64.RawURLEncoding.EncodeToString(randomBytes)

	digest, err := m.Hash(raw)
	if err != nil {
		return "", nil, err
	}

	return raw, digest, nil
}

func (m *RefreshTokenManager) Hash(raw string) ([]byte, error) {
	if m == nil || len(m.pepper) < 32 {
		return nil, errors.New("refresh token manager is unavailable")
	}

	decoded, err := base64.RawURLEncoding.DecodeString(raw)
	if err != nil || len(decoded) != refreshTokenBytes {
		return nil, errors.New("refresh token format is invalid")
	}

	if base64.RawURLEncoding.EncodeToString(decoded) != raw {
		return nil, errors.New("refresh token encoding is not canonical")
	}

	mac := hmac.New(sha256.New, m.pepper)
	_, _ = mac.Write(decoded)

	return mac.Sum(nil), nil
}
