package auth

import (
	"context"
	"errors"
	"log/slog"
	"regexp"

	"FB/internal/domain/identity"
	domainotp "FB/internal/domain/otp"
	domainregistration "FB/internal/domain/registration"
)

var registrationOTPPattern = regexp.MustCompile(`^[0-9]{6}$`)

type RegistrationEmailAvailabilityRepository interface {
	IsEmailAvailable(ctx context.Context, email string) (bool, error)
}

type RegistrationOTPService interface {
	StartOrResume(ctx context.Context, request OTPChallengeIdentity) (OTPChallengeState, error)
	GetState(ctx context.Context, request OTPChallengeIdentity) (OTPChallengeState, error)
	RequestResend(ctx context.Context, request OTPChallengeIdentity) (OTPChallengeState, error)
	Verify(ctx context.Context, challengeID string, purpose domainotp.Purpose, code string) (domainotp.VerifiedChallenge, error)
}

type RegistrationGrantIssuer interface {
	Issue(ctx context.Context, challengeID string) (RegistrationGrantCredential, error)
}

type RegisteredAccountCreator interface {
	Register(ctx context.Context, request RegistrationRequest) (identity.User, error)
}

type RegistrationStartResult struct {
	EmailAvailable bool
	Challenge      OTPChallengeState
}

type RegistrationFlowService struct {
	emails   RegistrationEmailAvailabilityRepository
	otp      RegistrationOTPService
	grants   RegistrationGrantIssuer
	accounts RegisteredAccountCreator
	logger   *slog.Logger
}

func NewRegistrationFlowService(
	emails RegistrationEmailAvailabilityRepository,
	otp RegistrationOTPService,
	grants RegistrationGrantIssuer,
	accounts RegisteredAccountCreator,
	logger *slog.Logger,
) (*RegistrationFlowService, error) {
	if emails == nil || otp == nil || grants == nil || accounts == nil {
		return nil, errors.New("registration workflow dependencies are required")
	}
	if logger == nil {
		logger = slog.Default()
	}
	return &RegistrationFlowService{
		emails: emails,
		otp: otp,
		grants: grants,
		accounts: accounts,
		logger: logger,
	}, nil
}

func (s *RegistrationFlowService) Start(ctx context.Context, rawEmail string) (RegistrationStartResult, error) {
	if err := ctx.Err(); err != nil {
		return RegistrationStartResult{}, err
	}
	email := identity.NormalizeEmail(rawEmail)
	if email == "" || identity.ValidateEmailSyntax(email) != nil {
		return RegistrationStartResult{}, domainregistration.ErrInvalidRegistrationRequest
	}
	available, err := s.emails.IsEmailAvailable(ctx, email)
	if err != nil {
		s.logger.ErrorContext(ctx, "auth.registration.email_check_failed",
			"reason_code", "REGISTRATION_EMAIL_CHECK_FAILED")
		return RegistrationStartResult{}, domainregistration.ErrRegistrationUnavailable
	}
	if !available {
		return RegistrationStartResult{EmailAvailable: false}, nil
	}
	state, err := s.otp.StartOrResume(ctx, OTPChallengeIdentity{
		Purpose: domainotp.PurposeRegistration,
		Email: email,
	})
	if err != nil {
		return RegistrationStartResult{}, mapRegistrationOTPError(err)
	}
	return RegistrationStartResult{EmailAvailable: true, Challenge: state}, nil
}

// LoadOTPState reads the current challenge without queueing another email.
func (s *RegistrationFlowService) LoadOTPState(ctx context.Context, rawEmail string) (OTPChallengeState, error) {
	if err := ctx.Err(); err != nil {
		return OTPChallengeState{}, err
	}
	email := identity.NormalizeEmail(rawEmail)
	if email == "" || identity.ValidateEmailSyntax(email) != nil {
		return OTPChallengeState{}, domainregistration.ErrInvalidRegistrationRequest
	}
	available, err := s.emails.IsEmailAvailable(ctx, email)
	if err != nil {
		return OTPChallengeState{}, domainregistration.ErrRegistrationUnavailable
	}
	if !available {
		return OTPChallengeState{}, domainotp.ErrChallengeNotFound
	}
	state, err := s.otp.GetState(ctx, OTPChallengeIdentity{
		Purpose: domainotp.PurposeRegistration,
		Email: email,
	})
	if err != nil {
		return OTPChallengeState{}, mapRegistrationOTPError(err)
	}
	return state, nil
}

