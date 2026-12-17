package domain

import (
	"encoding/json"
	"strings"
	"testing"
)

func TestModel1InputRejectsNonImageMIMEType(t *testing.T) {
	if err := (Model1Input{ImageBytes: []byte("payload"), MIMEType: "text/plain"}).Validate(); err == nil {
		t.Fatal("expected non-image MIME type to be rejected")
	}
}

func TestModel1ContinueRequiresRelevantDescription(t *testing.T) {
	result := Model1Result{Decision: DecisionContinue, CivicRelevance: CivicRelevanceRelevant, CivicDomain: "ROAD_TRANSPORT", ImageType: "PHOTOGRAPH", ImageDescription: "A pothole is visible on the asphalt road."}
	if err := result.Validate(); err != nil {
		t.Fatalf("expected valid continue: %v", err)
	}
}

func TestModel1EarlyExitRequiresEmptyDescriptionAndReason(t *testing.T) {
	reason := "NON_CIVIC_CONTENT"
	result := Model1Result{Decision: DecisionEarlyExit, CivicRelevance: CivicRelevanceIrrelevant, CivicDomain: "UNKNOWN", ImageType: "PHOTOGRAPH", ImageDescription: "", ReasonCode: &reason}
	if err := result.Validate(); err != nil {
		t.Fatalf("expected valid early exit: %v", err)
	}
}

func TestModel1EarlyExitRejectsDescription(t *testing.T) {
	reason := "NON_CIVIC_CONTENT"
	result := Model1Result{Decision: DecisionEarlyExit, CivicRelevance: CivicRelevanceIrrelevant, CivicDomain: "UNKNOWN", ImageType: "PHOTOGRAPH", ImageDescription: "A meal on a table.", ReasonCode: &reason}
	if err := result.Validate(); err == nil {
		t.Fatal("expected non-empty early-exit description to fail")
	}
}

func TestModel1ContinueRejectsIrrelevant(t *testing.T) {
	result := Model1Result{Decision: DecisionContinue, CivicRelevance: CivicRelevanceIrrelevant, CivicDomain: "UNKNOWN", ImageType: "PHOTOGRAPH", ImageDescription: "A sufficiently detailed description."}
	if err := result.Validate(); err == nil {
		t.Fatal("expected irrelevant content to fail")
	}
}

func TestModel2InputRejectsEmptyDescription(t *testing.T) {
	if err := (Model2Input{OutputLocale: "id-ID"}).Validate(); err == nil {
		t.Fatal("expected empty description to fail")
	}
}

func TestModel2InputRejectsOverlongUserPostText(t *testing.T) {
	input := Model2Input{
		ImageDescription: "A pothole is visible.",
		UserPostText: strings.Repeat("x", MaximumUserPostTextRunes+1),
		OutputLocale: "id-ID",
	}
	if err := input.Validate(); err == nil {
		t.Fatal("expected overlong user post text to fail")
	}
}

func TestModel1InputDoesNotSerializeImageBytes(t *testing.T) {
	payload, err := json.Marshal(Model1Input{ImageBytes: []byte("secret-image-bytes"), MIMEType: "image/jpeg"})
	if err != nil {
		t.Fatal(err)
	}
	if strings.Contains(string(payload), "secret-image-bytes") || strings.Contains(string(payload), "ImageBytes") {
		t.Fatalf("image bytes must not be JSON serialized: %s", payload)
	}
}
