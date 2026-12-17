package validation

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"strings"
	"unicode/utf8"

	"FB/model-api/internal/ai/domain"
)

const (
	MaxTitleCharacters        = 100
	MaxDescriptionCharacters  = 500
	MaxTitleDisplayCharacters = 100
	MaxDescDisplayCharacters  = 500
	MaxVisualFeatures         = 15
	MaxDistinctiveFeatures    = 10
	MaxReferenceObjects       = 15
	MaxLimitations            = 10
)

func DecodeModel2Strict(data []byte) (domain.Model2Result, error) {
	var result domain.Model2Result
	decoder := json.NewDecoder(bytes.NewReader(data))
	decoder.DisallowUnknownFields()
	if err := decoder.Decode(&result); err != nil {
		return domain.Model2Result{}, fmt.Errorf("decode Model 2 output: %w", err)
	}
	var trailing any
	if err := decoder.Decode(&trailing); err != io.EOF {
		if err == nil {
			return domain.Model2Result{}, fmt.Errorf("decode Model 2 output: trailing JSON value")
		}
		return domain.Model2Result{}, fmt.Errorf("decode Model 2 output: %w", err)
	}
	if err := ValidateModel2(result); err != nil {
		return domain.Model2Result{}, err
	}
	return result, nil
}

func ValidateModel2ForInput(result domain.Model2Result, input domain.Model2Input) error {
	if err := ValidateModel2(result); err != nil {
		return err
	}
	hasPostText := strings.TrimSpace(input.UserPostText) != ""
	if hasPostText && result.UserPostRelevance == "NOT_PROVIDED" {
		return fmt.Errorf("user_post_relevance cannot be NOT_PROVIDED when user_post_text is present")
	}
	if !hasPostText && result.UserPostRelevance != "NOT_PROVIDED" {
		return fmt.Errorf("user_post_relevance must be NOT_PROVIDED when user_post_text is empty")
	}
	return nil
}

