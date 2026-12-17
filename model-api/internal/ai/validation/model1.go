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

func DecodeModel1Strict(data []byte) (domain.Model1Result, error) {
	var result domain.Model1Result
	decoder := json.NewDecoder(bytes.NewReader(data))
	decoder.DisallowUnknownFields()
	if err := decoder.Decode(&result); err != nil {
		return domain.Model1Result{}, fmt.Errorf("decode Model 1 output: %w", err)
	}
	var trailing any
	if err := decoder.Decode(&trailing); err != io.EOF {
		if err == nil {
			return domain.Model1Result{}, fmt.Errorf("decode Model 1 output: trailing JSON value")
		}
		return domain.Model1Result{}, fmt.Errorf("decode Model 1 output: %w", err)
	}
	var fields map[string]json.RawMessage
	if err := json.Unmarshal(data, &fields); err != nil {
		return domain.Model1Result{}, fmt.Errorf("decode Model 1 output: %w", err)
	}
	for _, key := range []string{"decision", "civic_relevance", "civic_domain", "image_type", "image_description", "reason_code"} {
		if _, ok := fields[key]; !ok {
			return domain.Model1Result{}, fmt.Errorf("Model 1 output is missing required field %q", key)
		}
	}
	if err := ValidateModel1(result); err != nil {
		return domain.Model1Result{}, err
	}
	return result, nil
}

func ValidateModel1(result domain.Model1Result) error {
	if !oneOf(string(result.CivicRelevance), "RELEVANT", "IRRELEVANT", "UNCERTAIN") {
		return fmt.Errorf("invalid civic_relevance %q", result.CivicRelevance)
	}
	if !oneOf(result.CivicDomain, "ROAD_TRANSPORT", "WATER_FLOODING", "WASTE_CLEANLINESS", "PUBLIC_INFRASTRUCTURE", "PUBLIC_FACILITY", "PUBLIC_SPACE", "ENVIRONMENT", "OTHER_CIVIC", "UNKNOWN") {
		return fmt.Errorf("invalid civic_domain %q", result.CivicDomain)
	}
	if !oneOf(result.ImageType, "PHOTOGRAPH", "SCREENSHOT", "MEME", "ILLUSTRATION", "DOCUMENT", "POSTER", "COLLAGE", "UNKNOWN") {
		return fmt.Errorf("invalid image_type %q", result.ImageType)
	}
	if utf8.RuneCountInString(result.ImageDescription) > 500 {
		return fmt.Errorf("image_description exceeds 500 characters")
	}
	if result.ReasonCode != nil && !oneOf(*result.ReasonCode, "NON_CIVIC_CONTENT", "NON_PHOTOGRAPHIC_MEDIA", "UNIDENTIFIABLE_IMAGE", "INSUFFICIENT_VISUAL_CONTENT", "UNCERTAIN_RELEVANCE", "UNSUPPORTED_IMAGE_TYPE") {
		return fmt.Errorf("invalid reason_code %q", *result.ReasonCode)
	}
	if err := result.Validate(); err != nil {
		return err
	}
	if result.Decision == domain.DecisionContinue && result.ImageType != "PHOTOGRAPH" {
		return fmt.Errorf("CONTINUE requires image_type PHOTOGRAPH")
	}
	if result.Decision == domain.DecisionEarlyExit && result.ImageDescription != "" {
		return fmt.Errorf("EARLY_EXIT must return an empty image_description")
	}
	if result.Decision == domain.DecisionEarlyExit && result.CivicRelevance == domain.CivicRelevanceUncertain && *result.ReasonCode != "UNCERTAIN_RELEVANCE" {
		return fmt.Errorf("UNCERTAIN relevance requires reason_code UNCERTAIN_RELEVANCE")
	}
	if result.Decision == domain.DecisionEarlyExit && result.CivicRelevance == domain.CivicRelevanceIrrelevant && result.CivicDomain != "UNKNOWN" {
		return fmt.Errorf("IRRELEVANT content must use civic_domain UNKNOWN")
	}
	return nil
}

func oneOf(value string, allowed ...string) bool {
	for _, candidate := range allowed {
		if value == candidate {
			return true
		}
	}
	return false
}

// NormalizeDescription collapses excess whitespace without paraphrasing content.
func NormalizeDescription(value string) string {
	return strings.Join(strings.Fields(value), " ")
}
