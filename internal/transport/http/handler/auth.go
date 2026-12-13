package handler

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"io"
	"log/slog"
	"math"
	"net"
	"net/http"
	"strconv"
	"time"

	appauth "FB/internal/application/auth"
	"FB/internal/domain/identity"
	httpmiddleware "FB/internal/transport/http/middleware"

	"github.com/gin-gonic/gin"
)

const (
	maxAuthRequestBytes       = 16 * 1024
	defaultAuthRequestTimeout = 8 * time.Second
	unreturnedSessionTimeout  = 2 * time.Second
)

type loginAuthenticator interface {
	Authenticate(
		ctx context.Context,
		username string,
		plainPassword string,
	) (identity.User, error)
}

type sessionManager interface {
	Start(ctx context.Context, userID string) (appauth.TokenPair, error)

	Refresh(
		ctx context.Context,
		refreshToken string,
	) (appauth.TokenPair, error)

	Logout(ctx context.Context, refreshToken string) error

	LogoutAll(ctx context.Context, userID string) error
}

type loginHTTPMetrics interface {
	RecordLoginHTTPRequest(statusCode int, duration time.Duration)
}

type authRequestLifecycleMetrics interface {
	RecordAuthRequestTimeout()
	RecordAuthRequestCanceled()
}

type AuthHandler struct {
	login          loginAuthenticator
	sessions       sessionManager
	accessTokens   httpmiddleware.AccessTokenVerifier
	loginLimiter   appauth.LoginRateLimiter
	httpMetrics    loginHTTPMetrics
	logger         *slog.Logger
	requestTimeout time.Duration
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
	login loginAuthenticator,
	sessions sessionManager,
	accessTokens httpmiddleware.AccessTokenVerifier,
	loginLimiter appauth.LoginRateLimiter,
	httpMetrics loginHTTPMetrics,
	logger *slog.Logger,
	requestTimeouts ...time.Duration,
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
	if loginLimiter == nil {
		return nil, errors.New("login rate limiter is required")
	}
	if logger == nil {
		logger = slog.Default()
	}

	if len(requestTimeouts) > 1 {
		return nil, errors.New("only one auth request timeout may be configured")
	}

	requestTimeout := defaultAuthRequestTimeout
	if len(requestTimeouts) == 1 {
		requestTimeout = requestTimeouts[0]
	}

	if requestTimeout <= 0 {
		return nil, errors.New("auth request timeout must be positive")
	}

	return &AuthHandler{
		login:          login,
		sessions:       sessions,
		accessTokens:   accessTokens,
		loginLimiter:   loginLimiter,
		httpMetrics:    httpMetrics,
		logger:         logger,
		requestTimeout: requestTimeout,
	}, nil
}

func (h *AuthHandler) RegisterRoutes(engine *gin.Engine) {
	timeout := h.requestTimeoutMiddleware()

	engine.POST("/v1/auth/login", timeout, h.Login)
	engine.POST("/v1/auth/refresh", timeout, h.Refresh)
	engine.POST("/v1/auth/logout", timeout, h.Logout)

	engine.POST(
		"/v1/auth/logout-all",
		timeout,
		httpmiddleware.Authentication(h.accessTokens),
		h.LogoutAll,
	)
}

func (h *AuthHandler) requestTimeoutMiddleware() gin.HandlerFunc {
	return func(c *gin.Context) {
		ctx, cancel := context.WithTimeout(
			c.Request.Context(),
			h.requestTimeout,
		)
		defer cancel()

		c.Request = c.Request.WithContext(ctx)
		c.Next()

		h.recordRequestLifecycle(ctx)

		if errors.Is(ctx.Err(), context.DeadlineExceeded) &&
			!c.Writer.Written() {
			c.JSON(
				http.StatusGatewayTimeout,
				gin.H{"error": "request_timeout"},
			)
		}
	}
}

func (h *AuthHandler) recordRequestLifecycle(ctx context.Context) {
	if h.httpMetrics == nil {
		return
	}

	metrics, ok := h.httpMetrics.(authRequestLifecycleMetrics)
	if !ok {
		return
	}

	switch {
	case errors.Is(ctx.Err(), context.DeadlineExceeded):
		metrics.RecordAuthRequestTimeout()

	case errors.Is(ctx.Err(), context.Canceled):
		metrics.RecordAuthRequestCanceled()
	}
}

