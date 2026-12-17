package handler

import (
	"bytes"
	"context"
	"errors"
	"image"
	_ "image/jpeg"
	_ "image/png"
	"io"
	"log/slog"
	"mime"
	"mime/multipart"
	"net/http"
	"strings"
	"time"

	mediaimage "FB/internal/media/secureimage"
	mediaquality "FB/internal/media/quality"
	httpmiddleware "FB/internal/transport/http/middleware"

	"github.com/gin-gonic/gin"
	_ "golang.org/x/image/webp"
)

const (
	mediaInspectionTimeout      = 15 * time.Second
	maxMediaInspectRequestBytes = mediaimage.MaxInputBytes + (64 << 10)
	mediaInspectMultipartField  = "image"
)

type mediaImageProcessor interface {
	Process(ctx context.Context, original []byte) (mediaimage.Result, error)
}

type MediaInspectionHandler struct {
	processor    mediaImageProcessor
	accessTokens httpmiddleware.AccessTokenVerifier
	logger       *slog.Logger
}

type mediaInspectionResponse struct {
	Status           string                          `json:"status"`
	Original         mediaInspectionOriginalSummary  `json:"original"`
	Sanitized        mediaInspectionSanitizedSummary `json:"sanitized"`
	EditingFootprint mediaInspectionFootprintSummary `json:"editing_footprint"`
	Quality          mediaquality.ImageQualityResult `json:"quality"`
}

type mediaInspectionOriginalSummary struct {
	Format    string `json:"format"`
	SizeBytes int64  `json:"size_bytes"`
	Width     int    `json:"width,omitempty"`
	Height    int    `json:"height,omitempty"`
	SHA256    string `json:"sha256"`
}

type mediaInspectionSanitizedSummary struct {
	Format            string `json:"format"`
	SizeBytes         int64  `json:"size_bytes"`
	Width             int    `json:"width"`
	Height            int    `json:"height"`
	SHA256            string `json:"sha256"`
	SanitizationState string `json:"sanitization_state"`
	VerificationState string `json:"verification_state"`
}

type mediaInspectionFootprintSummary struct {
	Status         string                                      `json:"status"`
	IndicatorCount int                                         `json:"indicator_count"`
	Candidates     []mediaInspectionFootprintCandidateSummary `json:"candidates"`
}

type mediaInspectionFootprintCandidateSummary struct {
	Code          string `json:"code"`
	Category      string `json:"category"`
	MatchStrength string `json:"match_strength"`
}

func NewMediaInspectionHandler(
	processor mediaImageProcessor,
	accessTokens httpmiddleware.AccessTokenVerifier,
	logger *slog.Logger,
) (*MediaInspectionHandler, error) {
	if processor == nil {
		return nil, errors.New("media image processor is required")
	}
	if accessTokens == nil {
		return nil, errors.New("media access token verifier is required")
	}
	if logger == nil {
		logger = slog.Default()
	}

	return &MediaInspectionHandler{
		processor:    processor,
		accessTokens: accessTokens,
		logger:       logger,
	}, nil
}

func (h *MediaInspectionHandler) RegisterRoutes(engine *gin.Engine) {
	engine.POST(
		"/v1/media/inspect",
		httpmiddleware.Authentication(h.accessTokens),
		h.Inspect,
	)
}

// Inspect processes one original image entirely in memory. It never creates a
// temporary upload file, writes to storage, or persists metadata in a database.
func (h *MediaInspectionHandler) Inspect(c *gin.Context) {
	if _, ok := httpmiddleware.PrincipalFromContext(c); !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": "unauthorized"})
		return
	}

	imageBytes, statusCode, errorCode := readMediaInspectionImage(c)
	if errorCode != "" {
		c.JSON(statusCode, gin.H{"error": errorCode})
		return
	}

	ctx, cancel := context.WithTimeout(c.Request.Context(), mediaInspectionTimeout)
	defer cancel()

	result, err := h.processor.Process(ctx, imageBytes)
	if err != nil {
		h.fail(c, ctx, err)
		return
	}

	processing := result.Evidence.SourceReport.Processing
	if processing == nil {
		h.logger.ErrorContext(
			ctx,
			"media.inspect.missing_processing_report",
			"component", "media_inspection",
			"reason_code", "MEDIA_PROCESSING_REPORT_MISSING",
		)
		c.JSON(http.StatusUnprocessableEntity, gin.H{"error": "image_unprocessable"})
		return
	}

	// Assess quality from original pixels, independently from SecureImage sanitization.
	originalImage, _, decodeErr := image.Decode(bytes.NewReader(imageBytes))
	if decodeErr != nil {
		h.logger.WarnContext(ctx, "media.inspect.quality_decode_failed",
			"component", "media_quality", "reason_code", "MEDIA_QUALITY_DECODE_FAILED")
		c.JSON(http.StatusUnprocessableEntity, gin.H{"error": "image_unprocessable"})
		return
	}
	qualityResult, qualityErr := mediaquality.CheckImageQuality(originalImage)
	originalImage = nil
	if qualityErr != nil {
		h.logger.ErrorContext(ctx, "media.inspect.quality_failed",
			"component", "media_quality", "reason_code", "MEDIA_QUALITY_CHECK_FAILED")
		c.JSON(http.StatusInternalServerError, gin.H{"error": "quality_inspection_failed"})
		return
	}

	footprintCandidates := make([]mediaInspectionFootprintCandidateSummary, 0, len(result.Evidence.EditingFootprint.Indicators))
	for _, candidate := range result.Evidence.EditingFootprint.Indicators {
		footprintCandidates = append(footprintCandidates, mediaInspectionFootprintCandidateSummary{
			Code: candidate.Code, Category: string(candidate.Category),
			MatchStrength: string(candidate.MatchStrength),
		})
	}

	response := mediaInspectionResponse{
		Status: "PROCESSABLE",
		Original: mediaInspectionOriginalSummary{
			Format:    result.Evidence.Fingerprint.OriginalFormat,
			SizeBytes: result.Evidence.Fingerprint.OriginalSizeBytes,
			Width:     result.Evidence.Fingerprint.OriginalWidth,
			Height:    result.Evidence.Fingerprint.OriginalHeight,
			SHA256:    result.Evidence.Fingerprint.OriginalSHA256,
		},
		Sanitized: mediaInspectionSanitizedSummary{
			Format:            result.Evidence.Fingerprint.SanitizedFormat,
			SizeBytes:         result.Evidence.Fingerprint.SanitizedSizeBytes,
			Width:             result.Evidence.Fingerprint.SanitizedWidth,
			Height:            result.Evidence.Fingerprint.SanitizedHeight,
			SHA256:            result.Evidence.Fingerprint.SanitizedSHA256,
			SanitizationState: processing.SanitizationState,
			VerificationState: processing.VerificationState,
		},
		EditingFootprint: mediaInspectionFootprintSummary{
			Status: string(result.Evidence.EditingFootprint.Status),
			IndicatorCount: len(result.Evidence.EditingFootprint.Indicators),
			Candidates: footprintCandidates,
		},
		Quality: qualityResult,
	}

	// The only returned information is a summary. GPS coordinates, raw EXIF
	// tags, and the complete evidence report remain server-side and ephemeral.
	c.JSON(http.StatusOK, gin.H{"data": response})
}

