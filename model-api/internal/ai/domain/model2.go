package domain

import (
	"errors"
	"strings"
)

// Model2Input contains only the description produced by Model 1.
// It intentionally has no image bytes, URL, or image reference.
type Model2Input struct {
	ImageDescription string `json:"image_description"`
}

func (in Model2Input) Validate() error {
	if strings.TrimSpace(in.ImageDescription) == "" {
		return errors.New("model 2 requires a non-empty model 1 image_description")
	}
	return nil
}
