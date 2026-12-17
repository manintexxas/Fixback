package handler

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"log/slog"
	"net/http"
	"strings"
	"time"

	appsocial "FB/internal/application/social"
	domainsocial "FB/internal/domain/social"
	httpmiddleware "FB/internal/transport/http/middleware"

	"github.com/gin-gonic/gin"
)

const (
	socialRequestTimeout = 5 * time.Second
	maxSocialCommentBody = 4 * 1024
)

type socialActions interface {
	Interactions(context.Context, string, string) (domainsocial.Interactions, error)
	SetLike(context.Context, string, string, bool) (domainsocial.Interactions, error)
	Comments(context.Context, string, string) ([]domainsocial.Comment, error)
	AddComment(context.Context, string, string, string) (domainsocial.Comment, error)
	Share(context.Context, string, string) (domainsocial.Interactions, error)
	Profile(context.Context, string, string) (domainsocial.PublicProfile, error)
	SetConnection(context.Context, string, string, bool) (domainsocial.ConnectionState, error)
}

type SocialHandler struct {
	service      socialActions
	accessTokens httpmiddleware.AccessTokenVerifier
	logger       *slog.Logger
}

type createSocialCommentRequest struct {
	Message string `json:"message"`
}

func NewSocialHandler(service socialActions, accessTokens httpmiddleware.AccessTokenVerifier, logger *slog.Logger) (*SocialHandler, error) {
	if service == nil {
		return nil, errors.New("social service is required")
	}
	if accessTokens == nil {
		return nil, errors.New("social access token verifier is required")
	}
	if logger == nil {
		logger = slog.Default()
	}
	return &SocialHandler{service: service, accessTokens: accessTokens, logger: logger}, nil
}

func (h *SocialHandler) RegisterRoutes(engine *gin.Engine) {
	auth := httpmiddleware.Authentication(h.accessTokens)
	engine.GET("/v1/posts/:id/interactions", auth, h.interactions)
	engine.POST("/v1/posts/:id/like", auth, h.like)
	engine.DELETE("/v1/posts/:id/like", auth, h.unlike)
	engine.GET("/v1/posts/:id/comments", auth, h.comments)
	engine.POST("/v1/posts/:id/comments", auth, h.addComment)
	engine.POST("/v1/posts/:id/share", auth, h.share)
	engine.GET("/v1/users/:username/profile", auth, h.profile)
	engine.POST("/v1/users/:username/connections", auth, h.connect)
	engine.DELETE("/v1/users/:username/connections", auth, h.disconnect)
}

func (h *SocialHandler) interactions(c *gin.Context) {
	userID, ok := socialPrincipal(c)
	if !ok { c.JSON(http.StatusUnauthorized, gin.H{"error":"unauthorized"}); return }
	ctx, cancel := context.WithTimeout(c.Request.Context(), socialRequestTimeout)
	defer cancel()
	result, err := h.service.Interactions(ctx, userID, c.Param("id"))
	if h.respondError(c, ctx, err, "social.interactions.failed") { return }
	c.JSON(http.StatusOK, gin.H{"data": result})
}

func (h *SocialHandler) like(c *gin.Context) { h.setLike(c, true) }
func (h *SocialHandler) unlike(c *gin.Context) { h.setLike(c, false) }

func (h *SocialHandler) setLike(c *gin.Context, liked bool) {
	userID, ok := socialPrincipal(c)
	if !ok { c.JSON(http.StatusUnauthorized, gin.H{"error":"unauthorized"}); return }
	ctx, cancel := context.WithTimeout(c.Request.Context(), socialRequestTimeout)
	defer cancel()
	result, err := h.service.SetLike(ctx, userID, c.Param("id"), liked)
	if h.respondError(c, ctx, err, "social.like.failed") { return }
	c.JSON(http.StatusOK, gin.H{"data": result})
}

func (h *SocialHandler) comments(c *gin.Context) {
	userID, ok := socialPrincipal(c)
	if !ok { c.JSON(http.StatusUnauthorized, gin.H{"error":"unauthorized"}); return }
	ctx, cancel := context.WithTimeout(c.Request.Context(), socialRequestTimeout)
	defer cancel()
	result, err := h.service.Comments(ctx, userID, c.Param("id"))
	if h.respondError(c, ctx, err, "social.comments.failed") { return }
	c.JSON(http.StatusOK, gin.H{"data": result})
}