func ValidateModel2(result domain.Model2Result) error {
	if !oneOf(result.Decision, "ACCEPT", "REVIEW", "REJECT") {
		return fmt.Errorf("invalid decision %q", result.Decision)
	}
	if !oneOf(result.UserPostRelevance, "NOT_PROVIDED", "RELEVANT", "IRRELEVANT", "UNCERTAIN") {
		return fmt.Errorf("invalid user_post_relevance %q", result.UserPostRelevance)
	}
	if result.Decision == "ACCEPT" {
		if result.UserPostRelevance == "IRRELEVANT" || result.UserPostRelevance == "UNCERTAIN" {
			return fmt.Errorf("ACCEPT requires user_post_relevance RELEVANT or NOT_PROVIDED")
		}
		if result.DescriptionConsistency == "INCONSISTENT" || result.DescriptionConsistency == "UNCERTAIN" {
			return fmt.Errorf("ACCEPT requires a sufficiently consistent Model 1 description")
		}
		if result.CivicCategory == "UNKNOWN" {
			return fmt.Errorf("ACCEPT requires a known civic_category")
		}
	}
	if !oneOf(result.DescriptionConsistency, "CONSISTENT", "PARTIALLY_CONSISTENT", "INCONSISTENT", "UNCERTAIN") {
		return fmt.Errorf("invalid description_consistency %q", result.DescriptionConsistency)
	}
	if !oneOf(result.CivicCategory, "ROAD_DAMAGE", "ROAD_CONSTRUCTION", "ROAD_REPAIR", "FLOODING", "WASTE_ACCUMULATION", "FALLEN_TREE", "STREETLIGHT_ISSUE", "PUBLIC_FACILITY_DAMAGE", "BUILDING_RENOVATION", "OBSTRUCTION", "ENVIRONMENTAL_ISSUE", "OTHER_CIVIC", "UNKNOWN") {
		return fmt.Errorf("invalid civic_category %q", result.CivicCategory)
	}
	if !oneOf(result.PrimaryObject.ObjectClass, "ROAD", "TREE", "BUILDING", "DRAINAGE", "WATER", "STREETLIGHT", "PUBLIC_FACILITY", "WASTE", "OTHER", "UNKNOWN") {
		return fmt.Errorf("invalid primary_object.object_class %q", result.PrimaryObject.ObjectClass)
	}
	if strings.TrimSpace(result.PrimaryObject.ObjectType) == "" {
		return fmt.Errorf("primary_object.object_type is required")
	}
	if !oneOf(result.PrimaryObject.EventType, "DAMAGE", "CONSTRUCTION", "REPAIR", "FLOODING", "FALLEN_OBJECT", "RENOVATION", "WASTE_ACCUMULATION", "OBSTRUCTION", "NORMAL_CONDITION", "OTHER", "UNKNOWN") {
		return fmt.Errorf("invalid primary_object.event_type %q", result.PrimaryObject.EventType)
	}
	if !oneOf(result.PrimaryObject.ObjectCondition, "DAMAGED", "FLOODED", "UNDER_CONSTRUCTION", "UNDER_REPAIR", "OBSTRUCTED", "ACCUMULATED", "VISUALLY_INTACT", "UNCLEAR", "UNKNOWN") {
		return fmt.Errorf("invalid primary_object.object_condition %q", result.PrimaryObject.ObjectCondition)
	}
	if !oneOf(result.PrimaryObject.Material, "ASPHALT", "CONCRETE", "METAL", "WOOD", "SOIL", "WATER", "VEGETATION", "MIXED", "OTHER", "UNKNOWN") {
		return fmt.Errorf("invalid primary_object.material %q", result.PrimaryObject.Material)
	}
	if result.VisualCharacteristics.VisualFeatures == nil || result.VisualCharacteristics.DistinctiveFeatures == nil || result.VisualContext.VisualReferenceObjects == nil || result.VisualContext.VisualRelationships == nil || result.Limitations == nil {
		return fmt.Errorf("required array fields must be present as arrays, including empty arrays")
	}
	if len(result.VisualCharacteristics.VisualFeatures) > MaxVisualFeatures {
		return fmt.Errorf("visual_features exceeds %d items", MaxVisualFeatures)
	}
	if len(result.VisualCharacteristics.DistinctiveFeatures) > MaxDistinctiveFeatures {
		return fmt.Errorf("distinctive_features exceeds %d items", MaxDistinctiveFeatures)
	}
	if len(result.VisualContext.VisualReferenceObjects) > MaxReferenceObjects {
		return fmt.Errorf("visual_reference_objects exceeds %d items", MaxReferenceObjects)
	}
	if len(result.Limitations) > MaxLimitations {
		return fmt.Errorf("limitations exceeds %d items", MaxLimitations)
	}
	if !oneOf(result.VisualContext.SceneContext, "URBAN_ROAD", "RESIDENTIAL_AREA", "PUBLIC_FACILITY", "WATERWAY", "PARK_GREEN_SPACE", "CONSTRUCTION_SITE", "PUBLIC_SPACE", "OTHER", "UNKNOWN") {
		return fmt.Errorf("invalid scene_context %q", result.VisualContext.SceneContext)
	}

	if utf8.RuneCountInString(result.Content.Title) > MaxTitleCharacters {
		return fmt.Errorf("content.title exceeds %d characters", MaxTitleCharacters)
	}
	if strings.TrimSpace(result.Content.Title) == "" {
		return fmt.Errorf("content.title is required")
	}
	if utf8.RuneCountInString(result.Content.Description) > MaxDescriptionCharacters {
		return fmt.Errorf("content.description exceeds %d characters", MaxDescriptionCharacters)
	}
	if strings.TrimSpace(result.Content.Description) == "" {
		return fmt.Errorf("content.description is required")
	}
	if utf8.RuneCountInString(result.Content.TitleDisplay) > MaxTitleDisplayCharacters {
		return fmt.Errorf("content.titleDisplay exceeds %d characters", MaxTitleDisplayCharacters)
	}
	if strings.TrimSpace(result.Content.TitleDisplay) == "" {
		return fmt.Errorf("content.titleDisplay is required")
	}
	if utf8.RuneCountInString(result.Content.DescDisplay) > MaxDescDisplayCharacters {
		return fmt.Errorf("content.descDisplay exceeds %d characters", MaxDescDisplayCharacters)
	}
	if strings.TrimSpace(result.Content.DescDisplay) == "" {
		return fmt.Errorf("content.descDisplay is required")
	}

	if err := validateUniqueStrings(result.VisualCharacteristics.VisualFeatures); err != nil {
		return fmt.Errorf("visual_features: %w", err)
	}
	if err := validateUniqueStrings(result.VisualCharacteristics.DistinctiveFeatures); err != nil {
		return fmt.Errorf("distinctive_features: %w", err)
	}
	if err := validateUniqueStrings(result.VisualContext.VisualReferenceObjects); err != nil {
		return fmt.Errorf("visual_reference_objects: %w", err)
	}
	if err := validateUniqueStrings(result.Limitations); err != nil {
		return fmt.Errorf("limitations: %w", err)
	}
	if err := validateVisualFeatures(result.VisualCharacteristics.VisualFeatures); err != nil {
		return err
	}
	if err := validateReferenceObjects(result.VisualContext.VisualReferenceObjects); err != nil {
		return err
	}
	if err := validateRelationships(result.VisualContext.VisualRelationships); err != nil {
		return err
	}
	return nil
}

