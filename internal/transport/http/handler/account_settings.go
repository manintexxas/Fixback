package handler

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"strings"
	"time"

	appauth "FB/internal/application/auth"
	domainrecovery "FB/internal/domain/accountrecovery"
	"FB/internal/domain/identity"
	httpmiddleware "FB/internal/transport/http/middleware"

	"github.com/gin-gonic/gin"
)

type accountSettingsWorkflow interface {
	GetUsernameState(ctx context.Context, userID string) (appauth.AccountSettingsUsernameState, error)
	ChangeUsername(ctx context.Context, userID string, username string) (appauth.AccountSettingsUsernameState, error)
	ChangePassword(ctx context.Context, userID string, currentPassword string, newPassword string) error
}

type AccountSettingsHandler struct {
	workflow accountSettingsWorkflow
	accessTokens httpmiddleware.AccessTokenVerifier
	logger *slog.Logger
	requestTimeout time.Duration
}

type changeSettingsUsernameRequest struct {
	Username string `json:"username"`
}

type changeSettingsPasswordRequest struct {
	CurrentPassword string `json:"current_password"`
	NewPassword string `json:"new_password"`
}

func NewAccountSettingsHandler(
	workflow accountSettingsWorkflow,
	accessTokens httpmiddleware.AccessTokenVerifier,
	logger *slog.Logger,
	requestTimeout time.Duration,
) (*AccountSettingsHandler, error) {
	if workflow == nil {
		return nil, errors.New("account settings workflow is required")
	}
	if accessTokens == nil {
		return nil, errors.New("account settings access token verifier is required")
	}
	if requestTimeout <= 0 {
		return nil, errors.New("account settings request timeout must be positive")
	}
	if logger == nil {
		logger = slog.Default()
	}
	return &AccountSettingsHandler{
		workflow: workflow,
		accessTokens: accessTokens,
		logger: logger,
		requestTimeout: requestTimeout,
	}, nil
}

func (h *AccountSettingsHandler) RegisterRoutes(engine *gin.Engine) {
	timeout := h.requestTimeoutMiddleware()
	authenticated := httpmiddleware.Authentication(h.accessTokens)

	engine.GET("/v1/account/username", timeout, authenticated, h.GetUsernameState)
	engine.PATCH("/v1/account/username", timeout, authenticated, h.ChangeUsername)
	engine.PATCH("/v1/account/password", timeout, authenticated, h.ChangePassword)
}

func (h *AccountSettingsHandler) requestTimeoutMiddleware() gin.HandlerFunc {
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

func (h *AccountSettingsHandler) GetUsernameState(c *gin.Context) {
	principal, ok := httpmiddleware.PrincipalFromContext(c)
	if !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": "unauthorized"})
		return
	}
	state, err := h.workflow.GetUsernameState(c.Request.Context(), principal.UserID)
	if err != nil {
		h.writeError(c, err, "load_username_state")
		return
	}
	c.JSON(http.StatusOK, gin.H{"data": state})
}

func (h *AccountSettingsHandler) ChangeUsername(c *gin.Context) {
	principal, ok := httpmiddleware.PrincipalFromContext(c)
	if !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": "unauthorized"})
		return
	}
	var request changeSettingsUsernameRequest
	if err := decodeAuthJSON(c, &request); err != nil || strings.TrimSpace(request.Username) == "" {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_request"})
		return
	}

	state, err := h.workflow.ChangeUsername(c.Request.Context(), principal.UserID, request.Username)
	if err != nil {
		h.writeError(c, err, "change_username")
		return
	}
	c.JSON(http.StatusOK, gin.H{"data": state})
}

func (h *AccountSettingsHandler) ChangePassword(c *gin.Context) {
	principal, ok := httpmiddleware.PrincipalFromContext(c)
	if !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": "unauthorized"})
		return
	}
	var request changeSettingsPasswordRequest
	if err := decodeAuthJSON(c, &request); err != nil ||
		request.CurrentPassword == "" ||
		request.NewPassword == "" {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_request"})
		return
	}

	if err := h.workflow.ChangePassword(
		c.Request.Context(),
		principal.UserID,
		request.CurrentPassword,
		request.NewPassword,
	); err != nil {
		h.writeError(c, err, "change_password")
		return
	}
	c.JSON(http.StatusOK, gin.H{"data": gin.H{"updated": true}})
}

func (h *AccountSettingsHandler) writeError(c *gin.Context, err error, operation string) {
	if errors.Is(err, context.Canceled) {
		return
	}
	if errors.Is(err, context.DeadlineExceeded) {
		c.JSON(http.StatusGatewayTimeout, gin.H{"error": "request_timeout"})
		return
	}

	switch {
	case errors.Is(err, identity.ErrUserNotFound):
		c.JSON(http.StatusNotFound, gin.H{"error": "account_not_found"})
	case errors.Is(err, domainrecovery.ErrInvalidUsername):
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_username"})
	case errors.Is(err, domainrecovery.ErrUsernameUnchanged):
		c.JSON(http.StatusBadRequest, gin.H{"error": "username_unchanged"})
	case errors.Is(err, domainrecovery.ErrUsernameAlreadyTaken):
		c.JSON(http.StatusConflict, gin.H{"error": "username_taken"})
	case errors.Is(err, domainrecovery.ErrUsernameCooldown):
		var cooldown *domainrecovery.UsernameCooldownError
		if errors.As(err, &cooldown) {
			c.JSON(http.StatusConflict, gin.H{
				"error": "username_change_cooldown",
				"next_available_at": cooldown.NextAvailableAt,
				"server_now": cooldown.ServerNow,
			})
		} else {
			c.JSON(http.StatusConflict, gin.H{"error": "username_change_cooldown"})
		}
	case errors.Is(err, appauth.ErrInvalidCurrentPassword):
		c.JSON(http.StatusUnauthorized, gin.H{"error": "invalid_current_password"})
	case errors.Is(err, appauth.ErrPasswordUnchanged):
		c.JSON(http.StatusBadRequest, gin.H{"error": "password_unchanged"})
	case errors.Is(err, domainrecovery.ErrInvalidPassword):
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_password"})
	case errors.Is(err, appauth.ErrSettingsCredentialConflict):
		c.JSON(http.StatusConflict, gin.H{"error": "credentials_changed_retry"})
	case errors.Is(err, appauth.ErrSettingsMigrationRequired):
		c.JSON(http.StatusServiceUnavailable, gin.H{"error": "account_settings_migration_required"})
	default:
		h.logger.ErrorContext(c.Request.Context(),
			"auth.account_settings.handler_failed",
			"operation", operation,
			"reason_code", "ACCOUNT_SETTINGS_REQUEST_FAILED",
		)
		c.JSON(http.StatusServiceUnavailable, gin.H{"error": "account_settings_unavailable"})
	}
}
