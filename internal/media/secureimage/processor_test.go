package secureimage

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"image"
	"image/color"
	"image/png"
	"testing"
	"time"

	secureimageapi "github.com/manintexxas/idiomatic-desain-pattern/03-SecureImage"
)

func TestProcessorSanitizesPNGAndPreservesOriginal(t *testing.T) {
	source := image.NewRGBA(image.Rect(0, 0, 80, 48))
	for y := 0; y < 48; y++ {
		for x := 0; x < 80; x++ {
			source.Set(x, y, color.RGBA{R:uint8(x*3), G:uint8(y*5), B:uint8(x+y), A:255})
		}
	}
	var encoded bytes.Buffer
	if err := png.Encode(&encoded, source); err != nil { t.Fatal(err) }
	original := bytes.Clone(encoded.Bytes())
	sum := sha256.Sum256(original)

	result, err := NewProcessor().Process(context.Background(), original)
	if err != nil { t.Fatalf("Process() error = %v", err) }
	if !bytes.Equal(original, encoded.Bytes()) { t.Fatal("original source bytes were modified") }
	if result.Evidence.Fingerprint.OriginalSHA256 != hex.EncodeToString(sum[:]) {
		t.Fatalf("original SHA256 = %q", result.Evidence.Fingerprint.OriginalSHA256)
	}
	if result.Evidence.Fingerprint.OriginalFormat != "png" { t.Fatalf("format = %q", result.Evidence.Fingerprint.OriginalFormat) }
	if result.Evidence.Fingerprint.OriginalWidth != 80 || result.Evidence.Fingerprint.OriginalHeight != 48 {
		t.Fatalf("source dimensions = %dx%d", result.Evidence.Fingerprint.OriginalWidth, result.Evidence.Fingerprint.OriginalHeight)
	}
	if result.SanitizedExtension != ".png" || len(result.SanitizedBytes) == 0 {
		t.Fatalf("sanitized output missing: extension=%q bytes=%d", result.SanitizedExtension, len(result.SanitizedBytes))
	}
	if result.Evidence.SourceReport.Processing == nil || result.Evidence.SourceReport.Processing.VerificationState != "passed" {
		t.Fatalf("sanitization was not verified: %+v", result.Evidence.SourceReport.Processing)
	}
	if result.Evidence.Correlation.ExactDuplicateSHA256 != result.Evidence.Fingerprint.OriginalSHA256 {
		t.Fatal("exact duplicate key differs from original hash")
	}
}

func TestProcessorRejectsEmptyAndOversizedInput(t *testing.T) {
	processor := NewProcessor()
	if _, err := processor.Process(context.Background(), nil); !errors.Is(err, secureimageapi.ErrEmptyInput) {
		t.Fatalf("empty input error = %v", err)
	}
	if _, err := processor.Process(context.Background(), make([]byte, MaxInputBytes+1)); !errors.Is(err, secureimageapi.ErrInputTooLarge) {
		t.Fatalf("oversized input error = %v", err)
	}
}

func TestProcessorHonorsCanceledContext(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	if _, err := NewProcessor().Process(ctx, []byte("not an image")); !errors.Is(err, context.Canceled) {
		t.Fatalf("error = %v", err)
	}
}

func TestProcessorRejectsNilContextAndReceiver(t *testing.T) {
	if _, err := NewProcessor().Process(nil, []byte("x")); !errors.Is(err, ErrNilContext) { t.Fatalf("nil context error = %v", err) }
	var processor *Processor
	if _, err := processor.Process(context.Background(), []byte("x")); !errors.Is(err, ErrNilProcessor) { t.Fatalf("nil receiver error = %v", err) }
}

func TestDetectEditingFootprintClassifiesPhotoshopAsEditorCandidate(t *testing.T) {
	software := "Adobe Photoshop 2026"
	report := secureimageapi.MetadataReport{
		Sources: []secureimageapi.SourceResult{{Source: secureimageapi.SourceEXIF, State: secureimageapi.ExtractionCompleted}},
		Metadata: secureimageapi.ExtractedMetadata{Software: []secureimageapi.StringObservation{{
			Source: secureimageapi.SourceEXIF, State: secureimageapi.FieldPresent, Name: "software", Value: &software,
		}}},
	}
	footprint := detectEditingFootprint(report)
	if footprint.Status != FootprintCandidatesFound || len(footprint.Indicators) != 1 {
		t.Fatalf("unexpected footprint: %+v", footprint)
	}
	indicator := footprint.Indicators[0]
	if indicator.Code != "IMAGE_EDITOR_DECLARED" ||
		indicator.Category != FootprintImageEditor ||
		indicator.MatchStrength != FootprintMatchStrong {
		t.Fatalf("unexpected editor candidate: %+v", indicator)
	}
}

func TestDetectEditingFootprintClassifiesDeclaredAIGenerator(t *testing.T) {
	software := "Stable Diffusion WebUI"
	report := secureimageapi.MetadataReport{
		Sources: []secureimageapi.SourceResult{{Source: secureimageapi.SourceEXIF, State: secureimageapi.ExtractionCompleted}},
		Metadata: secureimageapi.ExtractedMetadata{Software: []secureimageapi.StringObservation{{
			Source: secureimageapi.SourceEXIF, State: secureimageapi.FieldPresent, Value: &software,
		}}},
	}
	footprint := detectEditingFootprint(report)
	if len(footprint.Indicators) != 1 {
		t.Fatalf("unexpected footprint: %+v", footprint)
	}
	indicator := footprint.Indicators[0]
	if indicator.Code != "AI_IMAGE_GENERATOR_DECLARED" ||
		indicator.Category != FootprintAIGenerator ||
		indicator.MatchStrength != FootprintMatchStrong {
		t.Fatalf("unexpected AI candidate: %+v", indicator)
	}
}

