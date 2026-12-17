// Package mockpost contains process-local social interactions for development.
// None of this package's state is written to PostgreSQL or the filesystem.
package mockpost

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"fmt"
	"sync"
	"time"

	domainsocial "FB/internal/domain/social"
)

type MemorySocialRepository struct {
	mu          sync.RWMutex
	likes       map[string]map[string]struct{}
	comments    map[string][]domainsocial.Comment
	shares      map[string]int
	connections map[string]map[string]struct{}
}

func NewMemorySocialRepository() *MemorySocialRepository {
	return &MemorySocialRepository{
		likes:       make(map[string]map[string]struct{}),
		comments:    make(map[string][]domainsocial.Comment),
		shares:      make(map[string]int),
		connections: make(map[string]map[string]struct{}),
	}
}

func (r *MemorySocialRepository) GetInteractions(ctx context.Context, userID, postID string) (domainsocial.Interactions, error) {
	if err := ctx.Err(); err != nil { return domainsocial.Interactions{}, err }
	r.mu.RLock()
	defer r.mu.RUnlock()
	return r.interactionsLocked(userID, postID), nil
}

func (r *MemorySocialRepository) SetLike(ctx context.Context, userID, postID string, liked bool) (domainsocial.Interactions, error) {
	if err := ctx.Err(); err != nil { return domainsocial.Interactions{}, err }
	r.mu.Lock()
	defer r.mu.Unlock()
	if r.likes[postID] == nil { r.likes[postID] = make(map[string]struct{}) }
	if liked { r.likes[postID][userID] = struct{}{} } else { delete(r.likes[postID], userID) }
	return r.interactionsLocked(userID, postID), nil
}

func (r *MemorySocialRepository) ListComments(ctx context.Context, postID string) ([]domainsocial.Comment, error) {
	if err := ctx.Err(); err != nil { return nil, err }
	r.mu.RLock()
	defer r.mu.RUnlock()
	items := r.comments[postID]
	result := make([]domainsocial.Comment, len(items))
	copy(result, items)
	return result, nil
}

func (r *MemorySocialRepository) AddComment(ctx context.Context, userID, postID, message string) (domainsocial.Comment, error) {
	if err := ctx.Err(); err != nil { return domainsocial.Comment{}, err }
	var random [12]byte
	if _, err := rand.Read(random[:]); err != nil { return domainsocial.Comment{}, fmt.Errorf("generate mock comment ID: %w", err) }
	comment := domainsocial.Comment{
		ID: "mock-comment-" + hex.EncodeToString(random[:]),
		AuthorUsername: "you", AuthorInitials: "YO",
		Message: message, CreatedAt: time.Now().UTC(),
	}
	r.mu.Lock()
	r.comments[postID] = append([]domainsocial.Comment{comment}, r.comments[postID]...)
	r.mu.Unlock()
	return comment, nil
}

func (r *MemorySocialRepository) RecordShare(ctx context.Context, userID, postID string) (domainsocial.Interactions, error) {
	if err := ctx.Err(); err != nil { return domainsocial.Interactions{}, err }
	r.mu.Lock()
	r.shares[postID]++
	result := r.interactionsLocked(userID, postID)
	r.mu.Unlock()
	return result, nil
}

func (r *MemorySocialRepository) GetConnection(ctx context.Context, viewerID, username string) (domainsocial.ConnectionState, error) {
	if err := ctx.Err(); err != nil { return domainsocial.ConnectionNone, err }
	r.mu.RLock()
	defer r.mu.RUnlock()
	if _, ok := r.connections[viewerID][username]; ok { return domainsocial.ConnectionOutgoingPending, nil }
	return domainsocial.ConnectionNone, nil
}

func (r *MemorySocialRepository) SetConnection(ctx context.Context, viewerID, username string, connected bool) (domainsocial.ConnectionState, error) {
	if err := ctx.Err(); err != nil { return domainsocial.ConnectionNone, err }
	r.mu.Lock()
	defer r.mu.Unlock()
	if r.connections[viewerID] == nil { r.connections[viewerID] = make(map[string]struct{}) }
	if connected {
		r.connections[viewerID][username] = struct{}{}
		return domainsocial.ConnectionOutgoingPending, nil
	}
	delete(r.connections[viewerID], username)
	return domainsocial.ConnectionNone, nil
}

func (r *MemorySocialRepository) interactionsLocked(userID, postID string) domainsocial.Interactions {
	_, liked := r.likes[postID][userID]
	return domainsocial.Interactions{
		Liked: liked, LikeCount: len(r.likes[postID]),
		CommentCount: len(r.comments[postID]), ShareCount: r.shares[postID],
	}
}

var _ interface {
	GetInteractions(context.Context, string, string) (domainsocial.Interactions, error)
	SetLike(context.Context, string, string, bool) (domainsocial.Interactions, error)
	ListComments(context.Context, string) ([]domainsocial.Comment, error)
	AddComment(context.Context, string, string, string) (domainsocial.Comment, error)
	RecordShare(context.Context, string, string) (domainsocial.Interactions, error)
	GetConnection(context.Context, string, string) (domainsocial.ConnectionState, error)
	SetConnection(context.Context, string, string, bool) (domainsocial.ConnectionState, error)
} = (*MemorySocialRepository)(nil)