func (h *SocialHandler) addComment(c *gin.Context) {
	userID, ok := socialPrincipal(c)
	if !ok { c.JSON(http.StatusUnauthorized, gin.H{"error":"unauthorized"}); return }
	request := createSocialCommentRequest{}
	limited := http.MaxBytesReader(c.Writer, c.Request.Body, maxSocialCommentBody)
	decoder := json.NewDecoder(limited)
	decoder.DisallowUnknownFields()
	if err := decoder.Decode(&request); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error":"invalid_comment"})
		return
	}
	if err := decoder.Decode(&struct{}{}); !errors.Is(err, io.EOF) {
		c.JSON(http.StatusBadRequest, gin.H{"error":"invalid_comment"})
		return
	}
	ctx, cancel := context.WithTimeout(c.Request.Context(), socialRequestTimeout)
	defer cancel()
	result, err := h.service.AddComment(ctx, userID, c.Param("id"), request.Message)
	if h.respondError(c, ctx, err, "social.comment_create.failed") { return }
	c.JSON(http.StatusCreated, gin.H{"data": result})
}

func (h *SocialHandler) share(c *gin.Context) {
	userID, ok := socialPrincipal(c)
	if !ok { c.JSON(http.StatusUnauthorized, gin.H{"error":"unauthorized"}); return }
	ctx, cancel := context.WithTimeout(c.Request.Context(), socialRequestTimeout)
	defer cancel()
	result, err := h.service.Share(ctx, userID, c.Param("id"))
	if h.respondError(c, ctx, err, "social.share.failed") { return }
	c.JSON(http.StatusOK, gin.H{"data": result})
}

func (h *SocialHandler) profile(c *gin.Context) {
	userID, ok := socialPrincipal(c)
	if !ok { c.JSON(http.StatusUnauthorized, gin.H{"error":"unauthorized"}); return }
	ctx, cancel := context.WithTimeout(c.Request.Context(), socialRequestTimeout)
	defer cancel()
	result, err := h.service.Profile(ctx, userID, c.Param("username"))
	if h.respondError(c, ctx, err, "social.profile.failed") { return }
	c.JSON(http.StatusOK, gin.H{"data": result})
}

func (h *SocialHandler) connect(c *gin.Context) { h.setConnection(c, true) }
func (h *SocialHandler) disconnect(c *gin.Context) { h.setConnection(c, false) }

func (h *SocialHandler) setConnection(c *gin.Context, connected bool) {
	userID, ok := socialPrincipal(c)
	if !ok { c.JSON(http.StatusUnauthorized, gin.H{"error":"unauthorized"}); return }
	ctx, cancel := context.WithTimeout(c.Request.Context(), socialRequestTimeout)
	defer cancel()
	state, err := h.service.SetConnection(ctx, userID, c.Param("username"), connected)
	if h.respondError(c, ctx, err, "social.connection.failed") { return }
	c.JSON(http.StatusOK, gin.H{"data": gin.H{"connection_state": state}})
}

func socialPrincipal(c *gin.Context) (string, bool) {
	principal, ok := httpmiddleware.PrincipalFromContext(c)
	if !ok || strings.TrimSpace(principal.UserID) == "" { return "", false }
	return principal.UserID, true
}

func (h *SocialHandler) respondError(c *gin.Context, ctx context.Context, err error, event string) bool {
	if err == nil { return false }
	switch {
	case errors.Is(err, domainsocial.ErrPostNotFound):
		c.JSON(http.StatusNotFound, gin.H{"error":"post_not_found"})
	case errors.Is(err, domainsocial.ErrProfileNotFound):
		c.JSON(http.StatusNotFound, gin.H{"error":"profile_not_found"})
	case errors.Is(err, domainsocial.ErrInvalidPostID),
		errors.Is(err, domainsocial.ErrInvalidUsername),
		errors.Is(err, domainsocial.ErrInvalidComment):
		c.JSON(http.StatusBadRequest, gin.H{"error":"invalid_request"})
	case errors.Is(err, context.Canceled):
		return true
	case errors.Is(err, context.DeadlineExceeded):
		c.JSON(http.StatusGatewayTimeout, gin.H{"error":"request_timeout"})
	default:
		h.logger.ErrorContext(ctx, event, "component", "social", "reason_code", "SOCIAL_OPERATION_FAILED")
		c.JSON(http.StatusServiceUnavailable, gin.H{"error":"social_unavailable"})
	}
	return true
}

var _ socialActions = (*appsocial.Service)(nil)
