package auth

import (
	"context"
	"errors"
	"log/slog"
	"strings"
	"time"

	domainrecovery "FB/internal/domain/accountrecovery"
	"FB/internal/domain/identity"
	domainotp "FB/internal/domain/otp"
)

type RecoveryAccountRepository interface {
	FindActiveByEmail(ctx context.Context, email string) (domainrecovery.Account, error)
	FindActiveByID(ctx context.Context, userID string) (domainrecovery.Account, error)
	ApplyCredentialChanges(ctx context.Context, command RecoveryCredentialUpdate) (domainrecovery.Account, error)
}

type RecoveryCredentialUpdate struct {
	Authorization   AccountRecoveryGrantAuthorization
	NewUsername     *string
	NewPasswordHash *string
}

type RecoveryOTPService interface {
	StartOrResume(ctx context.Context, request OTPChallengeIdentity) (OTPChallengeState, error)
	GetState(ctx context.Context, request OTPChallengeIdentity) (OTPChallengeState, error)
	RequestResend(ctx context.Context, request OTPChallengeIdentity) (OTPChallengeState, error)
	Verify(ctx context.Context, challengeID string, purpose domainotp.Purpose, submittedCode string) (domainotp.VerifiedChallenge, error)
}

type RecoveryGrantService interface {
	Issue(ctx context.Context, challengeID string) (AccountRecoveryGrantCredential, error)
	Authorize(ctx context.Context, rawToken string) (AccountRecoveryGrantAuthorization, error)
}

type RecoveryUsernamePolicy interface {
	ValidateUsername(input string) (bool, int, error)
}

type RecoveryPasswordPolicy interface {
	ValidateNewPassword(input string) (bool, int, error)
}

type RecoveryPasswordHasher interface {
	Hash(plain string) (string, error)
}

type RecoveryAccountService struct {
	accounts  RecoveryAccountRepository
	otp       RecoveryOTPService
	grants    RecoveryGrantService
	usernames RecoveryUsernamePolicy
	passwords RecoveryPasswordPolicy
	hasher    RecoveryPasswordHasher
	logger    *slog.Logger
}

type RecoveryStartResult struct {
	AccountFound bool
	Challenge    OTPChallengeState
}

type RecoveryUsernameState struct {
	Username                  string     `json:"username"`
	UsernameChangeRestricted  bool       `json:"username_change_restricted"`
	UsernameChangeAvailableAt *time.Time `json:"username_change_available_at,omitempty"`
	ServerNow                 time.Time  `json:"server_now"`
}

func NewRecoveryAccountService(
	accounts RecoveryAccountRepository,
	otp RecoveryOTPService,
	grants RecoveryGrantService,
	usernames RecoveryUsernamePolicy,
	passwords RecoveryPasswordPolicy,
	hasher RecoveryPasswordHasher,
	logger *slog.Logger,
) (*RecoveryAccountService, error) {
	if accounts == nil || otp == nil || grants == nil || usernames == nil || passwords == nil || hasher == nil {
		return nil, errors.New("account recovery dependencies are required")
	}
	if logger == nil {
		logger = slog.Default()
	}
	return &RecoveryAccountService{
		accounts: accounts,
		otp: otp,
		grants: grants,
		usernames: usernames,
		passwords: passwords,
		hasher: hasher,
		logger: logger,
	}, nil
}

func (s *RecoveryAccountService) Start(ctx context.Context, rawEmail string) (RecoveryStartResult, error) {
	if err := ctx.Err(); err != nil {
		return RecoveryStartResult{}, err
	}
	email := identity.NormalizeEmail(rawEmail)
	if email == "" || identity.ValidateEmailSyntax(email) != nil {
		return RecoveryStartResult{}, domainrecovery.ErrInvalidRecoveryRequest
	}
	account, err := s.accounts.FindActiveByEmail(ctx, email)
	if err != nil {
		if errors.Is(err, domainrecovery.ErrRecoveryAccountNotFound) {
			return RecoveryStartResult{AccountFound: false}, nil
		}
		return RecoveryStartResult{}, s.repositoryFailure(ctx, "auth.account_recovery.account_lookup_failed")
	}
	state, err := s.otp.StartOrResume(ctx, OTPChallengeIdentity{
		Purpose: domainotp.PurposeAccountRecovery,
		Email: email,
		UserID: account.ID,
	})
	if err != nil {
		return RecoveryStartResult{}, mapRecoveryOTPError(err)
	}
	return RecoveryStartResult{AccountFound: true, Challenge: state}, nil
}