func validateVisualFeatures(values []string) error {
	allowed := []string{"IRREGULAR_SHAPE", "IRREGULAR_BOUNDARY", "CRACKED_SURFACE", "CRACKED_EDGE", "UNEVEN_SURFACE", "STANDING_WATER", "DEBRIS", "FALLEN_TRUNK", "BLOCKED_PATH", "EXPOSED_REBAR", "SCAFFOLDING", "REPAIR_MATERIAL", "WASTE_PILE", "STRUCTURAL_CRACK", "BROKEN_FIXTURE", "OTHER"}
	for i, value := range values {
		if !oneOf(value, allowed...) {
			return fmt.Errorf("visual_features[%d] has invalid value %q", i, value)
		}
	}
	return nil
}

func validateReferenceObjects(values []string) error {
	allowed := []string{"ROAD_CURB", "ROAD_MARKING", "SIDEWALK", "DRAIN", "STREETLIGHT", "SIGNPOST", "BUILDING_FACADE", "BRIDGE", "TREE", "OTHER"}
	for i, value := range values {
		if !oneOf(value, allowed...) {
			return fmt.Errorf("visual_reference_objects[%d] has invalid value %q", i, value)
		}
	}
	return nil
}

func validateRelationships(values []domain.VisualRelationship) error {
	seen := make(map[string]struct{}, len(values))
	for i, relation := range values {
		if strings.TrimSpace(relation.Subject) == "" || strings.TrimSpace(relation.Reference) == "" {
			return fmt.Errorf("visual_relationships[%d] subject and reference are required", i)
		}
		if !oneOf(relation.Relation, "ADJACENT_TO", "IN_FRONT_OF", "BEHIND", "OVERLAPPING", "IN_BACKGROUND", "LEFT_OF_IN_IMAGE", "RIGHT_OF_IN_IMAGE", "UNKNOWN") {
			return fmt.Errorf("visual_relationships[%d] has invalid relation %q", i, relation.Relation)
		}
		key := strings.Join([]string{strings.TrimSpace(relation.Subject), relation.Relation, strings.TrimSpace(relation.Reference)}, "|")
		if _, exists := seen[key]; exists {
			return fmt.Errorf("visual_relationships[%d] duplicates an earlier relationship", i)
		}
		seen[key] = struct{}{}
	}
	return nil
}

func validateUniqueStrings(values []string) error {
	seen := make(map[string]struct{}, len(values))
	for _, value := range values {
		key := strings.TrimSpace(value)
		if key == "" {
			return fmt.Errorf("empty value is not allowed")
		}
		if _, exists := seen[key]; exists {
			return fmt.Errorf("duplicate value %q", key)
		}
		seen[key] = struct{}{}
	}
	return nil
}
