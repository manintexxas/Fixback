package domain

import (
	"errors"
	"strings"
)

// Model2Input is text-only. Model 2 never receives image bytes or a URL.
const MaximumUserPostTextRunes = 4000

type Model2Input struct {
	ImageDescription string `json:"image_description"`
	UserPostText     string `json:"user_post_text"`
	OutputLocale     string `json:"output_locale"`
}

func (in Model2Input) Validate() error {
	if strings.TrimSpace(in.ImageDescription) == "" {
		return errors.New("model 2 requires a non-empty model 1 image_description")
	}
	if len([]rune(in.ImageDescription)) > 500 {
		return errors.New("model 1 image_description exceeds 500 characters")
	}
	if len([]rune(in.UserPostText)) > MaximumUserPostTextRunes {
		return errors.New("user_post_text exceeds 4000 characters")
	}
	if strings.TrimSpace(in.OutputLocale) == "" {
		return errors.New("model 2 output_locale is required")
	}
	return nil
}

type PrimaryObject struct {
	ObjectClass     string `json:"object_class"`
	ObjectType      string `json:"object_type"`
	EventType       string `json:"event_type"`
	ObjectCondition string `json:"object_condition"`
	Material        string `json:"material"`
}

type VisualCharacteristics struct {
	VisualFeatures      []string `json:"visual_features"`
	DistinctiveFeatures []string `json:"distinctive_features"`
}

type VisualRelationship struct {
	Subject   string `json:"subject"`
	Relation  string `json:"relation"`
	Reference string `json:"reference"`
}

type VisualContext struct {
	VisualReferenceObjects []string              `json:"visual_reference_objects"`
	VisualRelationships    []VisualRelationship `json:"visual_relationships"`
	SceneContext           string                `json:"scene_context"`
}

type ReportContent struct {
	Title        string `json:"title"`
	Description  string `json:"description"`
	TitleDisplay string `json:"titleDisplay"`
	DescDisplay  string `json:"descDisplay"`
}

// Model2Result is the fixed structured output contract for MVP.
type Model2Result struct {
	Decision               string                `json:"decision"`
	UserPostRelevance      string                `json:"user_post_relevance"`
	DescriptionConsistency string                `json:"description_consistency"`
	CivicCategory          string                `json:"civic_category"`
	PrimaryObject          PrimaryObject         `json:"primary_object"`
	VisualCharacteristics VisualCharacteristics `json:"visual_characteristics"`
	VisualContext          VisualContext         `json:"visual_context"`
	Content                ReportContent         `json:"content"`
	Limitations            []string              `json:"limitations"`
}
