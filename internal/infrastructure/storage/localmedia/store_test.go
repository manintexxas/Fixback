package localmedia

import (
	"context"
	"errors"
	"io"
	"os"
	"path/filepath"
	"testing"
)

func TestStoreSaveOpenDelete(t *testing.T) {
	store, err := New(filepath.Join(t.TempDir(), "private"))
	if err != nil { t.Fatal(err) }
	content := []byte("sanitized-image")
	key, err := store.Save(context.Background(), content, ".jpg")
	if err != nil { t.Fatal(err) }
	if key == "" { t.Fatal("storage key is empty") }
	reader, err := store.Open(context.Background(), key)
	if err != nil { t.Fatal(err) }
	read, err := io.ReadAll(reader)
	_ = reader.Close()
	if err != nil { t.Fatal(err) }
	if string(read) != string(content) { t.Fatalf("read=%q want=%q", read, content) }
	if err := store.Delete(context.Background(), key); err != nil { t.Fatal(err) }
	if _, err := store.Open(context.Background(), key); !errors.Is(err, os.ErrNotExist) {
		t.Fatalf("open after delete err=%v", err)
	}
}

func TestStoreRejectsTraversalAndUnknownExtension(t *testing.T) {
	store, err := New(t.TempDir())
	if err != nil { t.Fatal(err) }
	if _, err := store.Save(context.Background(), []byte("image"), ".exe"); !errors.Is(err, ErrInvalidKey) {
		t.Fatalf("unknown extension error=%v", err)
	}
	if _, err := store.Open(context.Background(), "posts/../../secrets"); !errors.Is(err, ErrInvalidKey) {
		t.Fatalf("traversal error=%v", err)
	}
}