func (s *RegistrationFlowService) Resend(ctx context.Context, rawEmail string) (OTPChallengeState, error) {
	if err := ctx.Err(); err != nil {
		return OTPChallengeState{}, err
	}
	email := identity.NormalizeEmail(rawEmail)
	if email == "" || identity.ValidateEmailSyntax(email) != nil {
		return OTPChallengeState{}, domainregistration.ErrInvalidRegistrationRequest
	}
	available, err := s.emails.IsEmailAvailable(ctx, email)
	if err != nil {
		return OTPChallengeState{}, domainregistration.ErrRegistrationUnavailable
	}
	if !available {
		return OTPChallengeState{}, domainotp.ErrChallengeNotFound
	}
	state, err := s.otp.RequestResend(ctx, OTPChallengeIdentity{
		Purpose: domainotp.PurposeRegistration,
		Email: email,
	})
	if err != nil {
		return OTPChallengeState{}, mapRegistrationOTPError(err)
	}
	return state, nil
}

func (s *RegistrationFlowService) Verify(ctx context.Context, rawEmail, code string) (RegistrationGrantCredential, error) {
	if err := ctx.Err(); err != nil {
		return RegistrationGrantCredential{}, err
	}
	email := identity.NormalizeEmail(rawEmail)
	if email == "" || identity.ValidateEmailSyntax(email) != nil || !registrationOTPPattern.MatchString(code) {
		return RegistrationGrantCredential{}, domainregistration.ErrInvalidRegistrationRequest
	}
	available, err := s.emails.IsEmailAvailable(ctx, email)
	if err != nil {
		return RegistrationGrantCredential{}, domainregistration.ErrRegistrationUnavailable
	}
	if !available {
		return RegistrationGrantCredential{}, domainotp.ErrChallengeNotFound
	}
	request := OTPChallengeIdentity{
		Purpose: domainotp.PurposeRegistration,
		Email: email,
	}
	state, err := s.otp.GetState(ctx, request)
	if err != nil {
		return RegistrationGrantCredential{}, mapRegistrationOTPError(err)
	}
	switch state.Status {
	case domainotp.StatusDeliveryPending:
		return RegistrationGrantCredential{}, domainotp.ErrChallengeDeliveryPending
	case domainotp.StatusLocked:
		if state.VerificationRetryAvailableAt != nil {
			return RegistrationGrantCredential{}, domainotp.NewChallengeLockedError(
				state.VerificationRetryAvailableAt.Sub(state.ServerNow),
			)
		}
		return RegistrationGrantCredential{}, domainotp.ErrChallengeLocked
	case domainotp.StatusExpired:
		return RegistrationGrantCredential{}, domainotp.ErrChallengeExpired
	case domainotp.StatusPending:
		// Continue with the submitted six-digit code.
	default:
		return RegistrationGrantCredential{}, domainotp.ErrChallengeNotPending
	}
	verified, err := s.otp.Verify(ctx, state.ChallengeID, domainotp.PurposeRegistration, code)
	if err != nil {
		return RegistrationGrantCredential{}, mapRegistrationOTPError(err)
	}
	if verified.ID != state.ChallengeID || verified.Purpose != domainotp.PurposeRegistration ||
		verified.Email != email || verified.UserID != "" {
		return RegistrationGrantCredential{}, domainregistration.ErrRegistrationUnavailable
	}
	return s.grants.Issue(ctx, verified.ID)
}

func (s *RegistrationFlowService) Complete(ctx context.Context, request RegistrationRequest) (identity.User, error) {
	if err := ctx.Err(); err != nil {
		return identity.User{}, err
	}
	user, err := s.accounts.Register(ctx, request)
	if err != nil {
		return identity.User{}, err
	}
	return user, nil
}

func mapRegistrationOTPError(err error) error {
	// Preserve the typed lock error so the HTTP layer can return the remaining
	// server-enforced cooldown instead of degrading it to a plain 409 conflict.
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