func (h *AuthHandler) handleRequestFailure(
	c *gin.Context,
	operationErr error,
) bool {
	requestErr := c.Request.Context().Err()

	switch {
	case errors.Is(requestErr, context.Canceled):
		// The client has disconnected or the parent request was canceled.
		// Do not attempt to write a response to a canceled request.
		return true

	case errors.Is(requestErr, context.DeadlineExceeded):
		c.JSON(
			http.StatusGatewayTimeout,
			gin.H{"error": "request_timeout"},
		)
		return true

	case errors.Is(operationErr, context.Canceled),
		errors.Is(operationErr, context.DeadlineExceeded):
		// A dependency canceled or timed out while the HTTP request itself
		// is still active.
		c.JSON(
			http.StatusServiceUnavailable,
			gin.H{"error": "authentication_temporarily_unavailable"},
		)
		return true
	}

	return false
}

func (h *AuthHandler) handleBodyReadFailure(
	c *gin.Context,
	readErr error,
) bool {
	requestErr := c.Request.Context().Err()
	if errors.Is(requestErr, context.Canceled) {
		return true
	}
	if errors.Is(requestErr, context.DeadlineExceeded) {
		return h.handleRequestFailure(c, readErr)
	}

	var networkErr net.Error
	if errors.As(readErr, &networkErr) && networkErr.Timeout() {
		c.JSON(
			http.StatusRequestTimeout,
			gin.H{"error": "request_timeout"},
		)
		return true
	}

	return h.handleRequestFailure(c, readErr)
}

func (h *AuthHandler) revokeUnreturnedSession(
	requestContext context.Context,
	refreshToken string,
) {
	if refreshToken == "" {
		return
	}

	cleanupContext, cancel := context.WithTimeout(
		context.WithoutCancel(requestContext),
		unreturnedSessionTimeout,
	)
	defer cancel()

	if err := h.sessions.Logout(cleanupContext, refreshToken); err != nil {
		h.logger.ErrorContext(
			cleanupContext,
			"auth.session.unreturned_session_revoke_failed",
			"component", "authentication",
			"reason_code", "UNRETURNED_SESSION_REVOKE_FAILED",
		)
	}
}

