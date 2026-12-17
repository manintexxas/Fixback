package entrypoints

import (
	"context"
	"fmt"
	"strings"
	"time"

	"FB/model-api/internal/ai/application"
	"FB/model-api/internal/ai/config"
	"FB/model-api/internal/ai/domain"
	"FB/model-api/internal/ai/providers"
)

const (
	MockScenarioAccept    = "ACCEPT"
	MockScenarioReview    = "REVIEW"
	MockScenarioReject    = "REJECT"
	MockScenarioEarlyExit = "EARLY_EXIT"
)

// NewMockHandler creates the normal Model 1 -> Model 2 application pipeline
// with deterministic provider adapters. It does not read API keys or make
// network requests. The normal application validators and observers still run.
func NewMockHandler(scenario string, observer Observer) (*Service, error) {
	scenario = strings.ToUpper(strings.TrimSpace(scenario))
	switch scenario {
	case MockScenarioAccept, MockScenarioReview, MockScenarioReject, MockScenarioEarlyExit:
	default:
		return nil, fmt.Errorf("unsupported mock AI scenario %q", scenario)
	}

	cfg := config.Config{
		Model1: config.ProviderConfig{
			Provider: "mock",
			Model:    "mock-model-1",
			Timeout:  5 * time.Second,
		},
		Model2: config.ProviderConfig{
			Provider: "mock",
			Model:    "mock-model-2",
			Timeout:  5 * time.Second,
		},
		RequestTimeout: 10 * time.Second,
		MaxRetries:     0,
		OutputLocale:   "id-ID",
	}

	return application.New(
		cfg,
		mockImageDescriber{scenario: scenario},
		mockDescriptionAnalyzer{scenario: scenario},
		observer,
	)
}

type mockImageDescriber struct {
	scenario string
}

func (m mockImageDescriber) Describe(ctx context.Context, _ domain.Model1Input) (providers.Model1Response, error) {
	if err := ctx.Err(); err != nil {
		return providers.Model1Response{}, err
	}

	if m.scenario == MockScenarioEarlyExit {
		reason := "NON_CIVIC_CONTENT"
		return providers.Model1Response{
			Result: domain.Model1Result{
				Decision:         domain.DecisionEarlyExit,
				CivicRelevance:   domain.CivicRelevanceIrrelevant,
				CivicDomain:      "UNKNOWN",
				ImageType:        "MEME",
				ImageDescription: "",
				ReasonCode:       &reason,
			},
		}, nil
	}

	return providers.Model1Response{
		Result: domain.Model1Result{
			Decision:         domain.DecisionContinue,
			CivicRelevance:   domain.CivicRelevanceRelevant,
			CivicDomain:      "ROAD_TRANSPORT",
			ImageType:        "PHOTOGRAPH",
			ImageDescription: "A paved road with a visible damaged surface.",
			ReasonCode:       nil,
		},
	}, nil
}

type mockDescriptionAnalyzer struct {
	scenario string
}

func (m mockDescriptionAnalyzer) Analyze(ctx context.Context, input domain.Model2Input) (providers.Model2Response, error) {
	if err := ctx.Err(); err != nil {
		return providers.Model2Response{}, err
	}

	decision := "ACCEPT"
	consistency := "CONSISTENT"
	switch m.scenario {
	case MockScenarioReview:
		decision = "REVIEW"
		consistency = "PARTIALLY_CONSISTENT"
	case MockScenarioReject:
		decision = "REJECT"
		consistency = "INCONSISTENT"
	}

	userPostRelevance := "NOT_PROVIDED"
	if strings.TrimSpace(input.UserPostText) != "" {
		userPostRelevance = "RELEVANT"
	}

	return providers.Model2Response{
		Result: domain.Model2Result{
			Decision:               decision,
			UserPostRelevance:      userPostRelevance,
			DescriptionConsistency: consistency,
			CivicCategory:          "ROAD_DAMAGE",
			PrimaryObject: domain.PrimaryObject{
				ObjectClass:     "ROAD",
				ObjectType:      "ROAD_SURFACE",
				EventType:       "DAMAGE",
				ObjectCondition: "DAMAGED",
				Material:        "ASPHALT",
			},
			VisualCharacteristics: domain.VisualCharacteristics{
				VisualFeatures:      []string{"CRACKED_SURFACE"},
				DistinctiveFeatures: []string{},
			},
			VisualContext: domain.VisualContext{
				VisualReferenceObjects: []string{"ROAD_CURB"},
				VisualRelationships:    []domain.VisualRelationship{},
				SceneContext:           "URBAN_ROAD",
			},
			Content: domain.ReportContent{
				Title:        "Kerusakan Permukaan Jalan",
				Description:  "Terlihat kerusakan pada permukaan jalan yang perlu diperiksa.",
				TitleDisplay: "Kerusakan Permukaan Jalan",
				DescDisplay: "Terlihat kerusakan pada permukaan jalan yang perlu diperiksa.",
			},
			Limitations: []string{},
		},
	}, nil
}
