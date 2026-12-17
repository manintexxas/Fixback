// Package localmedia stores only sanitized, server-produced post media.
package localmedia

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strings"
)

var (
	ErrInvalidKey = errors.New("invalid media storage key")
	ErrEmptyMedia = errors.New("media content is empty")
)

type Store struct { root string }

func New(root string) (*Store, error) {
	root = strings.TrimSpace(root)
	if root == "" { return nil, errors.New("media storage root is required") }
	absolute, err := filepath.Abs(root)
	if err != nil { return nil, fmt.Errorf("resolve media storage root: %w", err) }
	postRoot := filepath.Join(absolute, "posts")
	if err := os.MkdirAll(postRoot, 0o700); err != nil {
		return nil, fmt.Errorf("create media storage directory: %w", err)
	}
	return &Store{root: postRoot}, nil
}

func (s *Store) Save(ctx context.Context, content []byte, extension string) (string, error) {
	if s == nil || s.root == "" { return "", errors.New("media storage is not initialized") }
	if err := ctx.Err(); err != nil { return "", err }
	if len(content) == 0 { return "", ErrEmptyMedia }
	extension = strings.ToLower(strings.TrimSpace(extension))
	switch extension { case ".jpg", ".jpeg", ".png", ".webp": default: return "", ErrInvalidKey }

	var random [24]byte
	if _, err := rand.Read(random[:]); err != nil { return "", fmt.Errorf("generate media storage key: %w", err) }
	name := hex.EncodeToString(random[:]) + extension
	key := filepath.ToSlash(filepath.Join("posts", name))
	destination := filepath.Join(s.root, name)
	file, err := os.CreateTemp(s.root, ".upload-*")
	if err != nil { return "", fmt.Errorf("create temporary media file: %w", err) }
	tempName := file.Name()
	removeTemp := true
	defer func() { if removeTemp { _ = os.Remove(tempName) } }()
	if err := file.Chmod(0o600); err != nil { _ = file.Close(); return "", fmt.Errorf("secure temporary media file: %w", err) }
	if _, err := file.Write(content); err != nil { _ = file.Close(); return "", fmt.Errorf("write sanitized media: %w", err) }
	if err := file.Sync(); err != nil { _ = file.Close(); return "", fmt.Errorf("sync sanitized media: %w", err) }
	if err := file.Close(); err != nil { return "", fmt.Errorf("close sanitized media: %w", err) }
	if err := ctx.Err(); err != nil { return "", err }
	if err := os.Rename(tempName, destination); err != nil { return "", fmt.Errorf("finalize sanitized media: %w", err) }
	removeTemp = false
	return key, nil
}

func (s *Store) Open(ctx context.Context, key string) (io.ReadCloser, error) {
	if s == nil || s.root == "" { return nil, errors.New("media storage is not initialized") }
	if err := ctx.Err(); err != nil { return nil, err }
	path, err := s.pathForKey(key)
	if err != nil { return nil, err }
	file, err := os.Open(path)
	if errors.Is(err, os.ErrNotExist) { return nil, os.ErrNotExist }
	if err != nil { return nil, fmt.Errorf("open sanitized media: %w", err) }
	return file, nil
}

func (s *Store) Delete(ctx context.Context, key string) error {
	if s == nil || s.root == "" { return errors.New("media storage is not initialized") }
	if err := ctx.Err(); err != nil { return err }
	path, err := s.pathForKey(key)
	if err != nil { return err }
	if err := os.Remove(path); err != nil && !errors.Is(err, os.ErrNotExist) {
		return fmt.Errorf("delete sanitized media: %w", err)
	}
	return nil
}

func (s *Store) pathForKey(key string) (string, error) {
	normalized := filepath.ToSlash(filepath.Clean(filepath.FromSlash(strings.TrimSpace(key))))
	if normalized != filepath.ToSlash(filepath.Join("posts", filepath.Base(normalized))) ||
		normalized == "posts" || strings.Contains(normalized, "..") {
		return "", ErrInvalidKey
	}
	name := strings.TrimPrefix(normalized, "posts/")
	if name == "" || filepath.Base(name) != name { return "", ErrInvalidKey }
	return filepath.Join(s.root, name), nil
}
