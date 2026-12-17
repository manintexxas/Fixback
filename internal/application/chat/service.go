package chat

import (
	"context"
	"errors"
	"strings"

	domainchat "FB/internal/domain/chat"
)

type Repository interface {
	FindRecipients(ctx context.Context, userID, query string, limit int) ([]domainchat.Recipient, error)
	FindConnectionRecipients(ctx context.Context, userID, query string, limit int) ([]domainchat.ConnectionCandidate, error)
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

type Service struct {
	repository Repository
}

func NewService(repository Repository) (*Service, error) {
	if repository == nil {
		return nil, errors.New("chat repository is required")
	}
	return &Service{repository: repository}, nil
}

func (s *Service) FindRecipients(ctx context.Context, userID, rawQuery string) ([]domainchat.Recipient, error) {
	if err := domainchat.ValidateUserID(userID); err != nil {
		return nil, err
	}
	query, err := domainchat.NormalizeRecipientQuery(rawQuery)
	if err != nil {
		return nil, err
	}
	return s.repository.FindRecipients(ctx, userID, query, 20)
}

func (s *Service) FindConnectionRecipients(ctx context.Context, userID, rawQuery string) ([]domainchat.ConnectionCandidate, error) {
	if err := domainchat.ValidateUserID(userID); err != nil {
		return nil, err
	}
	query, err := domainchat.NormalizeRecipientQuery(rawQuery)
	if err != nil {
		return nil, err
	}
	return s.repository.FindConnectionRecipients(ctx, userID, query, 20)
}

func (s *Service) CreateOrGetDirectConversation(ctx context.Context, userID, participantID string) (domainchat.Conversation, error) {
	if err := domainchat.ValidateUserID(userID); err != nil {
		return domainchat.Conversation{}, err
	}
	if err := domainchat.ValidateUserID(participantID); err != nil {
		return domainchat.Conversation{}, domainchat.ErrInvalidParticipant
	}
	if strings.EqualFold(userID, participantID) {
		return domainchat.Conversation{}, domainchat.ErrSelfConversation
	}
	return s.repository.CreateOrGetDirectConversation(ctx, userID, participantID)
}

func (s *Service) ListConversations(ctx context.Context, userID string, before *domainchat.Cursor, limit int) ([]domainchat.Conversation, *domainchat.Cursor, error) {
	if err := domainchat.ValidateUserID(userID); err != nil {
		return nil, nil, err
	}
	if err := domainchat.ValidateCursor(before); err != nil {
		return nil, nil, err
	}
	if before != nil && (before.Sequence != 0 || before.At.IsZero()) {
		return nil, nil, domainchat.ErrInvalidCursor
	}
	return s.repository.ListConversations(ctx, userID, before, domainchat.NormalizePageSize(limit))
}

func (s *Service) ListMessages(ctx context.Context, userID, conversationID string, before *domainchat.Cursor, limit int) ([]domainchat.Message, *domainchat.Cursor, error) {
	if err := domainchat.ValidateUserID(userID); err != nil {
		return nil, nil, err
	}
	if err := domainchat.ValidateConversationID(conversationID); err != nil {
		return nil, nil, err
	}
	if err := domainchat.ValidateCursor(before); err != nil {
		return nil, nil, err
	}
	if before != nil && (before.Sequence <= 0 || !before.At.IsZero()) {
		return nil, nil, domainchat.ErrInvalidCursor
	}
	return s.repository.ListMessages(ctx, userID, conversationID, before, domainchat.NormalizePageSize(limit))
}

func (s *Service) SendMessage(ctx context.Context, userID, conversationID, clientMessageID, rawBody string) (domainchat.Message, error) {
	if err := domainchat.ValidateUserID(userID); err != nil {
		return domainchat.Message{}, err
	}
	if err := domainchat.ValidateConversationID(conversationID); err != nil {
		return domainchat.Message{}, err
	}
	normalizedID, err := domainchat.NormalizeClientMessageID(clientMessageID)
	if err != nil {
		return domainchat.Message{}, err
	}
	body, err := domainchat.NormalizeMessage(rawBody)
	if err != nil {
		return domainchat.Message{}, err
	}
	return s.repository.SendMessage(ctx, userID, conversationID, normalizedID, body)
}

func (s *Service) MarkConversationRead(
	ctx context.Context,
	userID string,
	conversationID string,
	throughSequence int64,
) error {
	if err := domainchat.ValidateUserID(userID); err != nil {
		return err
	}
	if err := domainchat.ValidateConversationID(conversationID); err != nil {
		return err
	}
	if throughSequence < 0 {
		return domainchat.ErrInvalidReadSequence
	}
	return s.repository.MarkConversationRead(ctx, userID, conversationID, throughSequence)
}

func (s *Service) RequestConnection(ctx context.Context, requesterID, recipientID string) (domainchat.Connection, error) {
	if err := domainchat.ValidateUserID(requesterID); err != nil {
		return domainchat.Connection{}, err
	}
	if err := domainchat.ValidateUserID(recipientID); err != nil {
		return domainchat.Connection{}, domainchat.ErrInvalidParticipant
	}
	if strings.EqualFold(requesterID, recipientID) {
		return domainchat.Connection{}, domainchat.ErrSelfConversation
	}
	return s.repository.RequestConnection(ctx, requesterID, recipientID)
}

func (s *Service) AcceptConnection(ctx context.Context, userID, connectionID string) (domainchat.Connection, error) {
	if err := domainchat.ValidateUserID(userID); err != nil {
		return domainchat.Connection{}, err
	}
	if err := domainchat.ValidateConversationID(connectionID); err != nil {
		return domainchat.Connection{}, domainchat.ErrConnectionNotFound
	}
	return s.repository.AcceptConnection(ctx, userID, connectionID)
}

func (s *Service) DeclineConnection(ctx context.Context, userID, connectionID string) error {
	if err := domainchat.ValidateUserID(userID); err != nil {
		return err
	}
	if err := domainchat.ValidateConversationID(connectionID); err != nil {
		return domainchat.ErrConnectionNotFound
	}
	return s.repository.DeclineConnection(ctx, userID, connectionID)
}

func (s *Service) DisconnectConnection(ctx context.Context, userID, connectionID string) error {
	if err := domainchat.ValidateUserID(userID); err != nil {
		return err
	}
	if err := domainchat.ValidateConversationID(connectionID); err != nil {
		return domainchat.ErrConnectionNotFound
	}
	return s.repository.DisconnectConnection(ctx, userID, connectionID)
}
