package handler

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"log/slog"
	"net/http"
	"strconv"
	"strings"
	"time"

	"FB/internal/domain/identity"
	domainpost "FB/internal/domain/post"
	httpmiddleware "FB/internal/transport/http/middleware"

	"github.com/gin-gonic/gin"
)

const (
	postRequestTimeout       = 10 * time.Second
	maxPostDraftRequestBytes = 24 * 1024
)

type postDraftCreator interface {
	CreateDraft(ctx context.Context, authorID, clientRequestID string, body string) (domainpost.Post, error)
}

type postLifecycleActions interface {
	Publish(ctx context.Context, authorID, postID string) (domainpost.Post, error)
	ListFeed(ctx context.Context, limit, offset int) ([]domainpost.FeedPost, error)
	OpenPostMedia(ctx context.Context, authorID, postID string) (io.ReadCloser, domainpost.MediaAsset, error)
	DiscardDraft(ctx context.Context, authorID, postID string) error
}

type postMapReader interface {
	ListMapPosts(ctx context.Context, bounds domainpost.MapBounds, status domainpost.ReportStatus, limit int) ([]domainpost.MapPost, error)
}

type PostsHandler struct {
	service      postDraftCreator
	lifecycle    postLifecycleActions
	mapReader    postMapReader
	accessTokens httpmiddleware.AccessTokenVerifier
	logger       *slog.Logger
	mode         string
}

type createPostDraftRequest struct {
	ClientRequestID string `json:"client_request_id"`
	Body            string `json:"body"`
}

func NewPostsHandler(
	service postDraftCreator,
	accessTokens httpmiddleware.AccessTokenVerifier,
	logger *slog.Logger,
	mode ...string,
) (*PostsHandler, error) {
	if service == nil {
		return nil, errors.New("post draft service is required")
	}
	if accessTokens == nil {
		return nil, errors.New("post access token verifier is required")
	}
	if len(mode) > 1 {
		return nil, errors.New("only one Posts mode may be configured")
	}
	if logger == nil {
		logger = slog.Default()
	}

	postsMode := "LIVE"
	if len(mode) == 1 {
		postsMode = normalizePostsMode(mode[0])
	}

	handler := &PostsHandler{
		service:      service,
		accessTokens: accessTokens,
		logger:       logger,
		mode:         postsMode,
	}
	if lifecycle, ok := service.(postLifecycleActions); ok {
		handler.lifecycle = lifecycle
	}
	if mapReader, ok := service.(postMapReader); ok {
		handler.mapReader = mapReader
	}
	return handler, nil
}

func normalizePostsMode(mode string) string {
	if strings.EqualFold(strings.TrimSpace(mode), "mock") {
		return "MOCK"
	}
	return "LIVE"
}

func markPostsMode(c *gin.Context, mode string) {
	c.Header("X-FIXBACK-POSTS-MODE", mode)
	if mode == "MOCK" {
		c.Header("Cache-Control", "no-store")
	}
}

func (h *PostsHandler) RegisterRoutes(engine *gin.Engine) {
	// The legacy JSON draft endpoint is retained for compatibility. Such drafts
	// have no AI assessment or media and cannot be published by this API.
	engine.POST("/v1/posts", httpmiddleware.Authentication(h.accessTokens), h.CreateDraft)
	if h.mapReader != nil {
		engine.GET("/v1/posts/map", httpmiddleware.Authentication(h.accessTokens), h.ListMapPosts)
	}
	if h.lifecycle == nil {
		return
	}
	engine.POST("/v1/posts/:id/publish", httpmiddleware.Authentication(h.accessTokens), h.Publish)
	engine.DELETE("/v1/posts/:id", httpmiddleware.Authentication(h.accessTokens), h.DiscardDraft)
	engine.GET("/v1/posts/feed", httpmiddleware.Authentication(h.accessTokens), h.ListFeed)
	engine.GET("/v1/posts/:id/media", httpmiddleware.Authentication(h.accessTokens), h.GetMedia)
}