func TestUnknownCameraSoftwareIsNotAnEditingCandidate(t *testing.T) {
	software := "Samsung Camera"
	report := secureimageapi.MetadataReport{
		Sources: []secureimageapi.SourceResult{{Source: secureimageapi.SourceEXIF, State: secureimageapi.ExtractionCompleted}},
		Metadata: secureimageapi.ExtractedMetadata{Software: []secureimageapi.StringObservation{{
			Source: secureimageapi.SourceEXIF, State: secureimageapi.FieldPresent, Value: &software,
		}}},
	}
	footprint := detectEditingFootprint(report)
	if footprint.Status != FootprintNoStrongCandidate || len(footprint.Indicators) != 0 {
		t.Fatalf("camera software was incorrectly classified: %+v", footprint)
	}
	if len(footprint.DeclaredSoftware) != 1 || footprint.DeclaredSoftware[0] != software {
		t.Fatalf("unknown software declaration was not retained: %+v", footprint.DeclaredSoftware)
	}
}

func TestSoftwareMarkerRequiresIdentifierBoundaries(t *testing.T) {
	if hasSoftwareMarker("myphotoshopclone", "photoshop") {
		t.Fatal("embedded substring was incorrectly matched")
	}
	if !hasSoftwareMarker("exported with adobe photoshop 2026", "photoshop") {
		t.Fatal("standalone application name did not match")
	}
}

func TestMissingMetadataIsNotMarkedClean(t *testing.T) {
	footprint := detectEditingFootprint(secureimageapi.MetadataReport{
		Sources: []secureimageapi.SourceResult{{Source:secureimageapi.SourceEXIF, State:secureimageapi.ExtractionAbsent}},
	})
	if footprint.Status != FootprintMetadataUnavailable { t.Fatalf("status = %q", footprint.Status) }
}

func TestCorrelationHintsKeepTimezoneAndGPSEvidence(t *testing.T) {
	lat, lon, dop := -6.2, 106.8, 1.2
	accuracy := secureimageapi.Rational{Ratio:4.5}
	status, mode, satellites, datum := "A", "3D", "08", "WGS-84"
	makeValue, modelValue := "Canon", "EOS R5"
	captured := time.Date(2026, 12, 17, 10, 30, 0, 0, time.FixedZone("UTC+07", 7*60*60))
	gpsTime := time.Date(2026, 12, 17, 3, 30, 0, 0, time.UTC)
	report := secureimageapi.MetadataReport{Metadata:secureimageapi.ExtractedMetadata{
		CaptureTime: []secureimageapi.TimeObservation{{
			Source:secureimageapi.SourceEXIF, Kind:secureimageapi.TimeOriginal, State:secureimageapi.FieldPresent, Parsed:&captured, HasOffset:true,
		}},
		GPS: []secureimageapi.GPSObservation{{
			Source:secureimageapi.SourceEXIF, State:secureimageapi.FieldPresent, PositionState:secureimageapi.FieldPresent,
			Latitude:&lat, Longitude:&lon, PositioningError:&accuracy, DOP:&dop, Timestamp:&gpsTime,
			Status:&status, MeasureMode:&mode, Satellites:&satellites, MapDatum:&datum,
		}},
		Devices: []secureimageapi.DeviceObservation{{Source:secureimageapi.SourceEXIF, State:secureimageapi.FieldPresent, Make:&makeValue, Model:&modelValue}},
	}}
	hints := buildCorrelationHints("abc", report)
	if len(hints.CaptureTimes) != 1 || hints.CaptureTimes[0].UTC == nil || !hints.CaptureTimes[0].UTC.Equal(gpsTime) {
		t.Fatalf("offset-aware capture time not normalized: %+v", hints.CaptureTimes)
	}
	if len(hints.GPSLocations) != 1 || hints.GPSLocations[0].Latitude != lat || hints.GPSLocations[0].Longitude != lon {
		t.Fatalf("GPS evidence was not preserved: %+v", hints.GPSLocations)
	}
	if hints.GPSLocations[0].AccuracyMeters == nil || *hints.GPSLocations[0].AccuracyMeters != 4.5 {
		t.Fatalf("GPS positioning error missing: %+v", hints.GPSLocations[0])
	}
	if len(hints.DeviceCandidates) != 1 || hints.DeviceCandidates[0].Make != "Canon" || hints.DeviceCandidates[0].Model != "EOS R5" {
		t.Fatalf("camera evidence missing: %+v", hints.DeviceCandidates)
	}
}

func TestCaptureTimeWithoutOffsetIsNeverConvertedToUTC(t *testing.T) {
	captured := time.Date(2026, 12, 17, 10, 30, 0, 0, time.UTC)
	report := secureimageapi.MetadataReport{Metadata:secureimageapi.ExtractedMetadata{
		CaptureTime: []secureimageapi.TimeObservation{{
			Source:secureimageapi.SourceEXIF, Kind:secureimageapi.TimeOriginal, State:secureimageapi.FieldPresent, Parsed:&captured, HasOffset:false,
		}},
	}}
	hints := buildCorrelationHints("abc", report)
	if len(hints.CaptureTimes) != 1 || hints.CaptureTimes[0].UTC != nil {
		t.Fatalf("timezone-free timestamp was incorrectly normalized: %+v", hints.CaptureTimes)
	}
}
