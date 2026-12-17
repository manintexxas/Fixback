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

	"FB/internal/domain/identity"
	domainpost "FB/internal/domain/post"
	httpmiddleware "FB/internal/transport/http/middleware"

	"github.com/gin-gonic/gin"
)

const (
	postRequestTimeout       = 5 * time.Second
	maxPostDraftRequestBytes = 24 * 1024
)

type postDraftCreator interface {
	CreateDraft(
		ctx context.Context,
		authorID string,
		clientRequestID string,
		body string,
	) (domainpost.Post, error)
}

type PostsHandler struct {
	service      postDraftCreator
	accessTokens httpmiddleware.AccessTokenVerifier
	logger       *slog.Logger
}

type createPostDraftRequest struct {
	ClientRequestID string `json:"client_request_id"`
	Body             string `json:"body"`
}

func NewPostsHandler(
	service postDraftCreator,
	accessTokens httpmiddleware.AccessTokenVerifier,
	logger *slog.Logger,
) (*PostsHandler, error) {
	if service == nil {
		return nil, errors.New("post draft service is required")
	}
	if accessTokens == nil {
		return nil, errors.New("post access token verifier is required")
	}
	if logger == nil {
		logger = slog.Default()
	}

	return &PostsHandler{
		service:      service,
		accessTokens: accessTokens,
		logger:       logger,
	}, nil
}

func (h *PostsHandler) RegisterRoutes(engine *gin.Engine) {
	engine.POST(
		"/v1/posts",
		httpmiddleware.Authentication(h.accessTokens),
		h.CreateDraft,
	)
}

// CreateDraft records an authenticated, private post entry. It deliberately
// does not accept image bytes or publish content; media intake and validation
// are separate stages of the post lifecycle.
func (h *PostsHandler) CreateDraft(c *gin.Context) {
	principal, ok := httpmiddleware.PrincipalFromContext(c)
	if !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": "unauthorized"})
		return
	}

	c.Request.Body = http.MaxBytesReader(
		c.Writer,
		c.Request.Body,
		maxPostDraftRequestBytes,
	)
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

	post, err := h.service.CreateDraft(
		ctx,
		principal.UserID,
		request.ClientRequestID,
		request.Body,
	)
	if err != nil {
		h.fail(c, ctx, err)
		return
	}

	c.JSON(http.StatusCreated, gin.H{"data": post})
}

func (h *PostsHandler) fail(c *gin.Context, ctx context.Context, err error) {
	switch {
	case errors.Is(err, domainpost.ErrInvalidRequestID):
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_client_request_id"})
	case errors.Is(err, domainpost.ErrInvalidBody):
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_post_body"})
	case errors.Is(err, domainpost.ErrBodyTooLong):
		c.JSON(http.StatusBadRequest, gin.H{"error": "post_body_too_long"})
	case errors.Is(err, domainpost.ErrIdempotencyConflict):
		c.JSON(http.StatusConflict, gin.H{"error": "idempotency_conflict"})
	case errors.Is(err, identity.ErrUserNotFound):
		c.JSON(http.StatusNotFound, gin.H{"error": "account_not_found"})
	case errors.Is(err, context.Canceled):
		return
	case errors.Is(err, context.DeadlineExceeded):
		c.JSON(http.StatusGatewayTimeout, gin.H{"error": "request_timeout"})
	default:
		h.logger.ErrorContext(
			ctx,
			"posts.draft.create_failed",
			"component", "posts",
			"reason_code", "POST_DRAFT_CREATE_FAILED",
		)
		c.JSON(http.StatusServiceUnavailable, gin.H{"error": "posts_unavailable"})
	}
}