func (h *PostsHandler) CreateDraft(c *gin.Context) {
	principal, ok := httpmiddleware.PrincipalFromContext(c)
	if !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": "unauthorized"})
		return
	}
	markPostsMode(c, h.mode)

	c.Request.Body = http.MaxBytesReader(c.Writer, c.Request.Body, maxPostDraftRequestBytes)
	decoder := json.NewDecoder(c.Request.Body)
	decoder.DisallowUnknownFields()
	var request createPostDraftRequest
	if err := decoder.Decode(&request); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_request"})
		return
	}
	if err := decoder.Decode(&struct{}{}); !errors.Is(err, io.EOF) {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_request"})
		return
	}

	request.ClientRequestID = strings.TrimSpace(request.ClientRequestID)
	ctx, cancel := context.WithTimeout(c.Request.Context(), postRequestTimeout)
	defer cancel()

	post, err := h.service.CreateDraft(ctx, principal.UserID, request.ClientRequestID, request.Body)
	if err != nil {
		h.fail(c, ctx, err)
		return
	}
	c.JSON(http.StatusCreated, gin.H{
		"data": post,
		"meta": gin.H{"posts_mode": h.mode},
	})
}

func (h *PostsHandler) Publish(c *gin.Context) {
	principal, ok := httpmiddleware.PrincipalFromContext(c)
	if !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": "unauthorized"})
		return
	}
	markPostsMode(c, h.mode)

	ctx, cancel := context.WithTimeout(c.Request.Context(), postRequestTimeout)
	defer cancel()
	post, err := h.lifecycle.Publish(ctx, principal.UserID, c.Param("id"))
	if err != nil {
		h.fail(c, ctx, err)
		return
	}
	c.JSON(http.StatusOK, gin.H{
		"data": post,
		"meta": gin.H{"posts_mode": h.mode},
	})
}

func (h *PostsHandler) DiscardDraft(c *gin.Context) {
	principal, ok := httpmiddleware.PrincipalFromContext(c)
	if !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": "unauthorized"})
		return
	}
	markPostsMode(c, h.mode)

	ctx, cancel := context.WithTimeout(c.Request.Context(), postRequestTimeout)
	defer cancel()
	if err := h.lifecycle.DiscardDraft(ctx, principal.UserID, c.Param("id")); err != nil {
		h.fail(c, ctx, err)
		return
	}
	c.Status(http.StatusNoContent)
}

func (h *PostsHandler) ListFeed(c *gin.Context) {
	if _, ok := httpmiddleware.PrincipalFromContext(c); !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": "unauthorized"})
		return
	}
	markPostsMode(c, h.mode)

	limit, offset := 20, 0
	var err error
	if raw := c.Query("limit"); raw != "" {
		limit, err = strconv.Atoi(raw)
		if err != nil || limit < 1 || limit > 50 {
			c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_limit"})
			return
		}
	}
	if raw := c.Query("offset"); raw != "" {
		offset, err = strconv.Atoi(raw)
		if err != nil || offset < 0 {
			c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_offset"})
			return
		}
	}

	ctx, cancel := context.WithTimeout(c.Request.Context(), postRequestTimeout)
	defer cancel()
	posts, err := h.lifecycle.ListFeed(ctx, limit, offset)
	if err != nil {
		h.fail(c, ctx, err)
		return
	}
	c.JSON(http.StatusOK, gin.H{
		"data": posts,
		"meta": gin.H{
			"limit":      limit,
			"offset":     offset,
			"count":      len(posts),
			"posts_mode": h.mode,
		},
	})
}

