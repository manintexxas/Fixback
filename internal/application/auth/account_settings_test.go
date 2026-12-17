package auth

import (
	"context"
	"errors"
	"io"
	"log/slog"
	"testing"
	"time"

	domainrecovery "FB/internal/domain/accountrecovery")

type settingsRepositoryStub struct {
	user        AccountSettingsUser
	applyErr    error
	applyCalls  int
	passwordWasChanged bool
}

func (s *settingsRepositoryStub) FindActiveSettingsUser(
	_ context.Context,
	_ string,
) (AccountSettingsUser, error) {
	return s.user, nil
}

func (s *settingsRepositoryStub) ApplyAuthenticatedCredentialChanges(
	_ context.Context,
	userID string,
	expectedPasswordHash string,
	newUsername *string,
	newPasswordHash *string,
) error {
	s.applyCalls++
	if s.applyErr != nil {
		return s.applyErr
	}
	if userID != s.user.ID || expectedPasswordHash != s.user.PasswordHash {
		return ErrSettingsCredentialConflict
	}
	if newUsername != nil {
		if *newUsername == s.user.Username {
			return domainrecovery.ErrUsernameUnchanged
		}
		if s.user.UsernameLastChangedAt != nil {
			availableAt := s.user.UsernameLastChangedAt.Add(14 * 24 * time.Hour)
			if s.user.ServerNow.Before(availableAt) {
				return &domainrecovery.UsernameCooldownError{
					NextAvailableAt: availableAt,
					ServerNow: s.user.ServerNow,
				}
			}
		}
		s.user.Username = *newUsername
		changedAt := s.user.ServerNow
		s.user.UsernameLastChangedAt = &changedAt
	}
	if newPasswordHash != nil {
		s.user.PasswordHash = *newPasswordHash
		s.passwordWasChanged = true
	}
	return nil
}

type settingsUsernamePolicyStub struct {
	valid bool
	err   error
}

func (s settingsUsernamePolicyStub) ValidateUsername(string) (bool, int, error) {
	return s.valid, 0, s.err
}

type settingsPasswordPolicyStub struct {
	valid bool
	err   error
}

func (s settingsPasswordPolicyStub) ValidateNewPassword(string) (bool, int, error) {
	return s.valid, 0, s.err
}

type settingsPasswordManagerStub struct{}

func (settingsPasswordManagerStub) Hash(plain string) (string, error) {
	return "hash:" + plain, nil
}

func (settingsPasswordManagerStub) Verify(encoded, plain string) (bool, error) {
	return encoded == "old-hash" && plain == "current-password", nil
}

func newAccountSettingsTestService(
	repository *settingsRepositoryStub,
) *AccountSettingsService {
	service, err := NewAccountSettingsService(
		repository,
		settingsUsernamePolicyStub{valid: true},
		settingsPasswordPolicyStub{valid: true},
		settingsPasswordManagerStub{},
		slog.New(slog.NewTextHandler(io.Discard, nil)),
	)
	if err != nil {
		panic(err)
	}
	return service
}

func TestAccountSettingsGetUsernameStateReturnsAuthoritativeDeadline(t *testing.T) {
	now := time.Date(2026, 12, 17, 0, 0, 0, 0, time.UTC)
	lastChanged := now.Add(-7 * 24 * time.Hour)
	repository := &settingsRepositoryStub{
		user: AccountSettingsUser{
			ID: "user-1",
			Username: "existing",
			PasswordHash: "old-hash",
			UsernameLastChangedAt: &lastChanged,
			ServerNow: now,
		},
	}
	service := newAccountSettingsTestService(repository)

	state, err := service.GetUsernameState(context.Background(), "user-1")
	if err != nil {
		t.Fatalf("GetUsernameState() error = %v", err)
	}
	if state.Username != "existing" || state.CanChange {
		t.Fatalf("username state = %#v, want existing username and active cooldown", state)
	}
	if want := lastChanged.Add(14 * 24 * time.Hour); state.NextAvailableAt == nil || !state.NextAvailableAt.Equal(want) {
		t.Fatalf("next available = %v, want %v", state.NextAvailableAt, want)
	}
}

