package handler

import (
	"encoding/json"
	"errors"
	"io"
	"log/slog"
	"net/http"

	appauth "FB/internal/application/auth"
	httpmiddleware "FB/internal/transport/http/middleware"

	"github.com/gin-gonic/gin"
)

const maxAuthRequestBytes = 16 * 1024

type AuthHandler struct {
	login        *appauth.LoginService
	sessions     *appauth.SessionService
	accessTokens httpmiddleware.AccessTokenVerifier
	logger       *slog.Logger
}

type loginRequest struct {
	Username string `json:"username"`
	Password string `json:"password"`
}

type refreshRequest struct {
	RefreshToken string `json:"refresh_token"`
}

type tokenResponse struct {
	AccessToken  string `json:"access_token"`
	RefreshToken string `json:"refresh_token"`
	TokenType    string `json:"token_type"`
	ExpiresIn    int64  `json:"expires_in"`
}

type authDataResponse struct {
	Data tokenResponse `json:"data"`
}

func NewAuthHandler(
	login *appauth.LoginService,
	sessions *appauth.SessionService,
	accessTokens httpmiddleware.AccessTokenVerifier,
	logger *slog.Logger,
) (*AuthHandler, error) {
	if login == nil {
		return nil, errors.New("login service is required")
	}
	if sessions == nil {
		return nil, errors.New("session service is required")
	}
	if accessTokens == nil {
		return nil, errors.New("access token verifier is required")
	}
	if logger == nil {
		logger = slog.Default()
	}

	return &AuthHandler{
		login:        login,
		sessions:     sessions,
		accessTokens: accessTokens,
		logger:       logger,
	}, nil
}

func (h *AuthHandler) RegisterRoutes(engine *gin.Engine) {
	engine.POST("/v1/auth/login", h.Login)
	engine.POST("/v1/auth/refresh", h.Refresh)
	engine.POST("/v1/auth/logout", h.Logout)

	engine.POST(
		"/v1/auth/logout-all",
		httpmiddleware.Authentication(h.accessTokens),
		h.LogoutAll,
	)
}

func (h *AuthHandler) Login(c *gin.Context) {
	var request loginRequest

	if err := decodeAuthJSON(c, &request); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_request"})
		return
	}

	user, err := h.login.Authenticate(
		c.Request.Context(),
		request.Username,
		request.Password,
	)
	if err != nil {
		switch {
		case errors.Is(err, appauth.ErrInvalidCredentials):
			c.JSON(
				http.StatusUnauthorized,
				gin.H{
					"error":   "invalid_credentials",
					"message": "Username or password is incorrect.",
				},
			)

		case errors.Is(err, appauth.ErrLoginUnavailable):
			c.JSON(
				http.StatusServiceUnavailable,
				gin.H{"error": "authentication_unavailable"},
			)

		default:
			h.logger.ErrorContext(
				c.Request.Context(),
				"auth.login.handler_failed",
				"reason_code", "LOGIN_UNEXPECTED_ERROR",
			)
			c.JSON(http.StatusInternalServerError, gin.H{"error": "internal_error"})
		}

		return
	}

	tokens, err := h.sessions.Start(c.Request.Context(), user.ID)
	if err != nil {
		if errors.Is(err, appauth.ErrAccountInactive) {
			c.JSON(
				http.StatusUnauthorized,
				gin.H{
					"error":   "invalid_credentials",
					"message": "Username or password is incorrect.",
				},
			)
			return
		}

		c.JSON(
			http.StatusServiceUnavailable,
			gin.H{"error": "session_unavailable"},
		)
		return
	}

	c.JSON(http.StatusOK, authDataResponse{Data: toTokenResponse(tokens)})
}

func (h *AuthHandler) Refresh(c *gin.Context) {
	var request refreshRequest

	if err := decodeAuthJSON(c, &request); err != nil || request.RefreshToken == "" {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_request"})
		return
	}

	tokens, err := h.sessions.Refresh(
		c.Request.Context(),
		request.RefreshToken,
	)
	if err != nil {
		switch {
		case errors.Is(err, appauth.ErrInvalidRefreshToken),
			errors.Is(err, appauth.ErrRefreshTokenReuse),
			errors.Is(err, appauth.ErrAccountInactive):

			c.JSON(
				http.StatusUnauthorized,
				gin.H{"error": "invalid_refresh_token"},
			)

		case errors.Is(err, appauth.ErrSessionUnavailable):
			c.JSON(
				http.StatusServiceUnavailable,
				gin.H{"error": "session_unavailable"},
			)

		default:
			h.logger.ErrorContext(
				c.Request.Context(),
				"auth.refresh.handler_failed",
				"reason_code", "REFRESH_UNEXPECTED_ERROR",
			)
			c.JSON(http.StatusInternalServerError, gin.H{"error": "internal_error"})
		}

		return
	}

	c.JSON(http.StatusOK, authDataResponse{Data: toTokenResponse(tokens)})
}

func (h *AuthHandler) Logout(c *gin.Context) {
	var request refreshRequest

	if err := decodeAuthJSON(c, &request); err != nil || request.RefreshToken == "" {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_request"})
		return
	}

	if err := h.sessions.Logout(c.Request.Context(), request.RefreshToken); err != nil {
		c.JSON(
			http.StatusServiceUnavailable,
			gin.H{"error": "session_unavailable"},
		)
		return
	}

	c.Status(http.StatusNoContent)
}

func (h *AuthHandler) LogoutAll(c *gin.Context) {
	principal, ok := httpmiddleware.PrincipalFromContext(c)
	if !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": "unauthorized"})
		return
	}

	if err := h.sessions.LogoutAll(
		c.Request.Context(),
		principal.UserID,
	); err != nil {
		c.JSON(
			http.StatusServiceUnavailable,
			gin.H{"error": "session_unavailable"},
		)
		return
	}

	c.Status(http.StatusNoContent)
}

func decodeAuthJSON(c *gin.Context, destination any) error {
	c.Request.Body = http.MaxBytesReader(
		c.Writer,
		c.Request.Body,
		maxAuthRequestBytes,
	)

	decoder := json.NewDecoder(c.Request.Body)
	decoder.DisallowUnknownFields()

	if err := decoder.Decode(destination); err != nil {
		return err
	}

	var trailing any
	if err := decoder.Decode(&trailing); !errors.Is(err, io.EOF) {
		if err == nil {
			return errors.New("request body contains multiple JSON values")
		}
		return err
	}

	return nil
}

func toTokenResponse(tokens appauth.TokenPair) tokenResponse {
	return tokenResponse{
		AccessToken:  tokens.AccessToken,
		RefreshToken: tokens.RefreshToken,
		TokenType:    tokens.TokenType,
		ExpiresIn:    tokens.ExpiresIn,
	}
}
