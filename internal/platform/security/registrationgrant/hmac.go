package registrationgrant

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/base64"
	"encoding/binary"
	"encoding/hex"
	"errors"
	"hash"
	"strings"
)

const (
	minimumKeyLength = 32
	tokenByteLength  = 32
	tokenPrefix      = "rgr1_"
)

const (
	tokenDomain  = "FIXBACK:AUTH:REGISTRATION-GRANT:TOKEN:V1"
	digestDomain = "FIXBACK:AUTH:REGISTRATION-GRANT:DIGEST:V1"
)

var (
	ErrInvalidKey       = errors.New("registration grant HMAC key must contain at least 32 bytes")
	ErrInvalidChallenge = errors.New("registration challenge ID is invalid")
	ErrInvalidToken     = errors.New("registration grant token is invalid")
)

type HMACTokenManager struct {
	key []byte
}

func NewHMACTokenManager(key []byte) (*HMACTokenManager, error) {
	if len(key) < minimumKeyLength {
		return nil, ErrInvalidKey
	}

	return &HMACTokenManager{
		key: append([]byte(nil), key...),
	}, nil
}

// Generate derives a deterministic, cryptographically unpredictable
// token for one registration challenge.
//
// Determinism is intentional:
//   - One challenge can issue only one grant.
//   - A retry after an ambiguous database result must reproduce the
//     same token.
//   - The raw token does not need to be persisted or encrypted.
//
// Security depends on the dedicated secret key remaining confidential.
func (m *HMACTokenManager) Generate(challengeID string) (string, error) {
	if m == nil || len(m.key) < minimumKeyLength {
		return "", ErrInvalidKey
	}

	if !validUUID(challengeID) {
		return "", ErrInvalidChallenge
	}

	mac := hmac.New(sha256.New, m.key)

	writeField(mac, []byte(tokenDomain))
	writeField(mac, []byte(challengeID))

	tokenBytes := mac.Sum(nil)

	if len(tokenBytes) != tokenByteLength {
		return "", ErrInvalidToken
	}

	return tokenPrefix + base64.RawURLEncoding.EncodeToString(tokenBytes), nil
}

// Digest returns the HMAC-SHA256 digest persisted in PostgreSQL.
//
// The digest uses a separate domain from token generation.
// The raw token is never returned by this method.
func (m *HMACTokenManager) Digest(rawToken string) ([]byte, error) {
	if m == nil || len(m.key) < minimumKeyLength {
		return nil, ErrInvalidKey
	}

	if !strings.HasPrefix(rawToken, tokenPrefix) {
		return nil, ErrInvalidToken
	}

	encoded := strings.TrimPrefix(rawToken, tokenPrefix)
	if encoded == "" {
		return nil, ErrInvalidToken
	}

	tokenBytes, err := base64.RawURLEncoding.DecodeString(encoded)
	if err != nil {
		return nil, ErrInvalidToken
	}

	if len(tokenBytes) != tokenByteLength {
		return nil, ErrInvalidToken
	}

	// Require canonical unpadded Base64URL encoding.
	if base64.RawURLEncoding.EncodeToString(tokenBytes) != encoded {
		return nil, ErrInvalidToken
	}

	mac := hmac.New(sha256.New, m.key)

	writeField(mac, []byte(digestDomain))
	writeField(mac, tokenBytes)

	return mac.Sum(nil), nil
}

func validUUID(value string) bool {
	if len(value) != 36 {
		return false
	}

	if value[8] != '-' ||
		value[13] != '-' ||
		value[18] != '-' ||
		value[23] != '-' {
		return false
	}

	compact := strings.ReplaceAll(value, "-", "")

	if len(compact) != 32 {
		return false
	}

	// Challenge IDs are generated and persisted in canonical lowercase
	// UUID representation.
	if strings.ToLower(value) != value {
		return false
	}

	_, err := hex.DecodeString(compact)
	return err == nil
}

func writeField(mac hash.Hash, value []byte) {
	var length [4]byte

	binary.BigEndian.PutUint32(length[:], uint32(len(value)))

	_, _ = mac.Write(length[:])
	_, _ = mac.Write(value)
}