// LoadOTPState reads delivery status without issuing or queueing another email.
func (s *RecoveryAccountService) LoadOTPState(ctx context.Context, rawEmail string) (OTPChallengeState, error) {
	if err := ctx.Err(); err != nil {
		return OTPChallengeState{}, err
	}
	email := identity.NormalizeEmail(rawEmail)
	if email == "" || identity.ValidateEmailSyntax(email) != nil {
		return OTPChallengeState{}, domainrecovery.ErrInvalidRecoveryRequest
	}
	account, err := s.accounts.FindActiveByEmail(ctx, email)
	if err != nil {
		if errors.Is(err, domainrecovery.ErrRecoveryAccountNotFound) {
			return OTPChallengeState{}, domainotp.ErrChallengeNotFound
		}
		return OTPChallengeState{}, s.repositoryFailure(ctx, "auth.account_recovery.otp_status_account_lookup_failed")
	}
	state, err := s.otp.GetState(ctx, OTPChallengeIdentity{
		Purpose: domainotp.PurposeAccountRecovery,
		Email: email,
		UserID: account.ID,
	})
	if err != nil {
		return OTPChallengeState{}, mapRecoveryOTPError(err)
	}
	return state, nil
}

func (s *RecoveryAccountService) Resend(ctx context.Context, rawEmail string) (OTPChallengeState, error) {
	if err := ctx.Err(); err != nil {
		return OTPChallengeState{}, err
	}
	email := identity.NormalizeEmail(rawEmail)
	if email == "" || identity.ValidateEmailSyntax(email) != nil {
		return OTPChallengeState{}, domainrecovery.ErrInvalidRecoveryRequest
	}
	account, err := s.accounts.FindActiveByEmail(ctx, email)
	if err != nil {
		if errors.Is(err, domainrecovery.ErrRecoveryAccountNotFound) {
			return OTPChallengeState{}, domainotp.ErrChallengeNotFound
		}
		return OTPChallengeState{}, s.repositoryFailure(ctx, "auth.account_recovery.resend_account_lookup_failed")
	}
	state, err := s.otp.RequestResend(ctx, OTPChallengeIdentity{
		Purpose: domainotp.PurposeAccountRecovery,
		Email: email,
		UserID: account.ID,
	})
	if err != nil {
		return OTPChallengeState{}, mapRecoveryOTPError(err)
	}
	return state, nil
}

