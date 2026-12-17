package domain

import (
	"errors"
	"fmt"
	"strings"
)

// Model1Input is the only AI-domain input that contains image bytes.
// Both fields are excluded from generic JSON serialization to avoid leakage.
type Model1Input struct {
	ImageBytes []byte `json:"-"`
	MIMEType   string `json:"-"`
}

func (in Model1Input) Validate() error {
	if len(in.ImageBytes) == 0 {
		return errors.New("model 1 image bytes are empty")
	}
	if strings.TrimSpace(in.MIMEType) == "" {
		return errors.New("model 1 MIME type is required")
	}
	if !strings.HasPrefix(strings.ToLower(strings.TrimSpace(in.MIMEType)), "image/") {
		return errors.New("model 1 MIME type must be an image media type")
	}
	return nil
}

// Model1Result is Model 1's JSON contract. EARLY_EXIT always has an empty
// description under the stricter FIXBACK instruction adopted for migration.
type Model1Result struct {
	Decision         Decision       `json:"decision"`
	CivicRelevance   CivicRelevance `json:"civic_relevance"`
	CivicDomain      string         `json:"civic_domain"`
	ImageType        string         `json:"image_type"`
	ImageDescription string         `json:"image_description"`
	ReasonCode       *string        `json:"reason_code"`
}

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
	default:
		return fmt.Errorf("unsupported model 1 decision %q", r.Decision)
	}
	return nil
}
