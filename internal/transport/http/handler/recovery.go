package handler

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"strings"
	"time"

	"FB/internal/application/auth"
	domainrecovery "FB/internal/domain/accountrecovery"
	domainotp "FB/internal/domain/otp"

	"github.com/gin-gonic/gin"
)

type accountRecoveryWorkflow interface {
	Start(ctx context.Context, email string) (auth.RecoveryStartResult, error)
	Resend(ctx context.Context, email string) (auth.OTPChallengeState, error)
	LoadOTPState(ctx context.Context, email string) (auth.OTPChallengeState, error)
	Verify(ctx context.Context, email, code string) (auth.AccountRecoveryGrantCredential, error)
	LoadCurrentUsername(ctx context.Context, grant string) (auth.RecoveryUsernameState, error)
	UpdateCredentials(ctx context.Context, grant string, username *string, password *string) error
}

type RecoveryHandler struct {
	workflow accountRecoveryWorkflow
	logger *slog.Logger
	requestTimeout time.Duration
}

type recoveryEmailRequest struct {
	Email string `json:"email"`
}

type recoveryVerifyRequest struct {
	Email string `json:"email"`
	Code string `json:"code"`
}

type recoveryGrantRequest struct {
	RecoveryGrant string `json:"recovery_grant"`
}

type recoveryUpdateRequest struct {
	RecoveryGrant string `json:"recovery_grant"`
	NewUsername *string `json:"new_username"`
	NewPassword *string `json:"new_password"`
}

func NewRecoveryHandler(workflow accountRecoveryWorkflow, logger *slog.Logger, timeout time.Duration) (*RecoveryHandler, error) {
	if workflow == nil {
		return nil, errors.New("account recovery workflow is required")
	}
	if timeout <= 0 {
		return nil, errors.New("account recovery request timeout must be positive")
	}
	if logger == nil {
		logger = slog.Default()
	}
	return &RecoveryHandler{workflow: workflow, logger: logger, requestTimeout: timeout}, nil
}

func (h *RecoveryHandler) RegisterRoutes(engine *gin.Engine) {
	timeout := h.requestTimeoutMiddleware()
	engine.POST("/v1/auth/recovery/start", timeout, h.Start)
	engine.POST("/v1/auth/recovery/resend", timeout, h.Resend)
	engine.POST("/v1/auth/recovery/status", timeout, h.Status)
	engine.POST("/v1/auth/recovery/verify", timeout, h.Verify)
	engine.POST("/v1/auth/recovery/current-username", timeout, h.CurrentUsername)
	engine.POST("/v1/auth/recovery/credentials", timeout, h.UpdateCredentials)
}

func (h *RecoveryHandler) requestTimeoutMiddleware() gin.HandlerFunc {
	return func(c *gin.Context) {
		ctx, cancel := context.WithTimeout(c.Request.Context(), h.requestTimeout)
		defer cancel()
		c.Request = c.Request.WithContext(ctx)
		c.Next()
	}
}

func (h *RecoveryHandler) Start(c *gin.Context) {
	var request recoveryEmailRequest
	if err := decodeAuthJSON(c, &request); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_request", "message": "The request is invalid."})
		return
	}
	result, err := h.workflow.Start(c.Request.Context(), request.Email)
	if err != nil {
		h.writeError(c, err, "start")
		return
	}
	// The existing approved UI distinguishes Account Not Found from the
	// verified-email path. This response therefore exposes account existence.
	c.JSON(http.StatusOK, gin.H{"data": gin.H{
		"account_found": result.AccountFound,
		"challenge": result.Challenge,
	}})
}

func (h *RecoveryHandler) Resend(c *gin.Context) {
	var request recoveryEmailRequest
	if err := decodeAuthJSON(c, &request); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_request", "message": "The request is invalid."})
		return
	}
	state, err := h.workflow.Resend(c.Request.Context(), request.Email)
	if err != nil {
		h.writeError(c, err, "resend")
		return
	}
	c.JSON(http.StatusOK, gin.H{"data": state})
}

func (h *RecoveryHandler) Status(c *gin.Context) {
	var request recoveryEmailRequest
	if err := decodeAuthJSON(c, &request); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_request", "message": "The request is invalid."})
		return
	}
	state, err := h.workflow.LoadOTPState(c.Request.Context(), request.Email)
	if err != nil {
		h.writeError(c, err, "otp_status")
		return
	}
	c.JSON(http.StatusOK, gin.H{"data": state})
}

func (h *RecoveryHandler) Verify(c *gin.Context) {
	var request recoveryVerifyRequest
	if err := decodeAuthJSON(c, &request); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_request", "message": "The request is invalid."})
		return
	}
	grant, err := h.workflow.Verify(c.Request.Context(), request.Email, request.Code)
	if err != nil {
		h.writeError(c, err, "verify")
		return
	}
	c.JSON(http.StatusOK, gin.H{"data": gin.H{
		"recovery_grant": grant.Token,
		"expires_at": grant.ExpiresAt,
		"server_now": grant.ServerNow,
	}})
}

func (h *RecoveryHandler) CurrentUsername(c *gin.Context) {
	var request recoveryGrantRequest
	if err := decodeAuthJSON(c, &request); err != nil || strings.TrimSpace(request.RecoveryGrant) == "" {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_request", "message": "The request is invalid."})
		return
	}
	state, err := h.workflow.LoadCurrentUsername(c.Request.Context(), request.RecoveryGrant)
	if err != nil {
		h.writeError(c, err, "load_username")
		return
	}
	c.JSON(http.StatusOK, gin.H{"data": state})
}

