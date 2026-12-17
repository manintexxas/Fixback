package quality

import (
	"image"
	"image/color"
	"testing"
)

func TestCheckImageQualitySharpDetailedImage(t *testing.T) {
	img := checkerboard(256, 256, 8)

	result, err := CheckImageQuality(img)
	if err != nil {
		t.Fatalf("CheckImageQuality() error = %v", err)
	}
	if result.Status != StatusSuitable {
		t.Fatalf("status = %q, want %q; result: %+v", result.Status, StatusSuitable, result)
	}
	if result.Blur.Status != AspectPass {
		t.Fatalf("blur status = %q, want PASS", result.Blur.Status)
	}
	if result.Focus.Status != AspectPass {
		t.Fatalf("focus status = %q, want PASS", result.Focus.Status)
	}
}

func TestCheckImageQualityBlurredImageNeedsReview(t *testing.T) {
	source := checkerboard(256, 256, 12)
	blurred := image.NewGray(source.Bounds())

	// A 5x5 box filter creates a deterministic softened image without
	// relying on external image-processing dependencies.
	for y := 2; y < source.Bounds().Dy()-2; y++ {
		for x := 2; x < source.Bounds().Dx()-2; x++ {
			var total int
			for dy := -2; dy <= 2; dy++ {
				for dx := -2; dx <= 2; dx++ {
					total += int(source.GrayAt(x+dx, y+dy).Y)
				}
			}
			blurred.SetGray(x, y, color.Gray{Y: uint8(total / 25)})
		}
	}

	result, err := CheckImageQuality(blurred)
	if err != nil {
		t.Fatalf("CheckImageQuality() error = %v", err)
	}
	if result.Blur.Status != AspectReview {
		t.Fatalf("blur status = %q, want REVIEW; metric = %.2f", result.Blur.Status, result.Blur.Value)
	}
}

func TestCheckImageQualitySeverelyDarkImage(t *testing.T) {
	img := image.NewGray(image.Rect(0, 0, 128, 128))
	for y := 0; y < 128; y++ {
		for x := 0; x < 128; x++ {
			img.SetGray(x, y, color.Gray{Y: 2})
		}
	}

	result, err := CheckImageQuality(img)
	if err != nil {
		t.Fatalf("CheckImageQuality() error = %v", err)
	}
	if result.Status != StatusUnsuitable {
		t.Fatalf("status = %q, want %q", result.Status, StatusUnsuitable)
	}
	if result.Lighting.Status != AspectFail {
		t.Fatalf("lighting status = %q, want FAIL", result.Lighting.Status)
	}
}

func TestCheckImageQualityLowContrastNeedsReview(t *testing.T) {
	img := image.NewGray(image.Rect(0, 0, 128, 128))
	for y := 0; y < 128; y++ {
		for x := 0; x < 128; x++ {
			img.SetGray(x, y, color.Gray{Y: uint8(100 + (x % 12))})
		}
	}

	result, err := CheckImageQuality(img)
	if err != nil {
		t.Fatalf("CheckImageQuality() error = %v", err)
	}
	if result.Status != StatusReviewRequired {
		t.Fatalf("status = %q, want %q; result: %+v", result.Status, StatusReviewRequired, result)
	}
	if result.Contrast.Status != AspectReview {
		t.Fatalf("contrast status = %q, want REVIEW", result.Contrast.Status)
	}
}

func TestCheckImageQualityRejectsNilImage(t *testing.T) {
	if _, err := CheckImageQuality(nil); err != ErrInvalidImage {
		t.Fatalf("error = %v, want %v", err, ErrInvalidImage)
	}
}

func checkerboard(width, height, squareSize int) *image.Gray {
	img := image.NewGray(image.Rect(0, 0, width, height))
	for y := 0; y < height; y++ {
		for x := 0; x < width; x++ {
			value := uint8(0)
			if (x/squareSize+y/squareSize)%2 == 0 {
				value = 255
			}
			img.SetGray(x, y, color.Gray{Y: value})
		}
	}
	return img
}
