package main

import (
	"strings"
	"testing"

	domainpost "FB/internal/domain/post"
)

func TestUISeedProfilesHaveDistinctStatsAndValidPostContracts(t *testing.T) {
	profiles := uiSeedProfiles()
	if len(profiles) < 5 || len(profiles) > 10 {
		t.Fatalf("expected 5-10 UI seed accounts, got %d", len(profiles))
	}

	usernames := make(map[string]struct{}, len(profiles))
	emails := make(map[string]struct{}, len(profiles))
	images := make(map[string]struct{}, len(profiles))
	signatures := make(map[string]struct{}, len(profiles))
	contributions := make(map[int64]struct{}, len(profiles))
	impacts := make(map[int64]struct{}, len(profiles))

	for _, profile := range profiles {
		if _, exists := usernames[profile.Username]; exists {
			t.Fatalf("duplicate UI username %q", profile.Username)
		}
		usernames[profile.Username] = struct{}{}

		if _, exists := emails[profile.Email]; exists {
			t.Fatalf("duplicate UI email %q", profile.Email)
		}
		emails[profile.Email] = struct{}{}

		if _, exists := images[profile.Post.ImageFile]; exists {
			t.Fatalf("duplicate UI image %q", profile.Post.ImageFile)
		}
		images[profile.Post.ImageFile] = struct{}{}

		if profile.Post.Title == "" ||
			!strings.Contains(profile.Post.Description, "UI TEST DATA") ||
			!strings.Contains(profile.Post.Body, "UI TEST DATA") {
			t.Fatalf("post for %q is not clearly marked as illustrative UI data", profile.Username)
		}
		if profile.Post.Category == "" {
			t.Fatalf("post for %q has no civic category", profile.Username)
		}

		location := domainpost.PostLocation{
			Latitude: profile.Post.Latitude,
			Longitude: profile.Post.Longitude,
			Label: profile.Post.LocationLabel,
		}
		if err := location.Validate(); err != nil {
			t.Fatalf("invalid map location for %q: %v", profile.Username, err)
		}

		identity := domainpost.DuplicateIdentity{
			SanitizedSHA256: strings.Repeat("a", 64),
			CivicCategory: profile.Post.Category,
			ObjectClass: profile.Post.ObjectClass,
			ObjectType: profile.Post.ObjectType,
			EventType: profile.Post.EventType,
			ObjectCondition: profile.Post.ObjectCondition,
			Material: profile.Post.Material,
			SceneContext: profile.Post.SceneContext,
			VisualFeatures: profile.Post.VisualFeatures,
		}
		signature, err := domainpost.BuildDuplicateSignature(identity)
		if err != nil {
			t.Fatalf("build duplicate signature for %q: %v", profile.Username, err)
		}
		if _, exists := signatures[signature]; exists {
			t.Fatalf("duplicate signature for UI account %q", profile.Username)
		}
		signatures[signature] = struct{}{}

		if profile.ContributionsCount < 0 || profile.ImpactCount < 0 {
			t.Fatalf("negative statistics for %q", profile.Username)
		}
		contributions[profile.ContributionsCount] = struct{}{}
		impacts[profile.ImpactCount] = struct{}{}
	}

	if len(contributions) != len(profiles) {
		t.Fatalf("expected each account to have a distinct contributions count, got %d distinct values", len(contributions))
	}
	if len(impacts) != len(profiles) {
		t.Fatalf("expected each account to have a distinct impact count, got %d distinct values", len(impacts))
	}
	if len(signatures) != len(profiles) {
		t.Fatalf("expected one unique Post signature per account, got %d", len(signatures))
	}
}

func TestRequireLocalDatabaseURL(t *testing.T) {
	tests := []struct {
		name string
		url string
		wantErr bool
	}{
		{name: "localhost", url: "postgres://fixback:secret@localhost:5432/fixback_app?sslmode=disable"},
		{name: "IPv4 loopback", url: "postgres://fixback:secret@127.0.0.1:5432/fixback_app?sslmode=disable"},
		{name: "IPv6 loopback", url: "postgres://fixback:secret@[::1]:5432/fixback_app?sslmode=disable"},
		{name: "remote host refused", url: "postgres://fixback:secret@db.example.com:5432/fixback_app?sslmode=require", wantErr: true},
		{name: "missing URL refused", url: "", wantErr: true},
	}

	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			err := requireLocalDatabaseURL(test.url)
			if test.wantErr && err == nil {
				t.Fatal("expected non-local database URL to be rejected")
			}
			if !test.wantErr && err != nil {
				t.Fatalf("expected local database URL to be accepted, got %v", err)
			}
		})
	}
}

func TestUISeedContentType(t *testing.T) {
	tests := []struct {
		format string
		want string
	}{
		{format: "jpeg", want: "image/jpeg"},
		{format: "JPG", want: "image/jpeg"},
		{format: "png", want: "image/png"},
		{format: "webp", want: "image/webp"},
		{format: "gif", want: ""},
	}
	for _, test := range tests {
		if got := uiSeedContentType(test.format); got != test.want {
			t.Errorf("uiSeedContentType(%q) = %q, want %q", test.format, got, test.want)
		}
	}
}


func TestNewUISeedUUIDIsCanonicalRFC4122Version4(t *testing.T) {
	id, err := newUISeedUUID()
	if err != nil {
		t.Fatalf("newUISeedUUID() error = %v", err)
	}
	if len(id) != 36 ||
		id[8] != '-' ||
		id[13] != '-' ||
		id[18] != '-' ||
		id[23] != '-' ||
		id[14] != '4' {
		t.Fatalf("newUISeedUUID() returned malformed UUID %q", id)
	}
	if id[19] != '8' && id[19] != '9' && id[19] != 'a' && id[19] != 'b' {
		t.Fatalf("newUISeedUUID() returned invalid UUID variant %q", id)
	}
	if id != strings.ToLower(id) {
		t.Fatalf("newUISeedUUID() must return lowercase UUID, got %q", id)
	}
}
