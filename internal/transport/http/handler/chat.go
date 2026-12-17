package handler

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"io"
	"log/slog"
	"net/http"
	"strconv"
	"strings"
	"time"

	domainchat "FB/internal/domain/chat"
	httpmiddleware "FB/internal/transport/http/middleware"

	"github.com/gin-gonic/gin"
)

const (
	chatRequestTimeout = 5 * time.Second
	maxChatRequestBytes = 16 * 1024
	defaultChatPageSize = 20
)

type chatService interface {
	FindRecipients(ctx context.Context, userID, query string) ([]domainchat.Recipient, error)
	FindConnectionRecipients(ctx context.Context, userID, query string) ([]domainchat.ConnectionCandidate, error)
	CreateOrGetDirectConversation(ctx context.Context, userID, participantID string) (domainchat.Conversation, error)
	ListConversations(ctx context.Context, userID string, before *domainchat.Cursor, limit int) ([]domainchat.Conversation, *domainchat.Cursor, error)
	ListMessages(ctx context.Context, userID, conversationID string, before *domainchat.Cursor, limit int) ([]domainchat.Message, *domainchat.Cursor, error)
	SendMessage(ctx context.Context, userID, conversationID, clientMessageID, body string) (domainchat.Message, error)
	MarkConversationRead(ctx context.Context, userID, conversationID string, throughSequence int64) error
	RequestConnection(ctx context.Context, requesterID, recipientID string) (domainchat.Connection, error)
	AcceptConnection(ctx context.Context, userID, connectionID string) (domainchat.Connection, error)
	DeclineConnection(ctx context.Context, userID, connectionID string) error
	DisconnectConnection(ctx context.Context, userID, connectionID string) error
}

type ChatHandler struct {
	service chatService
	accessTokens httpmiddleware.AccessTokenVerifier
	logger *slog.Logger
}

type createConnectionRequest struct {
	RecipientID string "json:\"recipient_id\""
}

type createDirectConversationRequest struct {
	ParticipantID string "json:\"participant_id\""
}

type sendChatMessageRequest struct {
	ClientMessageID string "json:\"client_message_id\""
	Body string "json:\"body\""
}

type markChatReadRequest struct {
	ThroughSequence int64 "json:\"through_sequence\""
}

func NewChatHandler(service chatService, accessTokens httpmiddleware.AccessTokenVerifier, logger *slog.Logger) (*ChatHandler, error) {
	if service == nil {
		return nil, errors.New("chat service is required")
	}
	if accessTokens == nil {
		return nil, errors.New("chat access token verifier is required")
	}
	if logger == nil {
		logger = slog.Default()
	}
	return &ChatHandler{service: service, accessTokens: accessTokens, logger: logger}, nil
}

// RegisterRoutes remains separate from the shared API entry point until the
// final integration stage.
func (h *ChatHandler) RegisterRoutes(engine *gin.Engine) {
	auth := httpmiddleware.Authentication(h.accessTokens)
	engine.GET("/v1/chat/recipients", auth, h.FindRecipients)
	engine.GET("/v1/connections/recipients", auth, h.FindConnectionRecipients)
	engine.POST("/v1/connections/requests", auth, h.RequestConnection)
	engine.POST("/v1/connections/:connectionID/accept", auth, h.AcceptConnection)
	engine.POST("/v1/connections/:connectionID/decline", auth, h.DeclineConnection)
	engine.DELETE("/v1/connections/:connectionID", auth, h.DisconnectConnection)
	engine.POST("/v1/chat/conversations", auth, h.CreateDirectConversation)
	engine.GET("/v1/chat/conversations", auth, h.ListConversations)
	engine.GET("/v1/chat/conversations/:conversationID/messages", auth, h.ListMessages)
	engine.POST("/v1/chat/conversations/:conversationID/messages", auth, h.SendMessage)
	engine.POST("/v1/chat/conversations/:conversationID/read", auth, h.MarkConversationRead)
}



