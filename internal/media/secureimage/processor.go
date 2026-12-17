// Package secureimage adapts the public 03-SecureImage API for FIXBACK.
package secureimage

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"math"
	"strings"
	"time"

	secureimageapi "github.com/manintexxas/idiomatic-desain-pattern/03-SecureImage"
)

const (
	MaxInputBytes = secureimageapi.MaxInputBytes
	defaultJPEGQuality = 90
)

var (
	ErrNilContext = errors.New("secure image: context is nil")
	ErrNilProcessor = errors.New("secure image: processor is nil")
	ErrEmptyInput = secureimageapi.ErrEmptyInput
	ErrInputTooLarge = secureimageapi.ErrInputTooLarge
	ErrUnsupportedFormat = secureimageapi.ErrUnsupportedFormat
	ErrEmptySanitizedOutput = errors.New("secure image: dependency returned an empty sanitized image")
	ErrMissingProcessingReport = errors.New("secure image: dependency returned no processing report")
)

type Processor struct {
	jpegQuality int
}

// NewProcessor returns a stateless adapter using JPEG quality 90 and all
// available EXIF tags. GPS extraction is always enabled by 03-SecureImage.
func NewProcessor() *Processor {
	return &Processor{jpegQuality: defaultJPEGQuality}
}

// Result keeps the sanitized derivative separate from the source evidence.
// SanitizedBytes is excluded from JSON so callers must explicitly decide
// where and how to store it.
type Result struct {
	Evidence           EvidenceSnapshot `json:"evidence"`
	SanitizedExtension string           `json:"sanitized_extension"`
	SanitizedBytes     []byte           `json:"-"`
}

type EvidenceSnapshot struct {
	SchemaVersion    int                           `json:"schema_version"`
	Fingerprint      ImageFingerprint              `json:"fingerprint"`
	Correlation      CorrelationHints               `json:"correlation_hints"`
	EditingFootprint EditingFootprint               `json:"editing_footprint"`
	SourceReport     secureimageapi.MetadataReport  `json:"source_report"`
}

type ImageFingerprint struct {
	OriginalSHA256     string `json:"original_sha256"`
	OriginalSizeBytes  int64  `json:"original_size_bytes"`
	OriginalFormat     string `json:"original_format"`
	OriginalWidth      int    `json:"original_width,omitempty"`
	OriginalHeight     int    `json:"original_height,omitempty"`
	SanitizedSHA256    string `json:"sanitized_sha256,omitempty"`
	SanitizedSizeBytes int64  `json:"sanitized_size_bytes,omitempty"`
	SanitizedFormat    string `json:"sanitized_format,omitempty"`
	SanitizedWidth     int    `json:"sanitized_width,omitempty"`
	SanitizedHeight    int    `json:"sanitized_height,omitempty"`
}

type CorrelationHints struct {
	ExactDuplicateSHA256 string            `json:"exact_duplicate_sha256"`
	CaptureTimes         []CaptureTimeHint `json:"capture_times,omitempty"`
	GPSLocations         []GPSLocationHint `json:"gps_locations,omitempty"`
	DeviceCandidates     []DeviceHint      `json:"device_candidates,omitempty"`
}

type CaptureTimeHint struct {
	Kind              string     `json:"kind"`
	State             string     `json:"state"`
	Parsed            *time.Time `json:"parsed,omitempty"`
	HasTimezoneOffset bool       `json:"has_timezone_offset"`
	UTC               *time.Time `json:"utc,omitempty"`
}

type GPSLocationHint struct {
	Latitude        float64    `json:"latitude"`
	Longitude       float64    `json:"longitude"`
	PositionState   string     `json:"position_state"`
	AccuracyMeters  *float64   `json:"accuracy_meters,omitempty"`
	DOP             *float64   `json:"dop,omitempty"`
	GPSTimestampUTC *time.Time `json:"gps_timestamp_utc,omitempty"`
	Status          *string    `json:"status,omitempty"`
	MeasureMode     *string    `json:"measure_mode,omitempty"`
	Satellites      *string    `json:"satellites,omitempty"`
	MapDatum        *string    `json:"map_datum,omitempty"`
}

type DeviceHint struct {
	Make  string `json:"make,omitempty"`
	Model string `json:"model,omitempty"`
}

type FootprintStatus string

const (
	FootprintMetadataUnavailable FootprintStatus = "METADATA_UNAVAILABLE"
	FootprintNoStrongCandidate   FootprintStatus = "NO_STRONG_CANDIDATE"
	FootprintCandidatesFound     FootprintStatus = "CANDIDATES_FOUND"
)

