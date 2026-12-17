package validation

import (
	"encoding/json"
	"strings"
	"testing"

	"FB/model-api/internal/ai/domain"
)

func validModel2() domain.Model2Result {
	return domain.Model2Result{
		Decision: "ACCEPT", UserPostRelevance: "NOT_PROVIDED", DescriptionConsistency: "CONSISTENT", CivicCategory: "ROAD_DAMAGE",
		PrimaryObject: domain.PrimaryObject{ObjectClass: "ROAD", ObjectType: "POTHOLE", EventType: "DAMAGE", ObjectCondition: "DAMAGED", Material: "ASPHALT"},
		VisualCharacteristics: domain.VisualCharacteristics{
			VisualFeatures: []string{"IRREGULAR_BOUNDARY", "CRACKED_EDGE"},
			DistinctiveFeatures: []string{"IRREGULAR_SHAPE"},
		},
		VisualContext: domain.VisualContext{
			VisualReferenceObjects: []string{"ROAD_CURB"},
			VisualRelationships: []domain.VisualRelationship{{Subject: "POTHOLE", Relation: "ADJACENT_TO", Reference: "ROAD_CURB"}},
			SceneContext: "URBAN_ROAD",
		},
		Content: domain.ReportContent{
			Title: "Kerusakan Permukaan Jalan",
			Description: "Permukaan aspal menunjukkan lubang dan tepi yang retak.",
			TitleDisplay: "Lubang pada permukaan jalan",
			DescDisplay: "Permukaan jalan berlubang dengan tepi aspal yang retak.",
		},
		Limitations: []string{},
	}
}

func TestValidateModel2AcceptsCompleteContract(t *testing.T) {
	if err := ValidateModel2(validModel2()); err != nil {
		t.Fatalf("expected valid result, got %v", err)
	}
}

func TestValidateModel2RejectsAcceptForIrrelevantPostText(t *testing.T) {
	result := validModel2()
	result.UserPostRelevance = "IRRELEVANT"
	if err := ValidateModel2(result); err == nil {
		t.Fatal("expected ACCEPT with irrelevant post text to be rejected")
	}
}

func TestValidateModel2RejectsAcceptWithUnknownCategory(t *testing.T) {
	result := validModel2()
	result.CivicCategory = "UNKNOWN"
	if err := ValidateModel2(result); err == nil {
		t.Fatal("expected ACCEPT with unknown civic category to be rejected")
	}
}

func TestValidateModel2RejectsUnknownMaterial(t *testing.T) {
	result := validModel2()
	result.PrimaryObject.Material = "GUESS"
	if err := ValidateModel2(result); err == nil {
		t.Fatal("expected unknown material to be rejected")
	}
}

func TestValidateModel2RejectsTooManyVisualFeatures(t *testing.T) {
	result := validModel2()
	result.VisualCharacteristics.VisualFeatures = make([]string, MaxVisualFeatures+1)
	for i := range result.VisualCharacteristics.VisualFeatures {
		result.VisualCharacteristics.VisualFeatures[i] = "OTHER"
	}
	if err := ValidateModel2(result); err == nil {
		t.Fatal("expected too many features to be rejected")
	}
}

func TestValidateModel2RejectsDuplicateArrayValues(t *testing.T) {
	result := validModel2()
	result.VisualCharacteristics.VisualFeatures = []string{"CRACKED_EDGE", "CRACKED_EDGE"}
	if err := ValidateModel2(result); err == nil {
		t.Fatal("expected duplicate values to be rejected")
	}
}

func TestValidateModel2RejectsTitleOverLimit(t *testing.T) {
	result := validModel2()
	result.Content.Title = strings.Repeat("x", MaxTitleCharacters+1)
	if err := ValidateModel2(result); err == nil {
		t.Fatal("expected overlong title to be rejected")
	}
}

func TestValidateModel2RequiresDisplayFields(t *testing.T) {
	result := validModel2()
	result.Content.TitleDisplay = ""
	if err := ValidateModel2(result); err == nil {
		t.Fatal("expected empty content.titleDisplay to be rejected")
	}

	result = validModel2()
	result.Content.DescDisplay = ""
	if err := ValidateModel2(result); err == nil {
		t.Fatal("expected empty content.descDisplay to be rejected")
	}
}

func TestValidateModel2RejectsDisplayFieldsOverLimit(t *testing.T) {
	result := validModel2()
	result.Content.TitleDisplay = strings.Repeat("x", MaxTitleDisplayCharacters+1)
	if err := ValidateModel2(result); err == nil {
		t.Fatal("expected overlong content.titleDisplay to be rejected")
	}

	result = validModel2()
	result.Content.DescDisplay = strings.Repeat("x", MaxDescDisplayCharacters+1)
	if err := ValidateModel2(result); err == nil {
		t.Fatal("expected overlong content.descDisplay to be rejected")
	}
}