func (h *ChatHandler) FindConnectionRecipients(c *gin.Context) {
	principal, ok := httpmiddleware.PrincipalFromContext(c)
	if !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": "unauthorized"})
		return
	}
	ctx, cancel := context.WithTimeout(c.Request.Context(), chatRequestTimeout)
	defer cancel()
	items, err := h.service.FindConnectionRecipients(ctx, principal.UserID, c.Query("q"))
	if err != nil {
		h.fail(c, ctx, err)
		return
	}
	c.JSON(http.StatusOK, gin.H{"data": items})
}

func (h *ChatHandler) RequestConnection(c *gin.Context) {
	principal, ok := httpmiddleware.PrincipalFromContext(c)
	if !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": "unauthorized"})
		return
	}
	var request createConnectionRequest
	if err := decodeChatJSON(c, &request); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_request"})
		return
	}
	ctx, cancel := context.WithTimeout(c.Request.Context(), chatRequestTimeout)
	defer cancel()
	item, err := h.service.RequestConnection(ctx, principal.UserID, request.RecipientID)
	if err != nil {
		h.fail(c, ctx, err)
		return
	}
	c.JSON(http.StatusCreated, gin.H{"data": item})
}

func (h *ChatHandler) AcceptConnection(c *gin.Context) {
	principal, ok := httpmiddleware.PrincipalFromContext(c)
	if !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": "unauthorized"})
		return
	}
	ctx, cancel := context.WithTimeout(c.Request.Context(), chatRequestTimeout)
	defer cancel()
	item, err := h.service.AcceptConnection(ctx, principal.UserID, c.Param("connectionID"))
	if err != nil {
		h.fail(c, ctx, err)
		return
	}
	c.JSON(http.StatusOK, gin.H{"data": item})
}

func (h *ChatHandler) DeclineConnection(c *gin.Context) {
	principal, ok := httpmiddleware.PrincipalFromContext(c)
	if !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": "unauthorized"})
		return
	}
	ctx, cancel := context.WithTimeout(c.Request.Context(), chatRequestTimeout)
	defer cancel()
	if err := h.service.DeclineConnection(ctx, principal.UserID, c.Param("connectionID")); err != nil {
		h.fail(c, ctx, err)
		return
	}
	c.Status(http.StatusNoContent)
}

func (h *ChatHandler) DisconnectConnection(c *gin.Context) {
	principal, ok := httpmiddleware.PrincipalFromContext(c)
	if !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": "unauthorized"})
		return
	}
	ctx, cancel := context.WithTimeout(c.Request.Context(), chatRequestTimeout)
	defer cancel()
	if err := h.service.DisconnectConnection(ctx, principal.UserID, c.Param("connectionID")); err != nil {
		h.fail(c, ctx, err)
		return
	}
	c.Status(http.StatusNoContent)
}

func (h *ChatHandler) FindRecipients(c *gin.Context) {
	principal, ok := httpmiddleware.PrincipalFromContext(c)
	if !ok { c.JSON(http.StatusUnauthorized, gin.H{"error":"unauthorized"}); return }
	ctx, cancel := context.WithTimeout(c.Request.Context(), chatRequestTimeout)
	defer cancel()
	items, err := h.service.FindRecipients(ctx, principal.UserID, c.Query("q"))
	if err != nil { h.fail(c, ctx, err); return }
	c.JSON(http.StatusOK, gin.H{"data":items})
}

func (h *ChatHandler) CreateDirectConversation(c *gin.Context) {
	principal, ok := httpmiddleware.PrincipalFromContext(c)
	if !ok { c.JSON(http.StatusUnauthorized, gin.H{"error":"unauthorized"}); return }
	var request createDirectConversationRequest
	if err := decodeChatJSON(c, &request); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error":"invalid_request"}); return
	}
	ctx, cancel := context.WithTimeout(c.Request.Context(), chatRequestTimeout)
	defer cancel()
	item, err := h.service.CreateOrGetDirectConversation(ctx, principal.UserID, request.ParticipantID)
	if err != nil { h.fail(c, ctx, err); return }
	c.JSON(http.StatusOK, gin.H{"data":item})
}