type FootprintCategory string

const (
	FootprintImageEditor FootprintCategory = "IMAGE_EDITOR"
	FootprintAIGenerator FootprintCategory = "AI_IMAGE_GENERATOR"
)

type EditingFootprint struct {
	Status           FootprintStatus     `json:"status"`
	DeclaredSoftware []string            `json:"declared_software,omitempty"`
	Indicators       []FootprintIndicator `json:"indicators,omitempty"`
	Caveat           string              `json:"caveat"`
}

type FootprintMatchStrength string

const FootprintMatchStrong FootprintMatchStrength = "STRONG_METADATA_MATCH"

type FootprintIndicator struct {
	Code          string                 `json:"code"`
	Category      FootprintCategory      `json:"category"`
	MatchStrength FootprintMatchStrength `json:"match_strength"`
	Source        string                 `json:"source"`
	Value         string                 `json:"value"`
}

type softwareMarker struct {
	needle   string
	code     string
	category FootprintCategory
}

var knownSoftwareMarkers = []softwareMarker{
	// Known image-editing tools. A match records a metadata candidate only.
	{needle: "photoshop", code: "IMAGE_EDITOR_DECLARED", category: FootprintImageEditor},
	{needle: "lightroom", code: "IMAGE_EDITOR_DECLARED", category: FootprintImageEditor},
	{needle: "camera raw", code: "IMAGE_EDITOR_DECLARED", category: FootprintImageEditor},
	{needle: "affinity photo", code: "IMAGE_EDITOR_DECLARED", category: FootprintImageEditor},
	{needle: "capture one", code: "IMAGE_EDITOR_DECLARED", category: FootprintImageEditor},
	{needle: "gimp", code: "IMAGE_EDITOR_DECLARED", category: FootprintImageEditor},
	{needle: "snapseed", code: "IMAGE_EDITOR_DECLARED", category: FootprintImageEditor},
	{needle: "picsart", code: "IMAGE_EDITOR_DECLARED", category: FootprintImageEditor},
	{needle: "canva", code: "IMAGE_EDITOR_DECLARED", category: FootprintImageEditor},
	{needle: "pixelmator", code: "IMAGE_EDITOR_DECLARED", category: FootprintImageEditor},
	{needle: "paint.net", code: "IMAGE_EDITOR_DECLARED", category: FootprintImageEditor},
	{needle: "luminar", code: "IMAGE_EDITOR_DECLARED", category: FootprintImageEditor},
	{needle: "dxo photolab", code: "IMAGE_EDITOR_DECLARED", category: FootprintImageEditor},
	{needle: "topaz photo ai", code: "IMAGE_EDITOR_DECLARED", category: FootprintImageEditor},
	{needle: "photopea", code: "IMAGE_EDITOR_DECLARED", category: FootprintImageEditor},
	{needle: "darktable", code: "IMAGE_EDITOR_DECLARED", category: FootprintImageEditor},

	// Known image generators. Generic vendor or platform names are excluded.
	{needle: "stable diffusion", code: "AI_IMAGE_GENERATOR_DECLARED", category: FootprintAIGenerator},
	{needle: "automatic1111", code: "AI_IMAGE_GENERATOR_DECLARED", category: FootprintAIGenerator},
	{needle: "midjourney", code: "AI_IMAGE_GENERATOR_DECLARED", category: FootprintAIGenerator},
	{needle: "dall-e", code: "AI_IMAGE_GENERATOR_DECLARED", category: FootprintAIGenerator},
	{needle: "dall·e", code: "AI_IMAGE_GENERATOR_DECLARED", category: FootprintAIGenerator},
	{needle: "adobe firefly", code: "AI_IMAGE_GENERATOR_DECLARED", category: FootprintAIGenerator},
	{needle: "leonardo ai", code: "AI_IMAGE_GENERATOR_DECLARED", category: FootprintAIGenerator},
	{needle: "leonardo.ai", code: "AI_IMAGE_GENERATOR_DECLARED", category: FootprintAIGenerator},
	{needle: "ideogram", code: "AI_IMAGE_GENERATOR_DECLARED", category: FootprintAIGenerator},
	{needle: "comfyui", code: "AI_IMAGE_GENERATOR_DECLARED", category: FootprintAIGenerator},
	{needle: "fooocus", code: "AI_IMAGE_GENERATOR_DECLARED", category: FootprintAIGenerator},
	{needle: "invokeai", code: "AI_IMAGE_GENERATOR_DECLARED", category: FootprintAIGenerator},
}

