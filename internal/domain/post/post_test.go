package post

import (
	"errors"
	"math"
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
	t.Run("report location validation", func(t *testing.T) {
		valid := PostLocation{Latitude: -6.2, Longitude: 106.8, Label: "Jalan Sudirman"}
		if err := valid.Validate(); err != nil {
			t.Fatalf("valid location rejected: %v", err)
		}
		invalidLocations := []PostLocation{
			{Latitude: 91, Longitude: 0},
			{Latitude: 0, Longitude: 181},
			{Latitude: math.NaN(), Longitude: 0},
			{Latitude: 0, Longitude: math.Inf(1)},
			{Latitude: 0, Longitude: 0, Label: strings.Repeat("x", 161)},
		}
		for _, location := range invalidLocations {
			if err := location.Validate(); !errors.Is(err, ErrInvalidReportLocation) {
				t.Errorf("Validate(%+v) error = %v, want ErrInvalidReportLocation", location, err)
			}
		}
	})

	t.Run("map bounds validation", func(t *testing.T) {
		if err := (MapBounds{West: 106.7, South: -6.3, East: 106.9, North: -6.1}).Validate(); err != nil {
			t.Fatalf("valid map bounds rejected: %v", err)
		}
		invalidBounds := []MapBounds{
			{West: 106.9, South: -6.3, East: 106.7, North: -6.1},
			{West: 106.7, South: -6.1, East: 106.9, North: -6.3},
			{West: -181, South: -6.3, East: 106.9, North: -6.1},
			{West: 106.7, South: -6.3, East: math.Inf(1), North: -6.1},
		}
		for _, bounds := range invalidBounds {
			if err := bounds.Validate(); !errors.Is(err, ErrInvalidMapBounds) {
				t.Errorf("Validate(%+v) error = %v, want ErrInvalidMapBounds", bounds, err)
			}
		}
	})
}
