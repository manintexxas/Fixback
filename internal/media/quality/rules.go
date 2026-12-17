package quality

const (
	// The checker samples a bounded grayscale copy to keep CPU and memory use
	// predictable even when the decoded source image is very large.
	maximumSampleDimension = 512

	// Blur/focus cannot be inferred reliably from a region with almost no
	// edges or tonal variation. Such a region is marked NOT_ASSESSABLE.
	minimumEdgeDensityPercent = 0.50
	minimumTextureStdDev      = 8.0

	// Laplacian variance thresholds are heuristic indicators, not a promise
	// that the semantic subject is in focus.
	blurFailVariance   = 40.0
	blurReviewVariance = 1800.0

	focusFailVariance   = 40.0
	focusReviewVariance = 1800.0

	// Pixel luminance is measured on an 8-bit 0..255 scale.
	underexposedThreshold = 12.0
	overexposedThreshold  = 243.0

	severeUnderexposedPercent = 95.0
	severeOverexposedPercent  = 95.0
	reviewClippingPercent     = 25.0

	severeDarkMean   = 10.0
	severeBrightMean = 245.0
	reviewDarkMean   = 32.0
	reviewBrightMean = 224.0

	contrastFailStdDev   = 3.0
	contrastReviewStdDev = 18.0
)