func (h *ChatHandler) ListConversations(c *gin.Context) {
	principal, ok := httpmiddleware.PrincipalFromContext(c)
	if !ok { c.JSON(http.StatusUnauthorized, gin.H{"error":"unauthorized"}); return }
	before, err := decodeChatCursor(c.Query("cursor"))
	if err != nil { c.JSON(http.StatusBadRequest, gin.H{"error":"invalid_cursor"}); return }
	ctx, cancel := context.WithTimeout(c.Request.Context(), chatRequestTimeout)
	defer cancel()
	items, next, err := h.service.ListConversations(ctx, principal.UserID, before, parseChatPageSize(c.Query("limit")))
	if err != nil { h.fail(c, ctx, err); return }
	c.JSON(http.StatusOK, gin.H{"data":items, "next_cursor":encodeChatCursor(next)})
}

func (h *ChatHandler) ListMessages(c *gin.Context) {
	principal, ok := httpmiddleware.PrincipalFromContext(c)
	if !ok { c.JSON(http.StatusUnauthorized, gin.H{"error":"unauthorized"}); return }
	before, err := decodeChatCursor(c.Query("cursor"))
	if err != nil { c.JSON(http.StatusBadRequest, gin.H{"error":"invalid_cursor"}); return }
	ctx, cancel := context.WithTimeout(c.Request.Context(), chatRequestTimeout)
	defer cancel()
	items, next, err := h.service.ListMessages(
		ctx, principal.UserID, c.Param("conversationID"), before,
		parseChatPageSize(c.Query("limit")),
	)
	if err != nil { h.fail(c, ctx, err); return }
	c.JSON(http.StatusOK, gin.H{"data":items, "next_cursor":encodeChatCursor(next)})
}

func (h *ChatHandler) SendMessage(c *gin.Context) {
	principal, ok := httpmiddleware.PrincipalFromContext(c)
	if !ok { c.JSON(http.StatusUnauthorized, gin.H{"error":"unauthorized"}); return }
	var request sendChatMessageRequest
	if err := decodeChatJSON(c, &request); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error":"invalid_request"}); return
	}
	ctx, cancel := context.WithTimeout(c.Request.Context(), chatRequestTimeout)
	defer cancel()
	item, err := h.service.SendMessage(
		ctx, principal.UserID, c.Param("conversationID"),
		request.ClientMessageID, request.Body,
	)
	if err != nil { h.fail(c, ctx, err); return }
	c.JSON(http.StatusCreated, gin.H{"data":item})
}

func (h *ChatHandler) MarkConversationRead(c *gin.Context) {
	principal, ok := httpmiddleware.PrincipalFromContext(c)
	if !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error":"unauthorized"})
		return
	}
	var request markChatReadRequest
	if err := decodeChatJSON(c, &request); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error":"invalid_request"})
		return
	}
	ctx, cancel := context.WithTimeout(c.Request.Context(), chatRequestTimeout)
	defer cancel()
	if err := h.service.MarkConversationRead(
		ctx,
		principal.UserID,
		c.Param("conversationID"),
		request.ThroughSequence,
	); err != nil {
		h.fail(c, ctx, err)
		return
	}
	c.Status(http.StatusNoContent)
}

func decodeChatJSON(c *gin.Context, destination any) error {
	c.Request.Body = http.MaxBytesReader(c.Writer, c.Request.Body, maxChatRequestBytes)
	decoder := json.NewDecoder(c.Request.Body)
	decoder.DisallowUnknownFields()
	if err := decoder.Decode(destination); err != nil { return err }
	if err := decoder.Decode(&struct{}{}); !errors.Is(err, io.EOF) {
		return errors.New("request contains trailing JSON")
	}
	return nil
}

func parseChatPageSize(raw string) int {
	if strings.TrimSpace(raw) == "" { return defaultChatPageSize }
	value, err := strconv.Atoi(raw)
	if err != nil { return defaultChatPageSize }
	return value
}

