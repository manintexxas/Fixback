package handler

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"strings"
	"time"

	appauth "FB/internal/application/auth"
	"FB/internal/domain/identity"
	domainotp "FB/internal/domain/otp"
	domainregistration "FB/internal/domain/registration"

	"github.com/gin-gonic/gin"
)

type registrationWorkflow interface {
	Start(ctx context.Context, email string) (appauth.RegistrationStartResult, error)
	Resend(ctx context.Context, email string) (appauth.OTPChallengeState, error)
	LoadOTPState(ctx context.Context, email string) (appauth.OTPChallengeState, error)
	Verify(ctx context.Context, email, code string) (appauth.RegistrationGrantCredential, error)
	Complete(ctx context.Context, request appauth.RegistrationRequest) (identity.User, error)
}

type registrationSessionManager interface {
	Start(ctx context.Context, userID string, rememberMe bool) (appauth.TokenPair, error)
	Logout(ctx context.Context, refreshToken string) error
}

type RegistrationHandler struct {
	workflow registrationWorkflow
	sessions registrationSessionManager
	logger *slog.Logger
	requestTimeout time.Duration
}

type registrationEmailRequest struct {
	Email string `json:"email"`
}

type registrationVerifyRequest struct {
	Email string `json:"email"`
	Code string `json:"code"`
}

type registrationCompleteRequest struct {
	Email string `json:"email"`
	RegistrationGrant string `json:"registration_grant"`
	Username string `json:"username"`
	Password string `json:"password"`
	RememberMe bool `json:"remember_me"`
}

type registeredSessionResponse struct {
	AccessToken string `json:"access_token"`
	RefreshToken string `json:"refresh_token"`
	TokenType string `json:"token_type"`
	ExpiresIn int64 `json:"expires_in"`
	User registeredUserResponse `json:"user"`
}

type registeredUserResponse struct {
	ID string `json:"id"`
	Username string `json:"username"`
}

func NewRegistrationHandler(
	workflow registrationWorkflow,
	sessions registrationSessionManager,
	logger *slog.Logger,
	timeout time.Duration,
) (*RegistrationHandler, error) {
	if workflow == nil || sessions == nil {
		return nil, errors.New("registration workflow and session manager are required")
	}
	if timeout <= 0 {
		return nil, errors.New("registration request timeout must be positive")
	}
	if logger == nil {
		logger = slog.Default()
	}
	return &RegistrationHandler{
		workflow: workflow,
		sessions: sessions,
		logger: logger,
		requestTimeout: timeout,
	}, nil
}

func (h *RegistrationHandler) RegisterRoutes(engine *gin.Engine) {
	timeout := h.requestTimeoutMiddleware()
	engine.POST("/v1/auth/registration/start", timeout, h.Start)
	engine.POST("/v1/auth/registration/resend", timeout, h.Resend)
	engine.POST("/v1/auth/registration/status", timeout, h.Status)
	engine.POST("/v1/auth/registration/verify", timeout, h.Verify)
	engine.POST("/v1/auth/registration/complete", timeout, h.Complete)
}

func (h *RegistrationHandler) requestTimeoutMiddleware() gin.HandlerFunc {
	return func(c *gin.Context) {
		ctx, cancel := context.WithTimeout(c.Request.Context(), h.requestTimeout)
		defer cancel()
		c.Request = c.Request.WithContext(ctx)
		c.Next()
		if errors.Is(ctx.Err(), context.DeadlineExceeded) && !c.Writer.Written() {
			c.JSON(http.StatusGatewayTimeout, gin.H{"error": "request_timeout"})
		}
	}
}

func (h *RegistrationHandler) Start(c *gin.Context) {
	var request registrationEmailRequest
	if err := decodeAuthJSON(c, &request); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_request"})
		return
	}
	result, err := h.workflow.Start(c.Request.Context(), request.Email)
	if err != nil {
		h.writeError(c, err, "start")
		return
	}
	data := gin.H{"email_available": result.EmailAvailable}
	if result.EmailAvailable {
		data["challenge"] = result.Challenge
	}
	c.JSON(http.StatusOK, gin.H{"data": data})
}

func (h *RegistrationHandler) Resend(c *gin.Context) {
	var request registrationEmailRequest
	if err := decodeAuthJSON(c, &request); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_request"})
		return
	}
	state, err := h.workflow.Resend(c.Request.Context(), request.Email)
	if err != nil {
		h.writeError(c, err, "resend")
		return
	}
	c.JSON(http.StatusOK, gin.H{"data": state})
}

func (h *RegistrationHandler) Status(c *gin.Context) {
	var request registrationEmailRequest
	if err := decodeAuthJSON(c, &request); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_request"})
		return
	}
	state, err := h.workflow.LoadOTPState(c.Request.Context(), request.Email)
	if err != nil {
		h.writeError(c, err, "otp_status")
		return
	}
	c.JSON(http.StatusOK, gin.H{"data": state})
}

