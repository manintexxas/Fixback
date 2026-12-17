package handler

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"strconv"
	"time"

	appNotification "FB/internal/application/notification"
	domainNotification "FB/internal/domain/notification"
	httpMiddleware "FB/internal/transport/http/middleware"

	"github.com/gin-gonic/gin"
)

type notificationService interface {
	List(context.Context, string, int) (domainNotification.Inbox, error)
	MarkRead(context.Context, string, string) error
	MarkAllRead(context.Context, string) (int64, error)
}

type NotificationHandler struct {
	service notificationService
	verifier httpMiddleware.AccessTokenVerifier
	logger *slog.Logger
}

func NewNotificationHandler(
	service notificationService,
	verifier httpMiddleware.AccessTokenVerifier,
	logger *slog.Logger,
) (*NotificationHandler, error) {
	if service == nil {
		return nil, errors.New("notification service is required")
	}
	if verifier == nil {
		return nil, errors.New("notification access token verifier is required")
	}
	if logger == nil {
		logger = slog.Default()
	}
	return &NotificationHandler{service: service, verifier: verifier, logger: logger}, nil
}

func (h *NotificationHandler) RegisterRoutes(engine *gin.Engine) {
	auth := httpMiddleware.Authentication(h.verifier)
	engine.GET("/v1/notifications", auth, h.list)
	engine.PATCH("/v1/notifications/:notificationID/read", auth, h.markRead)
	engine.PATCH("/v1/notifications/read-all", auth, h.markAllRead)
}

func (h *NotificationHandler) list(c *gin.Context) {
	principal, ok := httpMiddleware.PrincipalFromContext(c)
	if !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": "unauthorized"})
		return
	}
	limit := 20
	if raw := c.Query("limit"); raw != "" {
		parsed, err := strconv.Atoi(raw)
		if err != nil || parsed < 1 || parsed > 50 {
			c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_limit"})
			return
		}
		limit = parsed
	}

	ctx, cancel := context.WithTimeout(c.Request.Context(), 5*time.Second)
	defer cancel()
	inbox, err := h.service.List(ctx, principal.UserID, limit)
	if err != nil {
		h.fail(c, ctx, "notifications.list_failed", err)
		return
	}
	c.JSON(http.StatusOK, gin.H{"data": inbox})
}

func (h *NotificationHandler) markRead(c *gin.Context) {
	principal, ok := httpMiddleware.PrincipalFromContext(c)
	if !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": "unauthorized"})
		return
	}
	ctx, cancel := context.WithTimeout(c.Request.Context(), 5*time.Second)
	defer cancel()
	if err := h.service.MarkRead(ctx, principal.UserID, c.Param("notificationID")); err != nil {
		h.fail(c, ctx, "notifications.mark_read_failed", err)
		return
	}
	c.JSON(http.StatusOK, gin.H{"data": gin.H{"read": true}})
}

func (h *NotificationHandler) markAllRead(c *gin.Context) {
	principal, ok := httpMiddleware.PrincipalFromContext(c)
	if !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": "unauthorized"})
		return
	}
	ctx, cancel := context.WithTimeout(c.Request.Context(), 5*time.Second)
	defer cancel()
	updated, err := h.service.MarkAllRead(ctx, principal.UserID)
	if err != nil {
		h.fail(c, ctx, "notifications.mark_all_read_failed", err)
		return
	}
	c.JSON(http.StatusOK, gin.H{"data": gin.H{"updated": updated}})
}

func (h *NotificationHandler) fail(c *gin.Context, ctx context.Context, event string, err error) {
	switch {
	case errors.Is(err, domainNotification.ErrNotificationNotFound):
		c.JSON(http.StatusNotFound, gin.H{"error": "notification_not_found"})
	case errors.Is(err, context.Canceled):
		return
	case errors.Is(err, context.DeadlineExceeded):
		c.JSON(http.StatusGatewayTimeout, gin.H{"error": "request_timeout"})
	default:
		h.logger.ErrorContext(ctx, event, "component", "notification", "reason_code", "NOTIFICATION_OPERATION_FAILED")
		c.JSON(http.StatusServiceUnavailable, gin.H{"error": "notifications_unavailable"})
	}
}

var _ = appNotification.NewService
