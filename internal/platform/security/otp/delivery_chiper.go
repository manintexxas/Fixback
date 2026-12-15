package otp

import (
	"crypto/aes"
	"crypto/cipher"
	"crypto/rand"
	"encoding/binary"
	"errors"
	"fmt"
	"hash"
	"io"

	domainotp "FB/internal/domain/otp"
)

const (
	deliveryNonceSize = 12
	minimumCodeLength = 6
)

type AESGCMCodeProtector struct {
	activeKeyID string
	keys        map[string][]byte
}

func NewAESGCMCodeProtector(
	keys map[string][]byte,
	activeKeyID string,
) (*AESGCMCodeProtector, error) {
	if activeKeyID == "" {
		return nil, errors.New("OTP delivery encryption key ID is required")
	}

	if len(keys) == 0 {
		return nil, errors.New("OTP delivery encryption keys are required")
	}

	keyCopy := make(map[string][]byte, len(keys))

	for keyID, key := range keys {
		if keyID == "" {
			return nil, errors.New("OTP delivery encryption key ID cannot be empty")
		}
		if len(key) != 32 {
			return nil, fmt.Errorf(
				"OTP delivery encryption key %q must contain exactly 32 bytes",
				keyID,
			)
		}

		keyCopy[keyID] = append([]byte(nil), key...)
	}

	if _, exists := keyCopy[activeKeyID]; !exists {
		return nil, errors.New("active OTP delivery encryption key was not provided")
	}

	return &AESGCMCodeProtector{
		activeKeyID: activeKeyID,
		keys:        keyCopy,
	}, nil
}

func (p *AESGCMCodeProtector) Encrypt(
	challenge domainotp.Challenge,
	generation int64,
	code string,
) (domainotp.EncryptedCode, error) {
	if p == nil {
		return domainotp.EncryptedCode{}, errors.New(
			"OTP delivery protector is unavailable",
		)
	}

	if !validDeliveryContext(challenge, generation) ||
		!validDeliveryCode(code) {
		return domainotp.EncryptedCode{}, errors.New(
			"invalid OTP delivery encryption input",
		)
	}

	key := p.keys[p.activeKeyID]

	block, err := aes.NewCipher(key)
	if err != nil {
		return domainotp.EncryptedCode{}, fmt.Errorf(
			"create OTP delivery cipher: %w",
			err,
		)
	}

	gcm, err := cipher.NewGCM(block)
	if err != nil {
		return domainotp.EncryptedCode{}, fmt.Errorf(
			"create OTP delivery AEAD: %w",
			err,
		)
	}

	nonce := make([]byte, gcm.NonceSize())

	if _, err := io.ReadFull(rand.Reader, nonce); err != nil {
		return domainotp.EncryptedCode{}, fmt.Errorf(
			"generate OTP delivery nonce: %w",
			err,
		)
	}

	aad := deliveryAAD(challenge, generation)

	ciphertext := gcm.Seal(
		nil,
		nonce,
		[]byte(code),
		aad,
	)

	return domainotp.EncryptedCode{
		KeyID:      p.activeKeyID,
		Nonce:      nonce,
		Ciphertext: ciphertext,
	}, nil
}

// Decrypt is intended for the trusted email-delivery worker only.
// Never expose the decrypted value to an HTTP handler or log.
func (p *AESGCMCodeProtector) Decrypt(
	challenge domainotp.Challenge,
	generation int64,
	encrypted domainotp.EncryptedCode,
) (string, error) {
	if p == nil {
		return "", errors.New("OTP delivery protector is unavailable")
	}

	if !validDeliveryContext(challenge, generation) {
		return "", errors.New("invalid OTP delivery decryption context")
	}

	key, exists := p.keys[encrypted.KeyID]
	if !exists {
		return "", errors.New("OTP delivery encryption key is unavailable")
	}

	block, err := aes.NewCipher(key)
	if err != nil {
		return "", fmt.Errorf(
			"create OTP delivery cipher: %w",
			err,
		)
	}

	gcm, err := cipher.NewGCM(block)
	if err != nil {
		return "", fmt.Errorf(
			"create OTP delivery AEAD: %w",
			err,
		)
	}

	if len(encrypted.Nonce) != gcm.NonceSize() {
		return "", errors.New("invalid OTP delivery nonce")
	}

	plaintext, err := gcm.Open(
		nil,
		encrypted.Nonce,
		encrypted.Ciphertext,
		deliveryAAD(challenge, generation),
	)
	if err != nil {
		return "", errors.New("OTP delivery payload authentication failed")
	}

	code := string(plaintext)

	if !validDeliveryCode(code) {
		return "", errors.New("decrypted OTP delivery payload is invalid")
	}

	return code, nil
}

func validDeliveryContext(
	challenge domainotp.Challenge,
	generation int64,
) bool {
	if challenge.ID == "" ||
		!challenge.Purpose.Valid() ||
		challenge.Email == "" ||
		generation < 1 {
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

func validDeliveryCode(code string) bool {
	if len(code) != minimumCodeLength {
		return false
	}

	for i := 0; i < len(code); i++ {
		if code[i] < '0' || code[i] > '9' {
			return false
		}
	}

	return true
}

// Associated data binds ciphertext to the challenge identity and generation.
// Moving ciphertext to another challenge or generation makes decryption fail.
func deliveryAAD(
	challenge domainotp.Challenge,
	generation int64,
) []byte {
	buffer := make([]byte, 0, 256)

	buffer = appendAADField(buffer, []byte(challenge.ID))
	buffer = appendAADField(buffer, []byte(challenge.Purpose))
	buffer = appendAADField(buffer, []byte(challenge.Email))
	buffer = appendAADField(buffer, []byte(challenge.UserID))

	var generationBytes [8]byte
	binary.BigEndian.PutUint64(
		generationBytes[:],
		uint64(generation),
	)

	buffer = appendAADField(buffer, generationBytes[:])

	return buffer
}

func appendAADField(destination []byte, value []byte) []byte {
	var length [4]byte
	binary.BigEndian.PutUint32(length[:], uint32(len(value)))

	destination = append(destination, length[:]...)
	destination = append(destination, value...)

	return destination
}

// Keep this compile-time assertion near the adapter implementation.
var _ interface {
	Encrypt(
		domainotp.Challenge,
		int64,
		string,
	) (domainotp.EncryptedCode, error)
} = (*AESGCMCodeProtector)(nil)