func (h *RegistrationHandler) Verify(c *gin.Context) {
	var request registrationVerifyRequest
	if err := decodeAuthJSON(c, &request); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_request"})
		return
	}
	grant, err := h.workflow.Verify(c.Request.Context(), request.Email, request.Code)
	if err != nil {
		h.writeError(c, err, "verify")
		return
	}
	c.JSON(http.StatusOK, gin.H{"data": gin.H{
		"registration_grant": grant.Token,
		"expires_at": grant.ExpiresAt,
		"server_now": grant.ServerNow,
	}})
}

func (h *RegistrationHandler) Complete(c *gin.Context) {
	var request registrationCompleteRequest
	if err := decodeAuthJSON(c, &request); err != nil ||
		strings.TrimSpace(request.RegistrationGrant) == "" {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_request"})
		return
	}
	user, err := h.workflow.Complete(c.Request.Context(), appauth.RegistrationRequest{
		Email: request.Email,
		GrantToken: request.RegistrationGrant,
		Username: request.Username,
		Password: request.Password,
	})
	if err != nil {
		h.writeError(c, err, "complete")
		return
	}

	tokens, err := h.sessions.Start(c.Request.Context(), user.ID, request.RememberMe)
	if err != nil {
		c.JSON(http.StatusServiceUnavailable, gin.H{"error": "session_unavailable"})
		return
	}
	if c.Request.Context().Err() != nil {
		cleanupCtx, cancel := context.WithTimeout(context.WithoutCancel(c.Request.Context()), 2*time.Second)
		defer cancel()
		_ = h.sessions.Logout(cleanupCtx, tokens.RefreshToken)
		return
	}
	c.JSON(http.StatusCreated, gin.H{"data": registeredSessionResponse{
		AccessToken: tokens.AccessToken,
		RefreshToken: tokens.RefreshToken,
		TokenType: tokens.TokenType,
		ExpiresIn: tokens.ExpiresIn,
		User: registeredUserResponse{ID: user.ID, Username: user.Username},
	}})
}

func (h *RegistrationHandler) writeError(c *gin.Context, err error, operation string) {
	if errors.Is(err, context.Canceled) {
		return
	}
	if errors.Is(err, context.DeadlineExceeded) {
		c.JSON(http.StatusGatewayTimeout, gin.H{"error": "request_timeout"})
		return
	}
	switch {
	case errors.Is(err, domainregistration.ErrInvalidRegistrationRequest):
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_request"})
	case errors.Is(err, domainregistration.ErrInvalidUsername):
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_username"})
	case errors.Is(err, domainregistration.ErrInvalidPassword):
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_password"})
	case errors.Is(err, domainregistration.ErrUsernameAlreadyTaken):
		c.JSON(http.StatusConflict, gin.H{"error": "username_taken"})
	case errors.Is(err, domainregistration.ErrEmailAlreadyRegistered):
		c.JSON(http.StatusConflict, gin.H{"error": "email_already_registered"})
	case errors.Is(err, domainregistration.ErrGrantExpired), errors.Is(err, domainotp.ErrChallengeExpired):
		c.JSON(http.StatusGone, gin.H{"error": "registration_grant_expired"})
	case errors.Is(err, domainregistration.ErrGrantNotFound),
		errors.Is(err, domainregistration.ErrGrantConsumed),
		errors.Is(err, domainregistration.ErrGrantRevoked),
		errors.Is(err, domainregistration.ErrGrantConflict),
		errors.Is(err, domainotp.ErrChallengeNotFound),
		errors.Is(err, domainotp.ErrChallengeNotPending),
		errors.Is(err, domainotp.ErrChallengeSuperseded):
		c.JSON(http.StatusUnauthorized, gin.H{"error": "registration_grant_invalid"})
	case errors.Is(err, domainotp.ErrInvalidOTPCode):
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_otp"})
	case errors.Is(err, domainotp.ErrResendCooldown):
		c.JSON(http.StatusConflict, gin.H{"error": "otp_resend_cooldown"})
	case errors.Is(err, domainotp.ErrResendLimit):
		c.JSON(http.StatusConflict, gin.H{"error": "otp_resend_limit_reached"})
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
			c.JSON(http.StatusTooManyRequests, gin.H{"error": "too_many_requests", "retry_after_seconds": lockError.RetryAfterSeconds()})
			return
		}
		c.JSON(http.StatusConflict, gin.H{"error": "otp_challenge_locked"})
case errors.Is(err, domainotp.ErrChallengeDeliveryPending),
		errors.Is(err, domainotp.ErrDeliveryAlreadyPending):
		c.JSON(http.StatusConflict, gin.H{"error": "otp_delivery_pending"})
	case errors.Is(err, domainotp.ErrDeliveryRetryCooldown):
		c.JSON(http.StatusConflict, gin.H{"error": "otp_delivery_retry_cooldown"})
	default:
		h.logger.ErrorContext(c.Request.Context(), "auth.registration.handler_failed",
			"operation", operation, "reason_code", "REGISTRATION_REQUEST_FAILED")
		c.JSON(http.StatusServiceUnavailable, gin.H{"error": "registration_unavailable"})
	}
}
