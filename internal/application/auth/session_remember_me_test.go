package auth

import (
	"context"
	"testing"
	"time"
)

type rememberMeRepositoryFake struct {
	records []NewSessionRecord
}

func (f *rememberMeRepositoryFake) Create(_ context.Context, record NewSessionRecord) error {
	f.records = append(f.records, record)
	return nil
}

func (f *rememberMeRepositoryFake) Rotate(
	context.Context,
	[]byte,
	string,
	[]byte,
	time.Time,
) (RotationIdentity, error) {
	return RotationIdentity{}, ErrInvalidRefreshToken
}

func (f *rememberMeRepositoryFake) RevokeByTokenHash(context.Context, []byte, time.Time) error {
	return nil
}

func (f *rememberMeRepositoryFake) RevokeAll(context.Context, string, time.Time) error {
	return nil
}

type rememberMeAccessTokenFake struct {
	ttl time.Duration
}

func (f rememberMeAccessTokenFake) Issue(string, string, string, time.Time) string {
	return "access-token"
}

func (f rememberMeAccessTokenFake) TTL() time.Duration {
	return f.ttl
}

type rememberMeRefreshCodecFake struct{}

func (rememberMeRefreshCodecFake) Generate() (string, []byte, error) {
	return "refresh-token", []byte("refresh-token-hash"), nil
}

func (rememberMeRefreshCodecFake) Hash(raw string) ([]byte, error) {
	return []byte(raw), nil
}

func TestSessionServiceRememberMeSelectsServerRefreshLifetime(t *testing.T) {
	repository := &rememberMeRepositoryFake{}
	accessTTL := 15 * time.Minute
	service, err := NewSessionService(
		repository,
		rememberMeAccessTokenFake{ttl: accessTTL},
		rememberMeRefreshCodecFake{},
		nil,
		SessionLifetimeConfig{
			StandardRefreshTTL: 8 * time.Hour,
			RememberMeRefreshTTL: 30 * 24 * time.Hour,
		},
	)
	if err != nil {
		t.Fatalf("create session service: %v", err)
	}

	standardTokens, err := service.Start(context.Background(), "user-standard", false)
	if err != nil {
		t.Fatalf("start standard session: %v", err)
	}
	rememberedTokens, err := service.Start(context.Background(), "user-remembered", true)
	if err != nil {
		t.Fatalf("start remembered session: %v", err)
	}

	if len(repository.records) != 2 {
		t.Fatalf("created records = %d, want 2", len(repository.records))
	}
	if got := repository.records[0].ExpiresAt.Sub(repository.records[0].CreatedAt); got != 8*time.Hour {
		t.Fatalf("standard refresh lifetime = %s, want 8h", got)
	}
	if got := repository.records[1].ExpiresAt.Sub(repository.records[1].CreatedAt); got != 30*24*time.Hour {
		t.Fatalf("remember-me refresh lifetime = %s, want 30d", got)
	}
	if standardTokens.ExpiresIn != int64(accessTTL.Seconds()) ||
		rememberedTokens.ExpiresIn != int64(accessTTL.Seconds()) {
		t.Fatalf("access-token TTL changed with remember-me: standard=%d remembered=%d", standardTokens.ExpiresIn, rememberedTokens.ExpiresIn)
	}
}

func TestSessionLifetimeConfigRequiresRememberMeToBeLonger(t *testing.T) {
	config := SessionLifetimeConfig{
		StandardRefreshTTL: 24 * time.Hour,
		RememberMeRefreshTTL: 24 * time.Hour,
	}
	if err := config.Validate(); err == nil {
		t.Fatal("expected equal refresh lifetimes to be rejected")
	}
}
