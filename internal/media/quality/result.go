package quality

// Status is the aggregate decision produced by CheckImageQuality.
type Status string

const (
	StatusSuitable       Status = "SUITABLE"
	StatusReviewRequired Status = "REVIEW_REQUIRED"
	StatusUnsuitable     Status = "UNSUITABLE"
)

// AspectStatus describes the outcome for one visual-quality aspect.
type AspectStatus string

const (
	AspectPass          AspectStatus = "PASS"
	AspectReview        AspectStatus = "REVIEW"
	AspectFail          AspectStatus = "FAIL"
	AspectNotAssessable AspectStatus = "NOT_ASSESSABLE"
)

// AspectResult contains one metric and its assessment.
type AspectResult struct {
	Status AspectStatus `json:"status"`
	Value  float64      `json:"value"`
	Unit   string       `json:"unit"`
	Note   string       `json:"note,omitempty"`
}

// LightingResult reports exposure and clipping measurements.
type LightingResult struct {
	Status              AspectStatus `json:"status"`
	MeanLuminance       float64      `json:"mean_luminance"`
	UnderexposedPercent float64      `json:"underexposed_percent"`
	OverexposedPercent  float64      `json:"overexposed_percent"`
	Note                string       `json:"note,omitempty"`
}

// ImageQualityResult is the complete, endpoint-independent quality report.
type ImageQualityResult struct {
	Status   Status         `json:"status"`
	Blur     AspectResult   `json:"blur"`
	Focus    AspectResult   `json:"focus"`
	Lighting LightingResult `json:"lighting"`
	Contrast AspectResult   `json:"contrast"`
}
