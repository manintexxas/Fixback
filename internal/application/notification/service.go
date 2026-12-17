package notification

import (
	"context"
	"errors"

	domainNotification "FB/internal/domain/notification"
)

type Repository interface {
	Publish(context.Context, domainNotification.Event) error
	List(context.Context, string, int) (domainNotification.Inbox, error)
	MarkRead(context.Context, string, string) error
	MarkAllRead(context.Context, string) (int64, error)
}

type Service struct {
	repository Repository
}

func NewService(repository Repository) (*Service, error) {
	if repository == nil {
		return nil, errors.New("notification repository is required")
	}
	return &Service{repository: repository}, nil
}

// Publish is an internal application boundary for feature modules. It is not
// exposed as a client-controlled HTTP endpoint.
func (s *Service) Publish(ctx context.Context, event domainNotification.Event) error {
	if err := event.Validate(); err != nil {
		return err
	}
	return s.repository.Publish(ctx, event)
}

func (s *Service) List(ctx context.Context, userID string, limit int) (domainNotification.Inbox, error) {
	if userID == "" {
		return domainNotification.Inbox{}, domainNotification.ErrInvalidEvent
	}
	if limit <= 0 || limit > 50 {
		limit = 20
	}
	return s.repository.List(ctx, userID, limit)
}

func (s *Service) MarkRead(ctx context.Context, userID, notificationID string) error {
	if userID == "" || notificationID == "" {
		return domainNotification.ErrNotificationNotFound
	}
	return s.repository.MarkRead(ctx, userID, notificationID)
}

func (s *Service) MarkAllRead(ctx context.Context, userID string) (int64, error) {
	if userID == "" {
		return 0, domainNotification.ErrInvalidEvent
	}
	return s.repository.MarkAllRead(ctx, userID)
}