func (h *AuthHandler) Login(c *gin.Context) {
	started := time.Now()

	defer func() {
		if h.httpMetrics == nil {
			return
		}

		statusCode := c.Writer.Status()

		switch {
		case errors.Is(c.Request.Context().Err(), context.Canceled):
			// Internal-only marker. This is not an HTTP response status.
			statusCode = 499

		case errors.Is(c.Request.Context().Err(), context.DeadlineExceeded):
			statusCode = http.StatusGatewayTimeout
		}

		h.httpMetrics.RecordLoginHTTPRequest(
			statusCode,
			time.Since(started),
		)
	}()

	var request loginRequest

	if err := decodeAuthJSON(c, &request); err != nil {
		if h.handleBodyReadFailure(c, err) {
			return
		}

		c.JSON(
			http.StatusBadRequest,
			gin.H{"error": "invalid_request"},
		)
		return
	}

	if h.handleRequestFailure(c, nil) {
		return
	}

	clientIP, err := appauth.ClientIPFromRemoteAddr(
		c.Request.RemoteAddr,
	)
	if err != nil {
		h.logger.ErrorContext(
			c.Request.Context(),
			"auth.login.client_ip_unavailable",
			"component", "authentication",
			"reason_code", "CLIENT_IP_INVALID",
		)

		c.JSON(
			http.StatusServiceUnavailable,
			gin.H{"error": "authentication_temporarily_unavailable"},
		)
		return
	}

	reservation, decision, err := h.loginLimiter.Begin(
		clientIP,
		request.Username,
	)
	if err != nil {
		if h.handleRequestFailure(c, err) {
			return
		}

		h.logger.ErrorContext(
			c.Request.Context(),
			"auth.login.rate_limiter_unavailable",
			"component", "authentication",
			"reason_code", "RATE_LIMITER_UNAVAILABLE",
		)

		c.JSON(
			http.StatusServiceUnavailable,
			gin.H{"error": "authentication_temporarily_unavailable"},
		)
		return
	}

	if !decision.Allowed {
		if h.handleRequestFailure(c, nil) {
			return
		}

		writeRateLimitResponse(c, decision)
		return
	}

	if reservation == nil {
		h.logger.ErrorContext(
			c.Request.Context(),
			"auth.login.reservation_missing",
			"component", "authentication",
			"reason_code", "RATE_LIMITER_RESERVATION_MISSING",
		)

		c.JSON(
			http.StatusServiceUnavailable,
			gin.H{"error": "authentication_temporarily_unavailable"},
		)
		return
	}

	attemptCompleted := false

	defer func() {
		if attemptCompleted {
			return
		}

		_, completeErr := reservation.Complete(
			appauth.LoginAttemptInternalFailure,
		)
		if completeErr != nil {
			h.logger.Error(
				"auth.login.rate_limiter_reservation_release_failed",
				"component", "authentication",
				"reason_code", "RATE_LIMITER_RELEASE_FAILED",
			)
		}
	}()

	if h.handleRequestFailure(c, nil) {
		return
	}

	user, err := h.login.Authenticate(
		c.Request.Context(),
		request.Username,
		request.Password,
	)

	if h.handleRequestFailure(c, err) {
		return
	}

	if err != nil {
		switch {
		case errors.Is(err, appauth.ErrInvalidCredentials):
			decision, completeErr := reservation.Complete(
				appauth.LoginAttemptInvalid,
			)
			attemptCompleted = true

			if completeErr != nil {
				h.logger.Error(
					"auth.login.rate_limiter_completion_failed",
					"component", "authentication",
					"reason_code", "RATE_LIMITER_COMPLETION_FAILED",
				)

				c.JSON(
					http.StatusServiceUnavailable,
					gin.H{"error": "authentication_temporarily_unavailable"},
				)
				return
			}

			if !decision.Allowed {
				writeRateLimitResponse(c, decision)
				return
			}

			c.JSON(
				http.StatusUnauthorized,
				gin.H{
					"error":   "invalid_credentials",
					"message": "Username or password is incorrect.",
				},
			)

		case errors.Is(err, appauth.ErrLoginUnavailable):
			_, completeErr := reservation.Complete(
				appauth.LoginAttemptInternalFailure,
			)
			attemptCompleted = true

			if completeErr != nil {
				h.logger.Error(
					"auth.login.rate_limiter_completion_failed",
					"component", "authentication",
					"reason_code", "RATE_LIMITER_COMPLETION_FAILED",
				)
			}

			c.JSON(
				http.StatusServiceUnavailable,
				gin.H{"error": "authentication_unavailable"},
			)

		default:
			_, completeErr := reservation.Complete(
				appauth.LoginAttemptInternalFailure,
			)
			attemptCompleted = true

			if completeErr != nil {
				h.logger.Error(
					"auth.login.rate_limiter_completion_failed",
					"component", "authentication",
					"reason_code", "RATE_LIMITER_COMPLETION_FAILED",
				)
			}

			h.logger.ErrorContext(
				c.Request.Context(),
				"auth.login.handler_failed",
				"component", "authentication",
				"reason_code", "LOGIN_UNEXPECTED_ERROR",
			)

			c.JSON(
				http.StatusInternalServerError,
				gin.H{"error": "internal_error"},
			)
		}

		return
	}

	_, completeErr := reservation.Complete(
		appauth.LoginAttemptSuccess,
	)
	attemptCompleted = true

	if completeErr != nil {
		h.logger.ErrorContext(
			c.Request.Context(),
			"auth.login.rate_limiter_completion_failed",
			"component", "authentication",
			"reason_code", "RATE_LIMITER_COMPLETION_FAILED",
		)

		c.JSON(
			http.StatusServiceUnavailable,
			gin.H{"error": "authentication_temporarily_unavailable"},
		)
		return
	}

	tokens, err := h.sessions.Start(c.Request.Context(), user.ID)
	if h.handleRequestFailure(c, err) {
		if err == nil {
			h.revokeUnreturnedSession(
				c.Request.Context(),
				tokens.RefreshToken,
			)
		}
		return
	}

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

	c.JSON(
		http.StatusOK,
		authDataResponse{Data: toTokenResponse(tokens)},
	)
}