func TestValidateModel1EarlyExitHasEmptyDescription(t *testing.T) {
	reason := "NON_PHOTOGRAPHIC_MEDIA"
	result := domain.Model1Result{
		Decision: domain.DecisionEarlyExit, CivicRelevance: domain.CivicRelevanceRelevant,
		CivicDomain: "ROAD_TRANSPORT", ImageType: "MEME", ImageDescription: "", ReasonCode: &reason,
	}
	if err := ValidateModel1(result); err != nil {
		t.Fatalf("expected topical non-photograph early exit, got %v", err)
	}
}

func TestValidateModel1ContinueRequiresPhotograph(t *testing.T) {
	result := domain.Model1Result{
		Decision: domain.DecisionContinue, CivicRelevance: domain.CivicRelevanceRelevant,
		CivicDomain: "ROAD_TRANSPORT", ImageType: "MEME", ImageDescription: "A meme about potholes.",
	}
	if err := ValidateModel1(result); err == nil {
		t.Fatal("expected CONTINUE with MEME to fail")
	}
}

func TestDecodeModel2StrictRejectsUnknownFields(t *testing.T) {
	if _, err := DecodeModel2Strict([]byte("{\"unexpected\":true}")); err == nil {
		t.Fatal("expected unknown field to be rejected")
	}
}

func TestDecodeModel1StrictRejectsMissingReasonAndUnknownField(t *testing.T) {
	payload := "{\"decision\":\"CONTINUE\",\"civic_relevance\":\"RELEVANT\",\"civic_domain\":\"ROAD_TRANSPORT\",\"image_type\":\"PHOTOGRAPH\",\"image_description\":\"A pothole on asphalt.\",\"extra\":true}"
	if _, err := DecodeModel1Strict([]byte(payload)); err == nil {
		t.Fatal("expected missing reason_code and unknown field to be rejected")
	}
}

func TestDecodeModel1StrictRejectsDescriptionForIrrelevantImage(t *testing.T) {
	payload := "{\"decision\":\"EARLY_EXIT\",\"civic_relevance\":\"IRRELEVANT\",\"civic_domain\":\"UNKNOWN\",\"image_type\":\"PHOTOGRAPH\",\"image_description\":\"A meal on a table.\",\"reason_code\":\"NON_CIVIC_CONTENT\"}"
	if _, err := DecodeModel1Strict([]byte(payload)); err == nil {
		t.Fatal("expected irrelevant image description to be rejected")
	}
}

func TestDecodeModel1StrictAcceptsExplicitNullReasonCode(t *testing.T) {
	payload := "{\"decision\":\"CONTINUE\",\"civic_relevance\":\"RELEVANT\",\"civic_domain\":\"ROAD_TRANSPORT\",\"image_type\":\"PHOTOGRAPH\",\"image_description\":\"A road surface contains a visible pothole near the curb.\",\"reason_code\":null}"
	if _, err := DecodeModel1Strict([]byte(payload)); err != nil {
		t.Fatalf("expected valid result, got %v", err)
	}
}

func TestDecodeModel2StrictRejectsTrailingJSON(t *testing.T) {
	if _, err := DecodeModel2Strict([]byte("{} {}")); err == nil {
		t.Fatal("expected trailing JSON to be rejected")
	}
}

func TestModel2InputDoesNotContainImagePayload(t *testing.T) {
	payload, err := json.Marshal(domain.Model2Input{ImageDescription: "Visible pothole", UserPostText: "A pothole near the bus stop", OutputLocale: "id-ID"})
	if err != nil {
		t.Fatal(err)
	}
	if strings.Contains(string(payload), "image_bytes") || strings.Contains(string(payload), "image_url") {
		t.Fatalf("Model 2 input must be text-only: %s", payload)
	}
}

func TestValidateModel2RejectsMissingArrays(t *testing.T) {
	result := validModel2()
	result.VisualContext.VisualReferenceObjects = nil
	if err := ValidateModel2(result); err == nil {
		t.Fatal("expected missing array to be rejected")
	}
}

func TestValidateModel2RejectsDuplicateRelationships(t *testing.T) {
	result := validModel2()
	result.VisualContext.VisualRelationships = append(result.VisualContext.VisualRelationships, result.VisualContext.VisualRelationships[0])
	if err := ValidateModel2(result); err == nil {
		t.Fatal("expected duplicate relationships to be rejected")
	}
}
