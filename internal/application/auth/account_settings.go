package auth

import (
	"context"
	"errors"
	"log/slog"
	"strings"
	"time"

	domainrecovery "FB/internal/domain/accountrecovery"
	"FB/internal/domain/identity"
)

var (
	ErrInvalidCurrentPassword = errors.New("current password is invalid")
	ErrPasswordUnchanged      = errors.New("new password must differ from current password")
	ErrSettingsAccountUnavailable = errors.New("account settings service unavailable")
	ErrSettingsCredentialConflict = errors.New("account credentials changed concurrently")
	ErrSettingsMigrationRequired = errors.New("account settings database migration is required")
)

type AccountSettingsUser struct {
	ID                    string
	Username              string
	PasswordHash          string
	UsernameLastChangedAt *time.Time
	ServerNow             time.Time
}

type AccountSettingsRepository interface {
	FindActiveSettingsUser(ctx context.Context, userID string) (AccountSettingsUser, error)
	ApplyAuthenticatedCredentialChanges(
		ctx context.Context,
		userID string,
		expectedPasswordHash string,
		newUsername *string,
		newPasswordHash *string,
	) error
}

type AccountSettingsUsernamePolicy interface {
	ValidateUsername(input string) (bool, int, error)
}

type AccountSettingsPasswordPolicy interface {
	ValidateNewPassword(input string) (bool, int, error)
}

type AccountSettingsPasswordManager interface {
	Hash(plain string) (string, error)
	Verify(encoded, plain string) (bool, error)
}

type AccountSettingsService struct {
	accounts  AccountSettingsRepository
	usernames AccountSettingsUsernamePolicy
	passwords AccountSettingsPasswordPolicy
	hasher    AccountSettingsPasswordManager
	logger    *slog.Logger
}

func NewAccountSettingsService(
	accounts AccountSettingsRepository,
	usernames AccountSettingsUsernamePolicy,
	passwords AccountSettingsPasswordPolicy,
	hasher AccountSettingsPasswordManager,
	logger *slog.Logger,
) (*AccountSettingsService, error) {
	if accounts == nil || usernames == nil || passwords == nil || hasher == nil {
		return nil, errors.New("account settings dependencies are required")
	}
	if logger == nil {
		logger = slog.Default()
	}
	return &AccountSettingsService{
		accounts: accounts,
		usernames: usernames,
		passwords: passwords,
		hasher: hasher,
		logger: logger,
	}, nil
}

type AccountSettingsUsernameState struct {
	Username        string     `json:"username"`
	ServerNow       time.Time  `json:"server_now"`
	NextAvailableAt *time.Time `json:"next_available_at,omitempty"`
	CanChange       bool       `json:"can_change"`
}

func (s *AccountSettingsService) GetUsernameState(
	ctx context.Context,
	userID string,
) (AccountSettingsUsernameState, error) {
	if err := ctx.Err(); err != nil {
		return AccountSettingsUsernameState{}, err
	}
	user, err := s.accounts.FindActiveSettingsUser(ctx, userID)
	if err != nil {
		return AccountSettingsUsernameState{}, s.accountLookupFailure(ctx, err, "auth.account_settings.username_state_lookup_failed")
	}
	return accountSettingsUsernameState(user), nil
}

func accountSettingsUsernameState(user AccountSettingsUser) AccountSettingsUsernameState {
	state := AccountSettingsUsernameState{
		Username: user.Username,
		ServerNow: user.ServerNow,
		CanChange: true,
	}
	if user.UsernameLastChangedAt != nil {
		availableAt := user.UsernameLastChangedAt.Add(14 * 24 * time.Hour)
		state.NextAvailableAt = &availableAt
		state.CanChange = !user.ServerNow.Before(availableAt)
	}
	return state
}