func writeRateLimitResponse(
	c *gin.Context,
	decision appauth.LoginRateLimitDecision,
) {
	seconds := int64(math.Ceil(decision.RetryAfter.Seconds()))

	if seconds < 1 {
		seconds = 1
	}

	c.Header(
		"Retry-After",
		strconv.FormatInt(seconds, 10),
	)

	c.JSON(
		http.StatusTooManyRequests,
		gin.H{
			"error":               "too_many_requests",
			"retry_after_seconds": seconds,
		},
	)
}

func (h *AuthHandler) Refresh(c *gin.Context) {
	var request refreshRequest

	if err := decodeAuthJSON(c, &request); err != nil {
		if h.handleBodyReadFailure(c, err) {
			return
		}

		c.JSON(
			http.StatusBadRequest,
			gin.H{"error": "invalid_request"},
		)
		return
	}

	if request.RefreshToken == "" {
		c.JSON(
			http.StatusBadRequest,
			gin.H{"error": "invalid_request"},
		)
		return
	}

	if h.handleRequestFailure(c, nil) {
		return
	}

	tokens, err := h.sessions.Refresh(
		c.Request.Context(),
		request.RefreshToken,
	)
	if h.handleRequestFailure(c, err) {
		if err == nil {
			h.revokeUnreturnedSession(
				c.Request.Context(),
				tokens.RefreshToken,
			)
		}
		return
	}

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
				"component", "authentication",
				"reason_code", "REFRESH_UNEXPECTED_ERROR",
			)

			c.JSON(
				http.StatusInternalServerError,
				gin.H{"error": "internal_error"},
			)
		}

		return
	}

	c.JSON(
		http.StatusOK,
		authDataResponse{Data: toTokenResponse(tokens)},
	)
}

func (h *AuthHandler) Logout(c *gin.Context) {
	var request refreshRequest

	if err := decodeAuthJSON(c, &request); err != nil {
		if h.handleBodyReadFailure(c, err) {
			return
		}

		c.JSON(
			http.StatusBadRequest,
			gin.H{"error": "invalid_request"},
		)
		return
	}

	if request.RefreshToken == "" {
		c.JSON(
			http.StatusBadRequest,
			gin.H{"error": "invalid_request"},
		)
		return
	}

	if h.handleRequestFailure(c, nil) {
		return
	}

	if err := h.sessions.Logout(
		c.Request.Context(),
		request.RefreshToken,
	); err != nil {
		if h.handleRequestFailure(c, err) {
			return
		}

		c.JSON(
			http.StatusServiceUnavailable,
			gin.H{"error": "session_unavailable"},
		)
		return
	}

	if h.handleRequestFailure(c, nil) {
		return
	}

	c.Status(http.StatusNoContent)
}

func (h *AuthHandler) LogoutAll(c *gin.Context) {
	if h.handleRequestFailure(c, nil) {
		return
	}

	principal, ok := httpmiddleware.PrincipalFromContext(c)
	if !ok {
		c.JSON(
			http.StatusUnauthorized,
			gin.H{"error": "unauthorized"},
		)
		return
	}

	if err := h.sessions.LogoutAll(
		c.Request.Context(),
		principal.UserID,
	); err != nil {
		if h.handleRequestFailure(c, err) {
			return
		}

		c.JSON(
			http.StatusServiceUnavailable,
			gin.H{"error": "session_unavailable"},
		)
		return
	}

	if h.handleRequestFailure(c, nil) {
		return
	}

	c.Status(http.StatusNoContent)
}

func decodeAuthJSON(
	c *gin.Context,
	destination any,
) error {
	limitedBody := http.MaxBytesReader(
		c.Writer,
		c.Request.Body,
		maxAuthRequestBytes,
	)

	rawBody, err := io.ReadAll(limitedBody)
	if err != nil {
		return err
	}

	if err := rejectDuplicateJSONKeys(rawBody); err != nil {
		return err
	}

	decoder := json.NewDecoder(bytes.NewReader(rawBody))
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
