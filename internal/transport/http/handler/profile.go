package handler

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"io"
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
	ChangeProfilePhoto(
		ctx context.Context,
		userID string,
	) (domainprofile.ProfilePhotoCooldown, error)
	UpdateProfileLocation(
		ctx context.Context,
		userID string,
		locationLabel string,
	) (domainprofile.ProfileLocationUpdate, error)
}

const maxProfileLocationRequestBytes = 4 * 1024

type setProfileLocationRequest struct {
	LocationLabel *string `json:"location_label"`
}

type profileLocationResponse struct {
	Data domainprofile.ProfileLocationUpdate `json:"data"`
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
	engine.POST(
		"/v1/profile/photo-change",
		httpmiddleware.Authentication(h.accessTokens),
		h.ChangeProfilePhoto,
	)
	engine.PATCH(
		"/v1/profile/location",
		httpmiddleware.Authentication(h.accessTokens),
		h.SetProfileLocation,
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

// SetProfileLocation updates only the display label of the authenticated
// account. An empty label clears it. The repository enforces the 14-day
// cooldown using the database clock; coordinates and client timestamps are
// never accepted.
func (h *ProfileHandler) SetProfileLocation(c *gin.Context) {
	principal, ok := httpmiddleware.PrincipalFromContext(c)
	if !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": "unauthorized"})
		return
	}

	var request setProfileLocationRequest
	if err := decodeProfileLocationJSON(c, &request); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_request"})
		return
	}
	if request.LocationLabel == nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_request"})
		return
	}

	locationLabel, err := domainprofile.NormalizeProfileLocation(*request.LocationLabel)
	if err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_profile_location"})
		return
	}

	ctx, cancel := context.WithTimeout(c.Request.Context(), currentProfileRequestTimeout)
	defer cancel()

	updatedLocation, err := h.accounts.UpdateProfileLocation(
		ctx,
		principal.UserID,
		locationLabel,
	)
	if err != nil {
		switch {
		case errors.Is(err, context.Canceled):
			return
		case errors.Is(err, context.DeadlineExceeded):
			c.JSON(http.StatusGatewayTimeout, gin.H{"error": "request_timeout"})
			return
		case errors.Is(err, domainprofile.ErrProfileLocationCooldownActive):
			c.JSON(http.StatusTooManyRequests, gin.H{
				"error": "profile_location_cooldown_active",
				"data":  updatedLocation,
			})
			return
		case errors.Is(err, domainprofile.ErrInvalidProfileLocation):
			c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_profile_location"})
			return
		case errors.Is(err, identity.ErrUserNotFound):
			c.JSON(http.StatusNotFound, gin.H{"error": "account_not_found"})
			return
		default:
			h.logger.ErrorContext(
				ctx,
				"profile.location_update.failed",
				"component", "profile",
				"reason_code", "PROFILE_LOCATION_UPDATE_FAILED",
			)
			c.JSON(http.StatusServiceUnavailable, gin.H{"error": "profile_unavailable"})
			return
		}
	}

	c.JSON(http.StatusOK, profileLocationResponse{Data: updatedLocation})
}

func decodeProfileLocationJSON(
	c *gin.Context,
	destination any,
) error {
	limitedBody := http.MaxBytesReader(
		c.Writer,
		c.Request.Body,
		maxProfileLocationRequestBytes,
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
	if err := decoder.Decode(&trailing); err != io.EOF {
		if err == nil {
			return errors.New("request body contains multiple JSON values")
		}
		return err
	}
	return nil
}

// ChangeProfilePhoto consumes the authenticated account's server-side
// 14-day cooldown. No user ID, timestamp, or photo path is accepted.
func (h *ProfileHandler) ChangeProfilePhoto(c *gin.Context) {
	principal, ok := httpmiddleware.PrincipalFromContext(c)
	if !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": "unauthorized"})
		return
	}

	ctx, cancel := context.WithTimeout(c.Request.Context(), currentProfileRequestTimeout)
	defer cancel()

	state, err := h.accounts.ChangeProfilePhoto(ctx, principal.UserID)
	if err != nil {
		switch {
		case errors.Is(err, context.Canceled):
			return
		case errors.Is(err, context.DeadlineExceeded):
			c.JSON(http.StatusGatewayTimeout, gin.H{"error": "request_timeout"})
			return
		case errors.Is(err, domainprofile.ErrProfilePhotoCooldownActive):
			c.JSON(http.StatusTooManyRequests, gin.H{
				"error": "profile_photo_cooldown_active",
				"data":  state,
			})
			return
		case errors.Is(err, identity.ErrUserNotFound):
			c.JSON(http.StatusNotFound, gin.H{"error": "account_not_found"})
			return
		default:
			h.logger.ErrorContext(
				ctx,
				"profile.photo_change.failed",
				"component", "profile",
				"reason_code", "PROFILE_PHOTO_CHANGE_FAILED",
			)
			c.JSON(http.StatusServiceUnavailable, gin.H{"error": "profile_photo_change_unavailable"})
			return
		}
	}

	c.JSON(http.StatusOK, currentProfilePhotoChangeResponse{Data: state})
}

type currentProfilePhotoChangeResponse struct {
	Data domainprofile.ProfilePhotoCooldown `json:"data"`
}
