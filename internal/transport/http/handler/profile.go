package handler

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"time"

	domainprofile "FB/internal/domain/profile"
	"FB/internal/domain/identity"
	httpmiddleware "FB/internal/transport/http/middleware"

	"github.com/gin-gonic/gin"
)

const currentProfileRequestTimeout = 5 * time.Second

type currentProfileReader interface {
	FindActiveProfileByID(
		ctx context.Context,
		userID string,
	) (domainprofile.CurrentProfile, error)
}

type ProfileHandler struct {
	accounts     currentProfileReader
	accessTokens httpmiddleware.AccessTokenVerifier
	logger       *slog.Logger
}

type currentProfileResponse struct {
	Data domainprofile.CurrentProfile `json:"data"`
}

func NewProfileHandler(
	accounts currentProfileReader,
	accessTokens httpmiddleware.AccessTokenVerifier,
	logger *slog.Logger,
) (*ProfileHandler, error) {
	if accounts == nil {
		return nil, errors.New("profile account reader is required")
	}
	if accessTokens == nil {
		return nil, errors.New("profile access token verifier is required")
	}
	if logger == nil {
		logger = slog.Default()
	}

	return &ProfileHandler{
		accounts:     accounts,
		accessTokens: accessTokens,
		logger:       logger,
	}, nil
}

func (h *ProfileHandler) RegisterRoutes(engine *gin.Engine) {
	engine.GET(
		"/v1/profile/me",
		httpmiddleware.Authentication(h.accessTokens),
		h.CurrentAccount,
	)
}

// CurrentAccount resolves identity from the verified principal and reads all
// Profile data by that stable user ID. The client cannot choose another user.
func (h *ProfileHandler) CurrentAccount(c *gin.Context) {
	principal, ok := httpmiddleware.PrincipalFromContext(c)
	if !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": "unauthorized"})
		return
	}

	ctx, cancel := context.WithTimeout(
		c.Request.Context(),
		currentProfileRequestTimeout,
	)
	defer cancel()

	account, err := h.accounts.FindActiveProfileByID(ctx, principal.UserID)
	if err != nil {
		switch {
		case errors.Is(err, context.Canceled):
			return

		case errors.Is(err, context.DeadlineExceeded):
			c.JSON(http.StatusGatewayTimeout, gin.H{"error": "request_timeout"})
			return

		case errors.Is(err, identity.ErrUserNotFound):
			c.JSON(http.StatusNotFound, gin.H{"error": "account_not_found"})
			return

		default:
			h.logger.ErrorContext(
				ctx,
				"profile.current_account.read_failed",
				"component", "profile",
				"reason_code", "CURRENT_ACCOUNT_READ_FAILED",
			)
			c.JSON(
				http.StatusServiceUnavailable,
				gin.H{"error": "profile_unavailable"},
			)
			return
		}
	}

	c.JSON(http.StatusOK, currentProfileResponse{Data: account})
}