func TestAccountSettingsChangeUsernameNormalizesAndEnforcesCooldown(t *testing.T) {
	now := time.Date(2026, 12, 17, 0, 0, 0, 0, time.UTC)
	repository := &settingsRepositoryStub{
		user: AccountSettingsUser{
			ID: "user-1",
			Username: "oldname",
			PasswordHash: "old-hash",
			ServerNow: now,
		},
	}
	service := newAccountSettingsTestService(repository)

	state, err := service.ChangeUsername(context.Background(), "user-1", " NewName ")
	if err != nil {
		t.Fatalf("ChangeUsername() error = %v", err)
	}
	if state.Username != "newname" {
		t.Fatalf("updated username = %q, want %q", state.Username, "newname")
	}
	if state.CanChange {
		t.Fatal("username cooldown should be active after a successful change")
	}
	if want := now.Add(14 * 24 * time.Hour); state.NextAvailableAt == nil || !state.NextAvailableAt.Equal(want) {
		t.Fatalf("next available = %v, want %v", state.NextAvailableAt, want)
	}
	if repository.applyCalls != 1 {
		t.Fatalf("credential updates = %d, want 1", repository.applyCalls)
	}
}

func TestAccountSettingsChangeUsernameReturnsCooldownError(t *testing.T) {
	now := time.Date(2026, 12, 17, 0, 0, 0, 0, time.UTC)
	lastChanged := now.Add(-7 * 24 * time.Hour)
	repository := &settingsRepositoryStub{
		user: AccountSettingsUser{
			ID: "user-1",
			Username: "oldname",
			PasswordHash: "old-hash",
			UsernameLastChangedAt: &lastChanged,
			ServerNow: now,
		},
	}
	service := newAccountSettingsTestService(repository)

	_, err := service.ChangeUsername(context.Background(), "user-1", "newname")
	var cooldown *domainrecovery.UsernameCooldownError
	if !errors.As(err, &cooldown) {
		t.Fatalf("ChangeUsername() error = %v, want UsernameCooldownError", err)
	}
	if want := lastChanged.Add(14 * 24 * time.Hour); !cooldown.NextAvailableAt.Equal(want) {
		t.Fatalf("cooldown deadline = %v, want %v", cooldown.NextAvailableAt, want)
	}
	if repository.applyCalls != 1 {
		t.Fatalf("credential update attempts = %d, want 1", repository.applyCalls)
	}
}

func TestAccountSettingsChangePasswordRejectsWrongCurrentPassword(t *testing.T) {
	repository := &settingsRepositoryStub{
		user: AccountSettingsUser{
			ID: "user-1",
			Username: "oldname",
			PasswordHash: "old-hash",
			ServerNow: time.Now().UTC(),
		},
	}
	service := newAccountSettingsTestService(repository)

	err := service.ChangePassword(
		context.Background(),
		"user-1",
		"wrong-current-password",
		"NewPassword123!",
	)
	if !errors.Is(err, ErrInvalidCurrentPassword) {
		t.Fatalf("ChangePassword() error = %v, want ErrInvalidCurrentPassword", err)
	}
	if repository.applyCalls != 0 {
		t.Fatalf("credential updates = %d, want 0", repository.applyCalls)
	}
}

func TestAccountSettingsChangePasswordHashesAndUpdates(t *testing.T) {
	repository := &settingsRepositoryStub{
		user: AccountSettingsUser{
			ID: "user-1",
			Username: "oldname",
			PasswordHash: "old-hash",
			ServerNow: time.Now().UTC(),
		},
	}
	service := newAccountSettingsTestService(repository)

	err := service.ChangePassword(
		context.Background(),
		"user-1",
		"current-password",
		"NewPassword123!",
	)
	if err != nil {
		t.Fatalf("ChangePassword() error = %v", err)
	}
	if repository.user.PasswordHash != "hash:NewPassword123!" {
		t.Fatalf("password hash = %q, want newly hashed password", repository.user.PasswordHash)
	}
	if !repository.passwordWasChanged {
		t.Fatal("repository did not record the password change")
	}
}

var _ AccountSettingsRepository = (*settingsRepositoryStub)(nil)
var _ AccountSettingsUsernamePolicy = settingsUsernamePolicyStub{}
var _ AccountSettingsPasswordPolicy = settingsPasswordPolicyStub{}
var _ AccountSettingsPasswordManager = settingsPasswordManagerStub{}
