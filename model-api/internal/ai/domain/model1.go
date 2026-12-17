package domain

import (
	"errors"
	"fmt"
	"strings"
)

// Model1Input is the only AI-domain input that contains image bytes.
// Image bytes are intentionally excluded from JSON serialization and logs.
type Model1Input struct {
	ImageBytes []byte
	MIMEType   string
}

// Validate checks basic input invariants before a provider call.
func (in Model1Input) Validate() error {
	if len(in.ImageBytes) == 0 {
		return errors.New("model 1 image bytes are empty")
	}
	if strings.TrimSpace(in.MIMEType) == "" {
		return errors.New("model 1 MIME type is required")
	}
	return nil
}

// Model1Result is Model 1's domain contract.
// For EARLY_EXIT, ImageDescription MUST be the empty string.
type Model1Result struct {
	Decision         Decision       `json:"decision"`
	CivicRelevance   CivicRelevance `json:"civic_relevance"`
	CivicDomain      string         `json:"civic_domain"`
	ImageType        string         `json:"image_type"`
	ImageDescription string         `json:"image_description"`
	ReasonCode       *string        `json:"reason_code"`
}

// Validate enforces the relevance-gated description rule at the domain edge.
// A detailed description is permitted only for relevant images that continue
// to Model 2. Every early exit has an empty description and an explicit reason.
func (r Model1Result) Validate() error {
	if strings.TrimSpace(r.CivicDomain) == "" {
		return errors.New("model 1 civic_domain is required")
	}
	if strings.TrimSpace(r.ImageType) == "" {
		return errors.New("model 1 image_type is required")
	}

	switch r.Decision {
	case DecisionContinue:
		if r.CivicRelevance != CivicRelevanceRelevant {
			return fmt.Errorf("%s requires civic_relevance RELEVANT", DecisionContinue)
		}
		if strings.TrimSpace(r.ImageDescription) == "" {
			return errors.New("CONTINUE requires a non-empty image_description")
		}
		if r.ReasonCode != nil {
			return errors.New("CONTINUE must use a null reason_code")
		}
	case DecisionEarlyExit:
		if r.ImageDescription != "" {
			return errors.New("EARLY_EXIT requires image_description to be exactly empty")
		}
		if r.ReasonCode == nil || strings.TrimSpace(*r.ReasonCode) == "" {
			return errors.New("EARLY_EXIT requires a non-empty reason_code")
		}
		if r.CivicRelevance != CivicRelevanceRelevant &&
			r.CivicRelevance != CivicRelevanceIrrelevant &&
			r.CivicRelevance != CivicRelevanceUncertain {
			return fmt.Errorf("unsupported civic_relevance %q", r.CivicRelevance)
		}
	default:
		return fmt.Errorf("unsupported model 1 decision %q", r.Decision)
	}

	return nil
}
