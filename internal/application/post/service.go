package post

import (
	"context"
	"errors"

	domainpost "FB/internal/domain/post"
)

type Repository interface {
	CreateDraft(
		ctx context.Context,
		authorID string,
		clientRequestID string,
		body *string,
	) (domainpost.Post, error)
}

type Service struct {
	repository Repository
}

func NewService(repository Repository) (*Service, error) {
	if repository == nil {
		return nil, errors.New("post repository is required")
	}
	return &Service{repository: repository}, nil
}

func (s *Service) CreateDraft(
	ctx context.Context,
	authorID string,
	clientRequestID string,
	body string,
) (domainpost.Post, error) {
	if authorID == "" {
		return domainpost.Post{}, domainpost.ErrInvalidBody
	}

	normalizedRequestID, err := domainpost.NormalizeClientRequestID(clientRequestID)
	if err != nil {
		return domainpost.Post{}, err
	}

	normalizedBody, err := domainpost.NormalizeBody(body)
	if err != nil {
		return domainpost.Post{}, err
	}

	return s.repository.CreateDraft(
		ctx,
		authorID,
		normalizedRequestID,
		normalizedBody,
	)
}