// Process extracts evidence from the original bytes, then sanitizes a
// derivative. 03-SecureImage is synchronous; context cancellation is checked
// before and after processing but cannot interrupt its internal decode.
func (p *Processor) Process(ctx context.Context, original []byte) (Result, error) {
	if p == nil {
		return Result{}, ErrNilProcessor
	}
	if ctx == nil {
		return Result{}, ErrNilContext
	}
	if err := ctx.Err(); err != nil {
		return Result{}, err
	}
	if len(original) == 0 {
		return Result{}, secureimageapi.ErrEmptyInput
	}
	if int64(len(original)) > MaxInputBytes {
		return Result{}, fmt.Errorf("%w: maximum is %d bytes", secureimageapi.ErrInputTooLarge, MaxInputBytes)
	}

	format, err := secureimageapi.DetectFormat(original)
	if err != nil {
		return Result{}, fmt.Errorf("detect source format: %w", err)
	}

	processed, processErr := secureimageapi.ProcessImage(original, secureimageapi.Options{
		IncludeRawTags: true,
		JPEGQuality:    p.jpegQuality,
	})

	evidence := buildEvidenceSnapshot(original, string(format), processed.Report)
	result := Result{
		Evidence:           evidence,
		SanitizedExtension: processed.Extension,
		SanitizedBytes:     processed.Content,
	}
	if processErr != nil {
		return result, fmt.Errorf("process source image: %w", processErr)
	}
	if len(processed.Content) == 0 {
		return result, ErrEmptySanitizedOutput
	}
	if processed.Report.Processing == nil {
		return result, ErrMissingProcessingReport
	}
	if err := ctx.Err(); err != nil {
		return result, err
	}
	return result, nil
}

func buildEvidenceSnapshot(original []byte, format string, report secureimageapi.MetadataReport) EvidenceSnapshot {
	sum := sha256.Sum256(original)
	originalHash := hex.EncodeToString(sum[:])
	fingerprint := ImageFingerprint{
		OriginalSHA256:    originalHash,
		OriginalSizeBytes: int64(len(original)),
		OriginalFormat:    format,
	}
	if report.Processing != nil {
		processing := report.Processing
		fingerprint.SanitizedSHA256 = processing.OutputSHA256
		fingerprint.SanitizedSizeBytes = processing.OutputSizeBytes
		fingerprint.SanitizedFormat = processing.OutputFormat
		fingerprint.SanitizedWidth = processing.OutputWidth
		fingerprint.SanitizedHeight = processing.OutputHeight
		fingerprint.OriginalWidth = processing.OutputWidth
		fingerprint.OriginalHeight = processing.OutputHeight
		if processing.OrientationValue >= 5 && processing.OrientationValue <= 8 {
			fingerprint.OriginalWidth, fingerprint.OriginalHeight =
				fingerprint.OriginalHeight, fingerprint.OriginalWidth
		}
	}
	return EvidenceSnapshot{
		SchemaVersion:    1,
		Fingerprint:      fingerprint,
		Correlation:      buildCorrelationHints(originalHash, report),
		EditingFootprint: detectEditingFootprint(report),
		SourceReport:     report,
	}
}

func buildCorrelationHints(originalHash string, report secureimageapi.MetadataReport) CorrelationHints {
	hints := CorrelationHints{
		ExactDuplicateSHA256: originalHash,
		CaptureTimes:         make([]CaptureTimeHint, 0, len(report.Metadata.CaptureTime)),
		GPSLocations:         make([]GPSLocationHint, 0, len(report.Metadata.GPS)),
		DeviceCandidates:     make([]DeviceHint, 0, len(report.Metadata.Devices)),
	}
	for _, observation := range report.Metadata.CaptureTime {
		hint := CaptureTimeHint{
			Kind:              timeKindName(observation.Kind),
			State:             observation.State.String(),
			HasTimezoneOffset: observation.HasOffset,
		}
		if observation.Parsed != nil {
			parsed := *observation.Parsed
			hint.Parsed = &parsed
			if observation.HasOffset {
				utc := parsed.UTC()
				hint.UTC = &utc
			}
		}
		hints.CaptureTimes = append(hints.CaptureTimes, hint)
	}
	for _, observation := range report.Metadata.GPS {
		if observation.Latitude == nil || observation.Longitude == nil ||
			observation.PositionState != secureimageapi.FieldPresent {
			continue
		}
		hint := GPSLocationHint{
			Latitude:      *observation.Latitude,
			Longitude:     *observation.Longitude,
			PositionState: observation.PositionState.String(),
			DOP:           cloneFloat(observation.DOP),
			Status:        cloneString(observation.Status),
			MeasureMode:   cloneString(observation.MeasureMode),
			Satellites:    cloneString(observation.Satellites),
			MapDatum:      cloneString(observation.MapDatum),
		}
		if observation.PositioningError != nil {
			accuracy := observation.PositioningError.Ratio
			if !math.IsNaN(accuracy) && !math.IsInf(accuracy, 0) && accuracy >= 0 {
				hint.AccuracyMeters = &accuracy
			}
		}
		if observation.Timestamp != nil {
			gpsTime := observation.Timestamp.UTC()
			hint.GPSTimestampUTC = &gpsTime
		}
		hints.GPSLocations = append(hints.GPSLocations, hint)
	}
	for _, observation := range report.Metadata.Devices {
		hint := DeviceHint{}
		if observation.Make != nil {
			hint.Make = strings.TrimSpace(*observation.Make)
		}
		if observation.Model != nil {
			hint.Model = strings.TrimSpace(*observation.Model)
		}
		if hint.Make != "" || hint.Model != "" {
			hints.DeviceCandidates = append(hints.DeviceCandidates, hint)
		}
	}
	return hints
}