func (h *RecoveryHandler) UpdateCredentials(c *gin.Context) {
	var request recoveryUpdateRequest
	if err := decodeAuthJSON(c, &request); err != nil || strings.TrimSpace(request.RecoveryGrant) == "" {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_request", "message": "The request is invalid."})
		return
	}
	if request.NewUsername == nil && request.NewPassword == nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_request", "message": "At least one credential must be updated."})
		return
	}
	if err := h.workflow.UpdateCredentials(c.Request.Context(), request.RecoveryGrant, request.NewUsername, request.NewPassword); err != nil {
		h.writeError(c, err, "update_credentials")
		return
	}
	c.JSON(http.StatusOK, gin.H{"data": gin.H{"updated": true}})
}

func (h *RecoveryHandler) writeError(c *gin.Context, err error, operation string) {
	if errors.Is(err, context.Canceled) || errors.Is(err, context.DeadlineExceeded) {
		c.JSON(http.StatusGatewayTimeout, gin.H{"error": "request_timeout", "message": "The request could not be completed in time."})
		return
	}

	switch {
	case errors.Is(err, domainrecovery.ErrInvalidRecoveryRequest):
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_request", "message": "The request is invalid."})
	case errors.Is(err, domainrecovery.ErrInvalidUsername):
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_username", "message": "The username is invalid."})
	case errors.Is(err, domainrecovery.ErrInvalidPassword):
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_password", "message": "The password does not meet the required policy."})
	case errors.Is(err, domainrecovery.ErrUsernameUnchanged):
		c.JSON(http.StatusBadRequest, gin.H{"error": "username_unchanged", "message": "The new username must differ from the current username."})
	case errors.Is(err, domainrecovery.ErrUsernameAlreadyTaken):
		c.JSON(http.StatusConflict, gin.H{"error": "username_taken", "message": "The username is unavailable."})
	case errors.Is(err, domainrecovery.ErrUsernameCooldown):
		var cooldown *domainrecovery.UsernameCooldownError
		if errors.As(err, &cooldown) {
			c.JSON(http.StatusConflict, gin.H{
				"error": "username_change_cooldown",
				"message": "Username changes are limited to once every 14 days.",
				"next_available_at": cooldown.NextAvailableAt,
				"server_now": cooldown.ServerNow,
			})
			return
		}
		c.JSON(http.StatusConflict, gin.H{"error": "username_change_cooldown", "message": "Username changes are limited to once every 14 days."})
	case errors.Is(err, domainrecovery.ErrGrantExpired), errors.Is(err, domainotp.ErrChallengeExpired):
		c.JSON(http.StatusGone, gin.H{"error": "recovery_grant_expired", "message": "The recovery session has expired."})
	case errors.Is(err, domainrecovery.ErrGrantNotFound), errors.Is(err, domainotp.ErrChallengeNotFound):
		c.JSON(http.StatusUnauthorized, gin.H{"error": "recovery_grant_expired", "message": "The recovery session is no longer valid."})
	case errors.Is(err, domainrecovery.ErrGrantRevoked), errors.Is(err, domainrecovery.ErrGrantConsumed), errors.Is(err, domainotp.ErrChallengeNotPending), errors.Is(err, domainotp.ErrChallengeSuperseded):
		c.JSON(http.StatusUnauthorized, gin.H{"error": "recovery_grant_expired", "message": "The recovery session is no longer valid."})
	case errors.Is(err, domainotp.ErrInvalidOTPCode):
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_otp", "message": "The verification code is incorrect."})
	case errors.Is(err, domainotp.ErrResendCooldown):
		c.JSON(http.StatusConflict, gin.H{"error": "otp_resend_cooldown", "message": "The resend cooldown is still active."})
	case errors.Is(err, domainotp.ErrResendLimit):
		c.JSON(http.StatusConflict, gin.H{"error": "otp_resend_limit_reached", "message": "The resend limit for this verification code has been reached."})
	case errors.Is(err, domainotp.ErrResendRateLimited):
		var resendLimitError *domainotp.ResendRateLimitedError
		if errors.As(err, &resendLimitError) && resendLimitError.RetryAfterSeconds() > 0 {
			c.JSON(http.StatusTooManyRequests, gin.H{"error": "otp_resend_rate_limited", "retry_after_seconds": resendLimitError.RetryAfterSeconds()})
		} else {
			c.JSON(http.StatusTooManyRequests, gin.H{"error": "otp_resend_rate_limited", "retry_after_seconds": 1})
		}
		return
	case errors.Is(err, domainotp.ErrChallengeLocked):
		var lockError *domainotp.ChallengeLockedError
		if errors.As(err, &lockError) && lockError.RetryAfterSeconds() > 0 {
			c.JSON(http.StatusTooManyRequests, gin.H{"error": "too_many_requests", "message": "Please wait before trying again.", "retry_after_seconds": lockError.RetryAfterSeconds()})
			return
		}
		c.JSON(http.StatusConflict, gin.H{"error": "otp_challenge_locked", "message": "This verification challenge is locked."})
case errors.Is(err, domainotp.ErrChallengeDeliveryPending), errors.Is(err, domainotp.ErrDeliveryAlreadyPending):
		c.JSON(http.StatusConflict, gin.H{"error": "otp_delivery_pending", "message": "The verification code is still being delivered."})
	case errors.Is(err, domainotp.ErrDeliveryRetryCooldown):
		c.JSON(http.StatusConflict, gin.H{"error": "otp_delivery_retry_cooldown", "message": "Email delivery is temporarily waiting before retry."})
	default:
		h.logger.ErrorContext(c.Request.Context(), "auth.account_recovery.handler_failed",
			"operation", operation, "reason_code", "ACCOUNT_RECOVERY_REQUEST_FAILED")
		c.JSON(http.StatusServiceUnavailable, gin.H{"error": "account_recovery_unavailable", "message": "Account recovery is temporarily unavailable."})
	}
}