func (s *RecoveryAccountService) Verify(ctx context.Context, rawEmail, code string) (AccountRecoveryGrantCredential, error) {
	if err := ctx.Err(); err != nil {
		return AccountRecoveryGrantCredential{}, err
	}
	email := identity.NormalizeEmail(rawEmail)
	if email == "" || identity.ValidateEmailSyntax(email) != nil {
		return AccountRecoveryGrantCredential{}, domainrecovery.ErrInvalidRecoveryRequest
	}
	account, err := s.accounts.FindActiveByEmail(ctx, email)
	if err != nil {
		if errors.Is(err, domainrecovery.ErrRecoveryAccountNotFound) {
			return AccountRecoveryGrantCredential{}, domainotp.ErrChallengeNotFound
		}
		return AccountRecoveryGrantCredential{}, s.repositoryFailure(ctx, "auth.account_recovery.verify_account_lookup_failed")
	}
	request := OTPChallengeIdentity{
		Purpose: domainotp.PurposeAccountRecovery,
		Email: email,
		UserID: account.ID,
	}
	state, err := s.otp.GetState(ctx, request)
	if err != nil {
		return AccountRecoveryGrantCredential{}, mapRecoveryOTPError(err)
	}
	switch state.Status {
	case domainotp.StatusLocked:
		if state.VerificationRetryAvailableAt != nil {
			return AccountRecoveryGrantCredential{}, domainotp.NewChallengeLockedError(
				state.VerificationRetryAvailableAt.Sub(state.ServerNow),
			)
		}
		return AccountRecoveryGrantCredential{}, domainotp.ErrChallengeLocked
	case domainotp.StatusExpired:
		return AccountRecoveryGrantCredential{}, domainotp.ErrChallengeExpired
	case domainotp.StatusDeliveryPending:
		return AccountRecoveryGrantCredential{}, domainotp.ErrChallengeDeliveryPending
	case domainotp.StatusVerified, domainotp.StatusConsumed, domainotp.StatusSuperseded:
		// Possession of an email address is never sufficient to retrieve an
		// already-issued recovery grant. A fresh OTP is required.
		return AccountRecoveryGrantCredential{}, domainotp.ErrChallengeNotPending
	case domainotp.StatusPending:
		// Continue with the submitted six-digit OTP.
	default:
		return AccountRecoveryGrantCredential{}, domainotp.ErrChallengeNotPending
	}
	verified, err := s.otp.Verify(ctx, state.ChallengeID, domainotp.PurposeAccountRecovery, code)
	if err != nil {
		return AccountRecoveryGrantCredential{}, mapRecoveryOTPError(err)
	}
	if verified.ID != state.ChallengeID || verified.Purpose != domainotp.PurposeAccountRecovery || verified.UserID != account.ID || verified.Email != email {
		return AccountRecoveryGrantCredential{}, domainrecovery.ErrAccountUnavailable
	}
	credential, err := s.grants.Issue(ctx, verified.ID)
	if err != nil {
		return AccountRecoveryGrantCredential{}, err
	}
	return credential, nil
}

func (s *RecoveryAccountService) LoadCurrentUsername(
	ctx context.Context,
	rawGrant string,
) (RecoveryUsernameState, error) {
	authorization, err := s.grants.Authorize(ctx, rawGrant)
	if err != nil {
		return RecoveryUsernameState{}, err
	}
	account, err := s.accounts.FindActiveByID(ctx, authorization.UserID)
	if err != nil {
		if errors.Is(err, domainrecovery.ErrRecoveryAccountNotFound) {
			return RecoveryUsernameState{}, domainrecovery.ErrGrantNotFound
		}
		return RecoveryUsernameState{}, s.repositoryFailure(ctx, "auth.account_recovery.account_load_failed")
	}
	if account.Email != authorization.Email {
		return RecoveryUsernameState{}, domainrecovery.ErrGrantNotFound
	}

	state := RecoveryUsernameState{
		Username:  account.Username,
		ServerNow: account.ServerNow,
	}
	if account.UsernameLastChangedAt != nil {
		availableAt := account.UsernameLastChangedAt.Add(14 * 24 * time.Hour)
		state.UsernameChangeAvailableAt = &availableAt
		state.UsernameChangeRestricted = account.ServerNow.Before(availableAt)
	}
	return state, nil
}

