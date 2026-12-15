package password

import (
	"crypto/rand"
	"crypto/subtle"
	"encoding/base64"
	"errors"
	"fmt"
	"io"
	"strconv"
	"strings"

	"FB/internal/domain/credential"

	"golang.org/x/crypto/argon2"
)

const (
	memoryKiB   uint32 = 19 * 1024
	iterations  uint32 = 2
	parallelism uint8  = 1
	saltLength         = 16
	keyLength          = 32

	maxPasswordLength = credential.PasswordMaxBytes
	maxMemoryKiB      = 64 * 1024
	maxIterations     = 10
	maxParallelism    = 8
	maxSaltLength     = 64
	maxKeyLength      = 64
)

var (
	ErrEmptyPassword   = errors.New("password cannot be empty")
	ErrPasswordTooLong = errors.New("password exceeds maximum length")
	ErrInvalidHash     = errors.New("invalid argon2id hash")
)

type Argon2id struct{}

type parameters struct {
	memory      uint32
	iterations  uint32
	parallelism uint8
	salt        []byte
	key         []byte
}

func NewArgon2id() *Argon2id {
	return &Argon2id{}
}

// Hash hashes the exact supplied password bytes.
//
// Complexity validation belongs to the application/domain boundary.
// This low-level function also hashes the dummy secret used by login
// timing protection, so it must not enforce the creation policy.
func (a *Argon2id) Hash(plain string) (string, error) {
	if plain == "" {
		return "", ErrEmptyPassword
	}

	if len(plain) > maxPasswordLength {
		return "", ErrPasswordTooLong
	}

	salt := make([]byte, saltLength)

	if _, err := io.ReadFull(rand.Reader, salt); err != nil {
		return "", fmt.Errorf("generate password salt: %w", err)
	}

	key := argon2.IDKey(
		[]byte(plain),
		salt,
		iterations,
		memoryKiB,
		parallelism,
		keyLength,
	)

	return fmt.Sprintf(
		"$argon2id$v=19$m=%d,t=%d,p=%d$%s$%s",
		memoryKiB,
		iterations,
		parallelism,
		base64.RawStdEncoding.EncodeToString(salt),
		base64.RawStdEncoding.EncodeToString(key),
	), nil
}

// Verify returns false when the password does not match.
// A non-nil error indicates that verification could not be performed safely.
func (a *Argon2id) Verify(encoded, plain string) (bool, error) {
	if plain == "" || len(plain) > maxPasswordLength {
		return false, nil
	}

	params, err := decodeHash(encoded)
	if err != nil {
		return false, err
	}

	actual := argon2.IDKey(
		[]byte(plain),
		params.salt,
		params.iterations,
		params.memory,
		params.parallelism,
		uint32(len(params.key)),
	)

	return subtle.ConstantTimeCompare(actual, params.key) == 1, nil
}

func decodeHash(encoded string) (parameters, error) {
	parts := strings.Split(encoded, "$")

	if len(parts) != 6 ||
		parts[0] != "" ||
		parts[1] != "argon2id" ||
		parts[2] != "v=19" {
		return parameters{}, ErrInvalidHash
	}

	memory, iterationCount, parallelismCount, err :=
		decodeParameters(parts[3])
	if err != nil {
		return parameters{}, err
	}

	salt, err := base64.RawStdEncoding.DecodeString(parts[4])
	if err != nil || len(salt) < 8 || len(salt) > maxSaltLength {
		return parameters{}, ErrInvalidHash
	}

	key, err := base64.RawStdEncoding.DecodeString(parts[5])
	if err != nil || len(key) < 16 || len(key) > maxKeyLength {
		return parameters{}, ErrInvalidHash
	}

	return parameters{
		memory:      memory,
		iterations:  iterationCount,
		parallelism: parallelismCount,
		salt:        salt,
		key:         key,
	}, nil
}

func decodeParameters(raw string) (uint32, uint32, uint8, error) {
	var memory uint64
	var iterationCount uint64
	var parallelismCount uint64

	seen := make(map[string]bool, 3)

	for _, item := range strings.Split(raw, ",") {
		key, value, ok := strings.Cut(item, "=")
		if !ok || seen[key] {
			return 0, 0, 0, ErrInvalidHash
		}

		seen[key] = true

		parsed, err := strconv.ParseUint(value, 10, 32)
		if err != nil {
			return 0, 0, 0, ErrInvalidHash
		}

		switch key {
		case "m":
			memory = parsed
		case "t":
			iterationCount = parsed
		case "p":
			parallelismCount = parsed
		default:
			return 0, 0, 0, ErrInvalidHash
		}
	}

	if len(seen) != 3 ||
		parallelismCount < 1 ||
		parallelismCount > maxParallelism ||
		memory < 8*parallelismCount ||
		memory > maxMemoryKiB ||
		iterationCount < 1 ||
		iterationCount > maxIterations {
		return 0, 0, 0, ErrInvalidHash
	}

	return uint32(memory), uint32(iterationCount), uint8(parallelismCount), nil
}