func decodeChatCursor(raw string) (*domainchat.Cursor, error) {
	if strings.TrimSpace(raw) == "" { return nil, nil }
	decoded, err := base64.RawURLEncoding.DecodeString(raw)
	if err != nil { return nil, domainchat.ErrInvalidCursor }
	var cursor domainchat.Cursor
	if err := json.Unmarshal(decoded, &cursor); err != nil { return nil, domainchat.ErrInvalidCursor }
	if err := domainchat.ValidateCursor(&cursor); err != nil { return nil, err }
	return &cursor, nil
}

func encodeChatCursor(cursor *domainchat.Cursor) any {
	if cursor == nil { return nil }
	encoded, err := json.Marshal(cursor)
	if err != nil { return nil }
	return base64.RawURLEncoding.EncodeToString(encoded)
}

func (h *ChatHandler) fail(c *gin.Context, ctx context.Context, err error) {
	switch {
	case errors.Is(err, domainchat.ErrInvalidUserID),
		errors.Is(err, domainchat.ErrInvalidConversationID),
		errors.Is(err, domainchat.ErrInvalidParticipant),
		errors.Is(err, domainchat.ErrInvalidRecipientQuery),
		errors.Is(err, domainchat.ErrInvalidMessage),
		errors.Is(err, domainchat.ErrMessageTooLong),
		errors.Is(err, domainchat.ErrInvalidClientMessageID):
		c.JSON(http.StatusBadRequest, gin.H{"error":"invalid_request"})
	case errors.Is(err, domainchat.ErrSelfConversation):
		c.JSON(http.StatusBadRequest, gin.H{"error":"cannot_message_yourself"})
	case errors.Is(err, domainchat.ErrUserNotFound):
		c.JSON(http.StatusNotFound, gin.H{"error":"recipient_not_found"})
	case errors.Is(err, domainchat.ErrConversationNotFound):
		c.JSON(http.StatusNotFound, gin.H{"error":"conversation_not_found"})
	case errors.Is(err, domainchat.ErrIdempotencyConflict):
		c.JSON(http.StatusConflict, gin.H{"error":"message_idempotency_conflict"})
	case errors.Is(err, domainchat.ErrInvalidCursor):
		c.JSON(http.StatusBadRequest, gin.H{"error":"invalid_cursor"})
	case errors.Is(err, domainchat.ErrInvalidReadSequence):
		c.JSON(http.StatusBadRequest, gin.H{"error":"invalid_read_sequence"})
	case errors.Is(err, domainchat.ErrConnectionNotFound):
		c.JSON(http.StatusNotFound, gin.H{"error":"connection_not_found"})
	case errors.Is(err, domainchat.ErrConnectionForbidden):
		c.JSON(http.StatusForbidden, gin.H{"error":"connection_action_forbidden"})
	case errors.Is(err, domainchat.ErrNotConnected):
		c.JSON(http.StatusForbidden, gin.H{"error":"connection_required"})
	case errors.Is(err, domainchat.ErrConnectionPending):
		c.JSON(http.StatusConflict, gin.H{"error":"connection_request_pending"})
	case errors.Is(err, domainchat.ErrAlreadyConnected):
		c.JSON(http.StatusConflict, gin.H{"error":"already_connected"})
	case errors.Is(err, domainchat.ErrConnectionNotPending):
		c.JSON(http.StatusConflict, gin.H{"error":"connection_not_pending"})
	case errors.Is(err, context.Canceled):
		return
	case errors.Is(err, context.DeadlineExceeded):
		c.JSON(http.StatusGatewayTimeout, gin.H{"error":"request_timeout"})
	default:
		h.logger.ErrorContext(ctx, "chat.request_failed", "component", "chat", "reason_code", "CHAT_REQUEST_FAILED")
		c.JSON(http.StatusServiceUnavailable, gin.H{"error":"chat_unavailable"})
	}
}
