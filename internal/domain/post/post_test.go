package post

import (
	"errors"
	"strings"
	"testing"
)

func validDuplicateIdentity() DuplicateIdentity {
	return DuplicateIdentity{
		SanitizedSHA256: strings.Repeat("a", 64),
		CivicCategory: "ROAD_DAMAGE",
		ObjectClass: "ROAD",
		ObjectType: "ROAD_SURFACE",
		EventType: "DAMAGE",
		ObjectCondition: "DAMAGED",
		Material: "ASPHALT",
		SceneContext: "URBAN_ROAD",
		VisualFeatures: []string{"CRACKED_SURFACE", "IRREGULAR_SHAPE"},
	}
}

func TestBuildDuplicateSignatureNormalizesStableFeatures(t *testing.T) {
	left := validDuplicateIdentity()
	right := validDuplicateIdentity()
	right.CivicCategory = " road_damage "
	right.ObjectClass = "road"
	right.VisualFeatures = []string{"IRREGULAR_SHAPE", "CRACKED_SURFACE", "cracked_surface"}
	leftSignature, err := BuildDuplicateSignature(left)
	if err != nil { t.Fatalf("BuildDuplicateSignature(left): %v", err) }
	rightSignature, err := BuildDuplicateSignature(right)
	if err != nil { t.Fatalf("BuildDuplicateSignature(right): %v", err) }
	if leftSignature != rightSignature { t.Fatalf("normalized signatures differ: %s != %s", leftSignature, rightSignature) }
}

func TestBuildDuplicateSignatureIncludesSanitizedImageIdentity(t *testing.T) {
	left := validDuplicateIdentity()
	right := validDuplicateIdentity()
	right.SanitizedSHA256 = strings.Repeat("b", 64)
	leftSignature, err := BuildDuplicateSignature(left)
	if err != nil { t.Fatal(err) }
	rightSignature, err := BuildDuplicateSignature(right)
	if err != nil { t.Fatal(err) }
	if leftSignature == rightSignature { t.Fatal("different sanitized images must not share the strict duplicate signature") }
}

func TestBuildDuplicateSignatureRejectsIncompleteIdentity(t *testing.T) {
	identity := validDuplicateIdentity()
	identity.ObjectType = ""
	if _, err := BuildDuplicateSignature(identity); !errors.Is(err, ErrInvalidAnalyzedContent) {
		t.Fatalf("error = %v, want ErrInvalidAnalyzedContent", err)
	}
	identity = validDuplicateIdentity()
	identity.SanitizedSHA256 = "not-a-hash"
	if _, err := BuildDuplicateSignature(identity); !errors.Is(err, ErrInvalidAnalyzedContent) {
		t.Fatalf("error = %v, want ErrInvalidAnalyzedContent", err)
	}
}

func TestNormalizeBodyAllowsImageOnlyPosts(t *testing.T) {
	body, err := NormalizeBody("  ")
	if err != nil { t.Fatal(err) }
	if body != nil { t.Fatalf("body=%#v, want nil", body) }
}
