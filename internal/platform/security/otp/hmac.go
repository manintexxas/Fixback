package otp

import (
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/binary"
	"errors"
	"hash"
	"math/big"

	domainotp "FB/internal/domain/otp"
)

const (
	minimumHMACKeyLength = 32
	otpCodeLength        = 6
)

const hmacDomain = "FIXBACK:AUTH:EMAIL-OTP:V1"

var (
	ErrInvalidHMACKey      = errors.New("OTP HMAC key must contain at least 32 bytes")
	ErrInvalidOTPChallenge = errors.New("OTP challenge binding is invalid")
	ErrInvalidOTPCode      = errors.New("OTP code must contain exactly six ASCII digits")
)

type HMACCodeManager struct {
	key []byte
}

func NewHMACCodeManager(key []byte) (*HMACCodeManager, error) {
	if len(key) < minimumHMACKeyLength {
		return nil, ErrInvalidHMACKey
	}

	keyCopy := append([]byte(nil), key...)

	return &HMACCodeManager{
		key: keyCopy,
	}, nil
}

// Generate creates an unbiased, cryptographically secure six-digit OTP.
// Leading zeroes are preserved.
func (m *HMACCodeManager) Generate() (string, error) {
	if m == nil || len(m.key) < minimumHMACKeyLength {
		return "", ErrInvalidHMACKey
	}

	limit := big.NewInt(1_000_000)

	value, err := rand.Int(rand.Reader, limit)
	if err != nil {
		return "", err
	}

	code := value.String()

	for len(code) < otpCodeLength {
		code = "0" + code
	}

	return code, nil
}

// Digest returns the HMAC-SHA256 digest for a challenge and OTP.
//
// The digest is bound to:
//   - challenge ID
//   - purpose
//   - canonical email
//   - server-resolved user ID
//   - code generation
//   - OTP value
func (m *HMACCodeManager) Digest(
	challenge domainotp.Challenge,
	code string,
) ([]byte, error) {
	if m == nil || len(m.key) < minimumHMACKeyLength {
		return nil, ErrInvalidHMACKey
	}

	if !validChallengeBinding(challenge) {
		return nil, ErrInvalidOTPChallenge
	}

	if !validOTPCode(code) {
		return nil, ErrInvalidOTPCode
	}

	mac := hmac.New(sha256.New, m.key)

	_, _ = mac.Write([]byte(hmacDomain))

	writeField(mac, []byte(challenge.ID))
	writeField(mac, []byte(challenge.Purpose))
	writeField(mac, []byte(challenge.Email))
	writeField(mac, []byte(challenge.UserID))

	var generation [8]byte
	binary.BigEndian.PutUint64(
		generation[:],
		uint64(challenge.CodeGeneration),
	)

	_, _ = mac.Write(generation[:])

	writeField(mac, []byte(code))

	return mac.Sum(nil), nil
}

// Matches compares a submitted OTP against the stored digest.
//
// Invalidly formatted input is replaced with a fixed dummy value before
// calculating the HMAC. The result is always false for invalid formatting,
// but digest comparison still uses constant-time comparison.
func (m *HMACCodeManager) Matches(
	challenge domainotp.Challenge,
	code string,
) bool {
	if m == nil || len(m.key) < minimumHMACKeyLength {
		return false
	}

	validFormat := validOTPCode(code)

	codeForDigest := code
	if !validFormat {
		codeForDigest = "000000"
	}

	candidate, err := m.Digest(challenge, codeForDigest)
	if err != nil {
		return false
	}

	if len(challenge.CodeDigest) != sha256.Size {
		return false
	}

	matched := subtle.ConstantTimeCompare(
		candidate,
		challenge.CodeDigest,
	) == 1

	return validFormat && matched
}

func validOTPCode(code string) bool {
	if len(code) != otpCodeLength {
		return false
	}

	for i := 0; i < len(code); i++ {
		if code[i] < '0' || code[i] > '9' {
			return false
		}
	}

	return true
}

func validChallengeBinding(challenge domainotp.Challenge) bool {
	if challenge.ID == "" ||
		!challenge.Purpose.Valid() ||
		challenge.Email == "" ||
		challenge.CodeGeneration < 1 {
		return false
	}

	switch challenge.Purpose {
	case domainotp.PurposeRegistration:
		return challenge.UserID == ""

	case domainotp.PurposeAccountRecovery:
		return challenge.UserID != ""

	default:
		return false
	}
}

// writeField uses a length prefix to avoid ambiguous concatenation.
func writeField(mac hash.Hash, value []byte) {
	var length [4]byte

	binary.BigEndian.PutUint32(length[:], uint32(len(value)))

	_, _ = mac.Write(length[:])
	_, _ = mac.Write(value)
}