func detectEditingFootprint(report secureimageapi.MetadataReport) EditingFootprint {
	footprint := EditingFootprint{
		Status:           FootprintMetadataUnavailable,
		DeclaredSoftware: make([]string, 0, len(report.Metadata.Software)),
		Indicators:       make([]FootprintIndicator, 0),
		Caveat: "A software-name match is evidence of a declared tool only. It does not prove pixel editing or AI generation. Missing or stripped metadata does not prove originality.",
	}

	exifAvailable := false
	for _, source := range report.Sources {
		if source.Source == secureimageapi.SourceEXIF &&
			(source.State == secureimageapi.ExtractionCompleted || source.State == secureimageapi.ExtractionPartial) {
			exifAvailable = true
			break
		}
	}
	if !exifAvailable {
		return footprint
	}

	footprint.Status = FootprintNoStrongCandidate
	seenSoftware := make(map[string]struct{})
	seenIndicators := make(map[string]struct{})
	for _, observation := range report.Metadata.Software {
		if observation.Value == nil {
			continue
		}
		value := strings.TrimSpace(*observation.Value)
		if value == "" {
			continue
		}
		if _, exists := seenSoftware[value]; !exists {
			seenSoftware[value] = struct{}{}
			footprint.DeclaredSoftware = append(footprint.DeclaredSoftware, value)
		}

		lower := strings.ToLower(value)
		for _, marker := range knownSoftwareMarkers {
			if !hasSoftwareMarker(lower, marker.needle) {
				continue
			}
			key := marker.code + ":" + lower
			if _, exists := seenIndicators[key]; exists {
				break
			}
			seenIndicators[key] = struct{}{}
			footprint.Indicators = append(footprint.Indicators, FootprintIndicator{
				Code: marker.code, Category: marker.category,
				MatchStrength: FootprintMatchStrong,
				Source: observation.Source.String(), Value: value,
			})
			break
		}
	}
	if len(footprint.Indicators) > 0 {
		footprint.Status = FootprintCandidatesFound
	}
	return footprint
}

func hasSoftwareMarker(value, marker string) bool {
	offset := 0
	for offset <= len(value)-len(marker) {
		index := strings.Index(value[offset:], marker)
		if index < 0 {
			return false
		}
		start := offset + index
		end := start + len(marker)
		leftBoundary := start == 0 || !isSoftwareIdentifierByte(value[start-1])
		rightBoundary := end == len(value) || !isSoftwareIdentifierByte(value[end])
		if leftBoundary && rightBoundary {
			return true
		}
		offset = start + 1
	}
	return false
}

func isSoftwareIdentifierByte(value byte) bool {
	return value >= 'a' && value <= 'z' || value >= '0' && value <= '9'
}

func timeKindName(kind secureimageapi.TimeKind) string {
	switch kind {
	case secureimageapi.TimeOriginal:
		return "ORIGINAL"
	case secureimageapi.TimeGPS:
		return "GPS"
	case secureimageapi.TimeCreated:
		return "CREATED"
	case secureimageapi.TimeModified:
		return "MODIFIED"
	default:
		return "UNKNOWN"
	}
}

func cloneFloat(value *float64) *float64 {
	if value == nil { return nil }
	cloned := *value
	return &cloned
}

func cloneString(value *string) *string {
	if value == nil { return nil }
	cloned := *value
	return &cloned
}
