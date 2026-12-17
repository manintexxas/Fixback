// Package quality evaluates basic visual quality of an already decoded image.
// It is independent from HTTP handlers, upload endpoints, persistence and storage.
package quality

import (
	"errors"
	"image"
)

var ErrInvalidImage = errors.New("quality: image is nil or has empty dimensions")

// CheckImageQuality is the single public entry point for the quality checker.
// The caller is responsible for decoding the image before calling this function.
// Focus is estimated from the center region; it is not semantic subject detection.
func CheckImageQuality(src image.Image) (ImageQualityResult, error) {
	if src == nil || src.Bounds().Empty() {
		return ImageQualityResult{}, ErrInvalidImage
	}

	samples := sampleGrayscale(src)
	whole := measureRegion(samples, 0, 0, samples.width, samples.height)

	// Center-weighted sharpness is used as a practical focus proxy. It cannot
	// identify the intended subject or know whether the subject is off-center.
	center := measureRegion(
		samples,
		samples.width/4,
		samples.height/4,
		samples.width-samples.width/4,
		samples.height-samples.height/4,
	)

	result := ImageQualityResult{
		Blur: assessSharpness(
			whole.laplacianVar,
			whole.edgeDensity,
			whole.stdDev,
			"Laplacian variance",
			blurFailVariance,
			blurReviewVariance,
		),
		Focus: assessSharpness(
			center.laplacianVar,
			center.edgeDensity,
			center.stdDev,
			"Center-region Laplacian variance",
			focusFailVariance,
			focusReviewVariance,
		),
		Lighting: assessLighting(whole),
		Contrast: assessContrast(whole.stdDev),
	}

	result.Status = aggregateStatus(result)
	return result, nil
}

func assessSharpness(
	variance, edgeDensity, contrast float64,
	metricName string,
	failThreshold, reviewThreshold float64,
) AspectResult {
	assessment := AspectResult{
		Value: variance,
		Unit:  "variance",
	}

	if edgeDensity < minimumEdgeDensityPercent || contrast < minimumTextureStdDev {
		assessment.Status = AspectNotAssessable
		assessment.Note = "Insufficient visible texture to estimate sharpness reliably."
		return assessment
	}

	switch {
	case variance < failThreshold:
		assessment.Status = AspectFail
		assessment.Note = "Very low edge sharpness; strong blur or focus loss is likely."
	case variance < reviewThreshold:
		assessment.Status = AspectReview
		assessment.Note = "Edge sharpness is low; inspect the image manually."
	default:
		assessment.Status = AspectPass
		assessment.Note = metricName + " is within the current heuristic range."
	}

	return assessment
}

func assessLighting(metrics regionMetrics) LightingResult {
	result := LightingResult{
		MeanLuminance:       metrics.meanLuminance,
		UnderexposedPercent: metrics.underPercent,
		OverexposedPercent:  metrics.overPercent,
		Status:              AspectPass,
	}

	switch {
	case metrics.meanLuminance <= severeDarkMean && metrics.underPercent >= severeUnderexposedPercent:
		result.Status = AspectFail
		result.Note = "Almost the entire image is severely underexposed."
	case metrics.meanLuminance >= severeBrightMean && metrics.overPercent >= severeOverexposedPercent:
		result.Status = AspectFail
		result.Note = "Almost the entire image is severely overexposed."
	case metrics.meanLuminance < reviewDarkMean ||
		metrics.meanLuminance > reviewBrightMean ||
		(metrics.underPercent >= reviewClippingPercent && metrics.meanLuminance < 96) ||
		(metrics.overPercent >= reviewClippingPercent && metrics.meanLuminance > 159):
		result.Status = AspectReview
		result.Note = "Exposure or clipped highlights/shadows may hide important details."
	default:
		result.Note = "Average exposure and clipping are within the current heuristic range."
	}

	return result
}

func assessContrast(stdDev float64) AspectResult {
	result := AspectResult{
		Value: stdDev,
		Unit:  "luminance standard deviation",
	}

	switch {
	case stdDev < contrastFailStdDev:
		result.Status = AspectFail
		result.Note = "The image has almost no tonal separation."
	case stdDev < contrastReviewStdDev:
		result.Status = AspectReview
		result.Note = "Low tonal separation may make details difficult to distinguish."
	default:
		result.Status = AspectPass
		result.Note = "Tonal separation is within the current heuristic range."
	}

	return result
}

func aggregateStatus(result ImageQualityResult) Status {
	statuses := []AspectStatus{
		result.Blur.Status,
		result.Focus.Status,
		result.Lighting.Status,
		result.Contrast.Status,
	}

	hasReview := false
	for _, status := range statuses {
		switch status {
		case AspectFail:
			return StatusUnsuitable
		case AspectReview, AspectNotAssessable:
			hasReview = true
		}
	}

	if hasReview {
		return StatusReviewRequired
	}
	return StatusSuitable
}