func (h *PostsHandler) ListMapPosts(c *gin.Context) {
	if _, ok := httpmiddleware.PrincipalFromContext(c); !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": "unauthorized"})
		return
	}
	if h.mapReader == nil {
		c.JSON(http.StatusServiceUnavailable, gin.H{"error": "map_unavailable"})
		return
	}
	markPostsMode(c, h.mode)
	parseBound := func(name string) (float64, bool) {
		value, err := strconv.ParseFloat(strings.TrimSpace(c.Query(name)), 64)
		return value, err == nil
	}
	west, westOK := parseBound("west")
	south, southOK := parseBound("south")
	east, eastOK := parseBound("east")
	north, northOK := parseBound("north")
	if !westOK || !southOK || !eastOK || !northOK {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_map_bounds"})
		return
	}
	bounds := domainpost.MapBounds{West: west, South: south, East: east, North: north}
	if err := bounds.Validate(); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_map_bounds"})
		return
	}
	status := domainpost.ReportStatus(strings.ToUpper(strings.TrimSpace(c.Query("status"))))
	switch status {
	case "", domainpost.ReportStatusCycle, domainpost.ReportStatusConfirmed,
		domainpost.ReportStatusFixed, domainpost.ReportStatusArchived:
	default:
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_report_status"})
		return
	}
	limit := 100
	if raw := strings.TrimSpace(c.Query("limit")); raw != "" {
		parsed, err := strconv.Atoi(raw)
		if err != nil || parsed < 1 || parsed > 200 {
			c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_limit"})
			return
		}
		limit = parsed
	}
	ctx, cancel := context.WithTimeout(c.Request.Context(), postRequestTimeout)
	defer cancel()
	items, err := h.mapReader.ListMapPosts(ctx, bounds, status, limit)
	if err != nil {
		h.fail(c, ctx, err)
		return
	}
	c.JSON(http.StatusOK, gin.H{
		"data": items,
		"meta": gin.H{"count": len(items), "limit": limit, "status": status, "posts_mode": h.mode},
	})
}

func (h *PostsHandler) GetMedia(c *gin.Context) {
	principal, ok := httpmiddleware.PrincipalFromContext(c)
	if !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": "unauthorized"})
		return
	}
	markPostsMode(c, h.mode)

	ctx, cancel := context.WithTimeout(c.Request.Context(), postRequestTimeout)
	defer cancel()
	reader, media, err := h.lifecycle.OpenPostMedia(ctx, principal.UserID, c.Param("id"))
	if err != nil {
		h.fail(c, ctx, err)
		return
	}
	defer reader.Close()

	c.Header("Content-Type", media.ContentType)
	c.Header("Content-Length", strconv.FormatInt(media.ByteSize, 10))
	if h.mode != "MOCK" {
		c.Header("Cache-Control", "private, max-age=300")
	}
	c.Header("X-Content-Type-Options", "nosniff")
	c.Status(http.StatusOK)
	if _, err := io.Copy(c.Writer, reader); err != nil {
		h.logger.WarnContext(ctx, "posts.media.stream_failed",
			"component", "posts",
			"reason_code", "POST_MEDIA_STREAM_FAILED",
		)
	}
}

func (h *PostsHandler) fail(c *gin.Context, ctx context.Context, err error) {
	var duplicate *domainpost.DuplicateActiveReportError
	switch {
	case errors.As(err, &duplicate):
		c.JSON(http.StatusConflict, gin.H{"error": "duplicate_active_report", "active_post_id": duplicate.PostID})
	case errors.Is(err, domainpost.ErrInvalidRequestID):
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_client_request_id"})
	case errors.Is(err, domainpost.ErrInvalidBody):
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_post_body"})
	case errors.Is(err, domainpost.ErrBodyTooLong):
		c.JSON(http.StatusBadRequest, gin.H{"error": "post_body_too_long"})
	case errors.Is(err, domainpost.ErrIdempotencyConflict):
		c.JSON(http.StatusConflict, gin.H{"error": "idempotency_conflict"})
	case errors.Is(err, domainpost.ErrPostNotFound):
		c.JSON(http.StatusNotFound, gin.H{"error": "post_not_found"})
	case errors.Is(err, domainpost.ErrPostNotPublishable):
		c.JSON(http.StatusConflict, gin.H{"error": "post_not_publishable"})
	case errors.Is(err, identity.ErrUserNotFound):
		c.JSON(http.StatusNotFound, gin.H{"error": "account_not_found"})
	case errors.Is(err, context.Canceled):
		return
	case errors.Is(err, context.DeadlineExceeded):
		c.JSON(http.StatusGatewayTimeout, gin.H{"error": "request_timeout"})
	default:
		h.logger.ErrorContext(ctx, "posts.request.failed",
			"component", "posts",
			"reason_code", "POST_REQUEST_FAILED",
		)
		c.JSON(http.StatusServiceUnavailable, gin.H{"error": "posts_unavailable"})
	}
}
