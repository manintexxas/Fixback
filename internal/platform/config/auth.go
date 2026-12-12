package config

import (
	"encoding/base64"
	"errors"
	"fmt"
	"os"
	"strings"
)

type AuthConfig struct {
	JWTSigningKey      []byte
	RefreshTokenPepper []byte
}

func loadAuthConfig() (AuthConfig, error) {
	jwtKey, err := readBase64Secret("AUTH_JWT_SIGNING_KEY")
	if err != nil {
		return AuthConfig{}, err
	}

	refreshPepper, err := readBase64Secret("AUTH_REFRESH_TOKEN_PEPPER")
	if err != nil {
		return AuthConfig{}, err
	}

	return AuthConfig{
		JWTSigningKey:      jwtKey,
		RefreshTokenPepper: refreshPepper,
	}, nil
}

func (c AuthConfig) Validate() error {
	if len(c.JWTSigningKey) < 32 {
		return errors.New("AUTH_JWT_SIGNING_KEY must decode to at least 32 bytes")
	}
	if len(c.RefreshTokenPepper) < 32 {
		return errors.New("AUTH_REFRESH_TOKEN_PEPPER must decode to at least 32 bytes")
	}
	if string(c.JWTSigningKey) == string(c.RefreshTokenPepper) {
		return errors.New("JWT signing key and refresh token pepper must be different")
	}

	return nil
}

func readBase64Secret(name string) ([]byte, error) {
	raw := strings.TrimSpace(os.Getenv(name))
	if raw == "" {
		return nil, nil
	}

	decoded, err := base64.StdEncoding.DecodeString(raw)
	if err != nil {
		return nil, fmt.Errorf("%s must be standard base64: %w", name, err)
	}
	if len(decoded) < 32 {
		return nil, fmt.Errorf("%s must decode to at least 32 bytes", name)
	}

	return decoded, nil
}
