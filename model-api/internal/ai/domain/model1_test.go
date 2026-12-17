package domain

import "testing"

func TestModel1ContinueRequiresRelevantDetailedDescription(t *testing.T) {
	result := Model1Result{
		Decision: DecisionContinue, CivicRelevance: CivicRelevanceRelevant,
		CivicDomain: "ROAD_TRANSPORT", ImageType: "PHOTOGRAPH",
		ImageDescription: "A road surface has a visible pothole near the curb.",
	}
	if err := result.Validate(); err != nil {
		t.Fatalf("expected valid continue result, got %v", err)
	}
}

func TestModel1EarlyExitRequiresEmptyDescriptionAndReason(t *testing.T) {
	reason := "NON_CIVIC_CONTENT"
	result := Model1Result{
		Decision: DecisionEarlyExit, CivicRelevance: CivicRelevanceIrrelevant,
		CivicDomain: "UNKNOWN", ImageType: "PHOTOGRAPH",
		ImageDescription: "", ReasonCode: &reason,
	}
	if err := result.Validate(); err != nil {
		t.Fatalf("expected valid early-exit result, got %v", err)
	}
}

func TestModel1EarlyExitRejectsDescription(t *testing.T) {
	reason := "NON_CIVIC_CONTENT"
	result := Model1Result{
		Decision: DecisionEarlyExit, CivicRelevance: CivicRelevanceIrrelevant,
		CivicDomain: "UNKNOWN", ImageType: "PHOTOGRAPH",
		ImageDescription: "A person standing in a room.", ReasonCode: &reason,
	}
	if err := result.Validate(); err == nil {
		t.Fatal("expected non-empty description on EARLY_EXIT to fail")
	}
}

func TestModel1ContinueRejectsIrrelevantImage(t *testing.T) {
	result := Model1Result{
		Decision: DecisionContinue, CivicRelevance: CivicRelevanceIrrelevant,
		CivicDomain: "UNKNOWN", ImageType: "PHOTOGRAPH",
		ImageDescription: "A detailed description.",
	}
	if err := result.Validate(); err == nil {
		t.Fatal("expected IRRELEVANT + CONTINUE to fail")
	}
}

func TestModel2InputRejectsEmptyDescription(t *testing.T) {
	if err := (Model2Input{}).Validate(); err == nil {
		t.Fatal("expected empty Model 2 input to fail")
	}
}