func readMediaInspectionImage(c *gin.Context) ([]byte, int, string) {
	if c.Request.ContentLength > maxMediaInspectRequestBytes {
		return nil, http.StatusRequestEntityTooLarge, "image_too_large"
	}

	mediaType, parameters, err := mime.ParseMediaType(c.GetHeader("Content-Type"))
	if err != nil || mediaType != "multipart/form-data" || strings.TrimSpace(parameters["boundary"]) == "" {
		return nil, http.StatusBadRequest, "multipart_image_required"
	}

	c.Request.Body = http.MaxBytesReader(c.Writer, c.Request.Body, maxMediaInspectRequestBytes)
	reader := multipart.NewReader(c.Request.Body, parameters["boundary"])

	part, err := reader.NextPart()
	if err != nil {
		status, code := multipartReadStatus(err)
		return nil, status, code
	}
	defer part.Close()

	if part.FormName() != mediaInspectMultipartField || part.FileName() == "" {
		return nil, http.StatusBadRequest, "image_field_required"
	}

	imageBytes, err := io.ReadAll(io.LimitReader(part, mediaimage.MaxInputBytes+1))
	if err != nil {
		status, code := multipartReadStatus(err)
		return nil, status, code
	}
	if int64(len(imageBytes)) > mediaimage.MaxInputBytes {
		return nil, http.StatusRequestEntityTooLarge, "image_too_large"
	}
	if len(imageBytes) == 0 {
		return nil, http.StatusBadRequest, "image_required"
	}

	if err := part.Close(); err != nil {
		return nil, http.StatusBadRequest, "invalid_multipart_request"
	}
	if _, err := reader.NextPart(); err == nil {
		return nil, http.StatusBadRequest, "unexpected_multipart_field"
	} else if !errors.Is(err, io.EOF) {
		status, code := multipartReadStatus(err)
		return nil, status, code
	}

	return imageBytes, http.StatusOK, ""
}

func multipartReadStatus(err error) (int, string) {
	var maxBytesError *http.MaxBytesError
	if errors.As(err, &maxBytesError) {
		return http.StatusRequestEntityTooLarge, "image_too_large"
	}
	if errors.Is(err, io.EOF) {
		return http.StatusBadRequest, "image_required"
	}
	return http.StatusBadRequest, "invalid_multipart_request"
}

func (h *MediaInspectionHandler) fail(c *gin.Context, ctx context.Context, err error) {
	switch {
	case errors.Is(err, mediaimage.ErrEmptyInput):
		c.JSON(http.StatusBadRequest, gin.H{"error": "image_required"})
	case errors.Is(err, mediaimage.ErrInputTooLarge):
		c.JSON(http.StatusRequestEntityTooLarge, gin.H{"error": "image_too_large"})
	case errors.Is(err, mediaimage.ErrUnsupportedFormat):
		c.JSON(http.StatusUnsupportedMediaType, gin.H{"error": "unsupported_image_format"})
	case errors.Is(err, context.Canceled):
		return
	case errors.Is(err, context.DeadlineExceeded):
		c.JSON(http.StatusGatewayTimeout, gin.H{"error": "request_timeout"})
	default:
		h.logger.WarnContext(
			ctx,
			"media.inspect.processing_failed",
			"component", "media_inspection",
			"reason_code", "MEDIA_IMAGE_UNPROCESSABLE",
		)
		c.JSON(http.StatusUnprocessableEntity, gin.H{"error": "image_unprocessable"})
	}
}