func (s *RecoveryAccountService) UpdateCredentials(
	ctx context.Context,
	rawGrant string,
	rawNewUsername *string,
	newPassword *string,
) error {
	if err := ctx.Err(); err != nil {
		return err
	}
	if rawNewUsername == nil && newPassword == nil {
		return domainrecovery.ErrInvalidRecoveryRequest
	}
	authorization, err := s.grants.Authorize(ctx, rawGrant)
	if err != nil {
		return err
	}
	account, err := s.accounts.FindActiveByID(ctx, authorization.UserID)
	if err != nil {
		if errors.Is(err, domainrecovery.ErrRecoveryAccountNotFound) {
			return domainrecovery.ErrGrantNotFound
		}
		return s.repositoryFailure(ctx, "auth.account_recovery.credential_account_lookup_failed")
	}
	if account.Email != authorization.Email {
		return domainrecovery.ErrGrantNotFound
	}

	var username *string
	if rawNewUsername != nil {
		value := identity.NormalizeUsername(strings.TrimSpace(*rawNewUsername))
		if value == "" {
			return domainrecovery.ErrInvalidUsername
		}
		if value == account.Username {
			return domainrecovery.ErrUsernameUnchanged
		}
		valid, _, validationErr := s.usernames.ValidateUsername(value)
		if validationErr != nil {
			return s.repositoryFailure(ctx, "auth.account_recovery.username_validation_failed")
		}
		if !valid {
			return domainrecovery.ErrInvalidUsername
		}
		username = &value
	}

	var passwordHash *string
	if newPassword != nil {
		valid, _, validationErr := s.passwords.ValidateNewPassword(*newPassword)
		if validationErr != nil {
			return s.repositoryFailure(ctx, "auth.account_recovery.password_validation_failed")
		}
		if !valid {
			return domainrecovery.ErrInvalidPassword
		}
		hash, hashErr := s.hasher.Hash(*newPassword)
		if hashErr != nil || hash == "" {
			return s.repositoryFailure(ctx, "auth.account_recovery.password_hash_failed")
		}
		passwordHash = &hash
	}

	if err := ctx.Err(); err != nil {
		return err
	}
	_, err = s.accounts.ApplyCredentialChanges(ctx, RecoveryCredentialUpdate{
		Authorization: authorization,
		NewUsername: username,
		NewPasswordHash: passwordHash,
	})
	if err != nil {
		switch {
		case errors.Is(err, domainrecovery.ErrUsernameAlreadyTaken):
			return domainrecovery.ErrUsernameAlreadyTaken
		case errors.Is(err, domainrecovery.ErrUsernameUnchanged):
			return domainrecovery.ErrUsernameUnchanged
		case errors.Is(err, domainrecovery.ErrUsernameCooldown):
			return err
		case errors.Is(err, domainrecovery.ErrGrantNotFound):
			return domainrecovery.ErrGrantNotFound
		case errors.Is(err, domainrecovery.ErrGrantExpired):
			return domainrecovery.ErrGrantExpired
		case errors.Is(err, domainrecovery.ErrGrantRevoked):
			return domainrecovery.ErrGrantRevoked
		case errors.Is(err, domainrecovery.ErrInvalidGrantRequest):
			return domainrecovery.ErrInvalidGrantRequest
		default:
			return s.repositoryFailure(ctx, "auth.account_recovery.credential_update_failed")
		}
	}
	s.logger.InfoContext(ctx, "auth.account_recovery.credentials_updated",
		"user_id", authorization.UserID,
		"username_changed", username != nil,
		"password_changed", passwordHash != nil,
	)
	return nil
}

func mapRecoveryOTPError(err error) error {
	// Keep RetryAfter intact for the HTTP 429 response consumed by Flutter.
	var lockError *domainotp.ChallengeLockedError
	if errors.As(err, &lockError) {
		return err
	}
	var resendRateLimitError *domainotp.ResendRateLimitedError
	if errors.As(err, &resendRateLimitError) {
		return err
	}

	known := []error{
		domainotp.ErrInvalidChallengeRequest,
		domainotp.ErrChallengeNotFound,
		domainotp.ErrChallengeAlreadyActive,
		domainotp.ErrChallengeNotPending,
		domainotp.ErrChallengeDeliveryPending,
		domainotp.ErrChallengeExpired,
		domainotp.ErrChallengeLocked,
		domainotp.ErrChallengeConflict,
		domainotp.ErrChallengeSuperseded,
		domainotp.ErrInvalidOTPCode,
		domainotp.ErrDeliveryAlreadyPending,
		domainotp.ErrDeliveryLeaseConflict,
		domainotp.ErrDeliveryRetryCooldown,
		domainotp.ErrResendCooldown,
		domainotp.ErrResendLimit,
		domainotp.ErrResendRateLimited,
		domainotp.ErrChallengeUnavailable,
	}
	for _, target := range known {
		if errors.Is(err, target) {
			return target
		}
	}
	return domainotp.ErrChallengeUnavailable
}

func (s *RecoveryAccountService) repositoryFailure(ctx context.Context, event string) error {
	if err := ctx.Err(); err != nil {
		return err
	}
	s.logger.ErrorContext(ctx, event, "reason_code", "ACCOUNT_RECOVERY_OPERATION_FAILED")
	return domainrecovery.ErrAccountUnavailable
}
