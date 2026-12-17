package quality

import (
	"image"
	"math"
)

type sampledImage struct {
	width     int
	height    int
	luminance []float64
}

type regionMetrics struct {
	meanLuminance float64
	stdDev        float64
	underPercent  float64
	overPercent   float64
	laplacianVar  float64
	edgeDensity   float64
}

func sampleGrayscale(src image.Image) sampledImage {
	bounds := src.Bounds()
	originalWidth := bounds.Dx()
	originalHeight := bounds.Dy()

	scale := math.Min(
		1,
		float64(maximumSampleDimension)/float64(max(originalWidth, originalHeight)),
	)
	width := max(1, int(math.Round(float64(originalWidth)*scale)))
	height := max(1, int(math.Round(float64(originalHeight)*scale)))

	samples := sampledImage{
		width:     width,
		height:    height,
		luminance: make([]float64, width*height),
	}

	for y := 0; y < height; y++ {
		sourceY := bounds.Min.Y + min(originalHeight-1, int((float64(y)+0.5)*float64(originalHeight)/float64(height)))
		for x := 0; x < width; x++ {
			sourceX := bounds.Min.X + min(originalWidth-1, int((float64(x)+0.5)*float64(originalWidth)/float64(width)))
			samples.luminance[y*width+x] = pixelLuminance(src, sourceX, sourceY)
		}
	}

	return samples
}

func pixelLuminance(src image.Image, x, y int) float64 {
	red, green, blue, alpha := src.At(x, y).RGBA()

	// RGBA returns alpha-premultiplied channel values. Composite transparent
	// pixels over white before calculating luminance.
	const channelMax = float64(65535)
	const channelScale = 1.0 / 257.0
	transparency := channelMax - float64(alpha)
	red8 := (float64(red) + transparency) * channelScale
	green8 := (float64(green) + transparency) * channelScale
	blue8 := (float64(blue) + transparency) * channelScale

	return 0.2126*red8 + 0.7152*green8 + 0.0722*blue8
}

func measureRegion(samples sampledImage, x0, y0, x1, y1 int) regionMetrics {
	x0 = clampInt(x0, 0, samples.width)
	y0 = clampInt(y0, 0, samples.height)
	x1 = clampInt(x1, x0, samples.width)
	y1 = clampInt(y1, y0, samples.height)

	count := (x1 - x0) * (y1 - y0)
	if count <= 0 {
		return regionMetrics{}
	}

	var sum, sumSquared float64
	underexposed, overexposed := 0, 0
	for y := y0; y < y1; y++ {
		for x := x0; x < x1; x++ {
			value := samples.luminance[y*samples.width+x]
			sum += value
			sumSquared += value * value
			if value <= underexposedThreshold {
				underexposed++
			}
			if value >= overexposedThreshold {
				overexposed++
			}
		}
	}

	mean := sum / float64(count)
	variance := math.Max(0, sumSquared/float64(count)-mean*mean)

	var laplacianSum, laplacianSquared float64
	laplacianCount := 0
	var edgeCount, edgeCountSamples int

	for y := max(1, y0); y < min(samples.height-1, y1); y++ {
		for x := max(1, x0); x < min(samples.width-1, x1); x++ {
			index := y*samples.width + x
			center := samples.luminance[index]
			left := samples.luminance[index-1]
			right := samples.luminance[index+1]
			up := samples.luminance[index-samples.width]
			down := samples.luminance[index+samples.width]

			laplacian := 4*center - left - right - up - down
			laplacianSum += laplacian
			laplacianSquared += laplacian * laplacian
			laplacianCount++

			gradientX := math.Abs(right-left) / 2
			gradientY := math.Abs(down-up) / 2
			gradient := math.Hypot(gradientX, gradientY)
			if gradient >= 24 {
				edgeCount++
			}
			edgeCountSamples++
		}
	}

	var laplacianVariance float64
	if laplacianCount > 0 {
		laplacianMean := laplacianSum / float64(laplacianCount)
		laplacianVariance = math.Max(
			0,
			laplacianSquared/float64(laplacianCount)-laplacianMean*laplacianMean,
		)
	}

	var edgeDensity float64
	if edgeCountSamples > 0 {
		edgeDensity = 100 * float64(edgeCount) / float64(edgeCountSamples)
	}

	return regionMetrics{
		meanLuminance: mean,
		stdDev:        math.Sqrt(variance),
		underPercent:  100 * float64(underexposed) / float64(count),
		overPercent:   100 * float64(overexposed) / float64(count),
		laplacianVar:  laplacianVariance,
		edgeDensity:   edgeDensity,
	}
}

func clampInt(value, lower, upper int) int {
	return max(lower, min(value, upper))
}