func (s *AccountSettingsService) ChangeUsername(
	ctx context.Context,
	userID string,
	rawUsername string,
) (AccountSettingsUsernameState, error) {
	if err := ctx.Err(); err != nil {
		return AccountSettingsUsernameState{}, err
	}
	user, err := s.accounts.FindActiveSettingsUser(ctx, userID)
	if err != nil {
		return AccountSettingsUsernameState{}, s.accountLookupFailure(ctx, err, "auth.account_settings.username_account_lookup_failed")
	}

	username := identity.NormalizeUsername(strings.TrimSpace(rawUsername))
	if username == "" {
		return AccountSettingsUsernameState{}, domainrecovery.ErrInvalidUsername
	}
	if username == user.Username {
		return AccountSettingsUsernameState{}, domainrecovery.ErrUsernameUnchanged
	}
	valid, _, validationErr := s.usernames.ValidateUsername(username)
	if validationErr != nil {
		return AccountSettingsUsernameState{}, s.repositoryFailure(ctx, "auth.account_settings.username_validation_failed")
	}
	if !valid {
		return AccountSettingsUsernameState{}, domainrecovery.ErrInvalidUsername
	}

	if err := s.accounts.ApplyAuthenticatedCredentialChanges(
		ctx,
		user.ID,
		user.PasswordHash,
		&username,
		nil,
	); err != nil {
		return AccountSettingsUsernameState{}, s.mapCredentialUpdateError(ctx, err, "auth.account_settings.username_update_failed")
	}

	updated, err := s.accounts.FindActiveSettingsUser(ctx, user.ID)
	if err != nil {
		return AccountSettingsUsernameState{}, s.accountLookupFailure(ctx, err, "auth.account_settings.username_reload_failed")
	}
	state := accountSettingsUsernameState(updated)
	s.logger.InfoContext(ctx, "auth.account_settings.username_updated",
		"user_id", user.ID,
	)
	return state, nil
}

func (s *AccountSettingsService) ChangePassword(
	ctx context.Context,
	userID string,
	currentPassword string,
	newPassword string,
) error {
	if err := ctx.Err(); err != nil {
		return err
	}
	user, err := s.accounts.FindActiveSettingsUser(ctx, userID)
	if err != nil {
		return s.accountLookupFailure(ctx, err, "auth.account_settings.password_account_lookup_failed")
	}

	matched, err := s.hasher.Verify(user.PasswordHash, currentPassword)
	if err != nil {
		return s.repositoryFailure(ctx, "auth.account_settings.current_password_verification_failed")
	}
	if !matched {
		return ErrInvalidCurrentPassword
	}

	matchesCurrent, err := s.hasher.Verify(user.PasswordHash, newPassword)
	if err != nil {
		return s.repositoryFailure(ctx, "auth.account_settings.new_password_comparison_failed")
	}
	if matchesCurrent {
		return ErrPasswordUnchanged
	}

	valid, _, validationErr := s.passwords.ValidateNewPassword(newPassword)
	if validationErr != nil {
		return s.repositoryFailure(ctx, "auth.account_settings.password_validation_failed")
	}
	if !valid {
		return domainrecovery.ErrInvalidPassword
	}

	passwordHash, err := s.hasher.Hash(newPassword)
	if err != nil || passwordHash == "" {
		return s.repositoryFailure(ctx, "auth.account_settings.password_hash_failed")
	}

	if err := s.accounts.ApplyAuthenticatedCredentialChanges(
		ctx,
		user.ID,
		user.PasswordHash,
		nil,
		&passwordHash,
	); err != nil {
		return s.mapCredentialUpdateError(ctx, err, "auth.account_settings.password_update_failed")
	}

	s.logger.InfoContext(ctx, "auth.account_settings.password_updated",
		"user_id", user.ID,
		"refresh_sessions_revoked", true,
	)
	return nil
}

func (s *AccountSettingsService) accountLookupFailure(ctx context.Context, err error, event string) error {
	if errors.Is(err, identity.ErrUserNotFound) {
		return identity.ErrUserNotFound
	}
	return s.repositoryFailure(ctx, event)
}

func (s *AccountSettingsService) mapCredentialUpdateError(ctx context.Context, err error, event string) error {
	switch {
	case errors.Is(err, identity.ErrUserNotFound):
		return identity.ErrUserNotFound
	case errors.Is(err, domainrecovery.ErrUsernameAlreadyTaken):
		return domainrecovery.ErrUsernameAlreadyTaken
	case errors.Is(err, domainrecovery.ErrUsernameUnchanged):
		return domainrecovery.ErrUsernameUnchanged
	case errors.Is(err, domainrecovery.ErrUsernameCooldown):
		return err
	case errors.Is(err, ErrSettingsCredentialConflict):
		return ErrSettingsCredentialConflict
	case errors.Is(err, ErrSettingsMigrationRequired):
		return ErrSettingsMigrationRequired
	default:
		return s.repositoryFailure(ctx, event)
	}
}

func (s *AccountSettingsService) repositoryFailure(ctx context.Context, event string) error {
	if err := ctx.Err(); err != nil {
		return err
	}
	s.logger.ErrorContext(ctx, event,
		"component", "account_settings",
		"reason_code", "ACCOUNT_SETTINGS_OPERATION_FAILED",
	)
	return ErrSettingsAccountUnavailable
}
