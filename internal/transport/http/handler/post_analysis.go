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
	"unicode/utf8"

	"FB/internal/media/quality"
	"FB/internal/media/secureimage"
	httpmiddleware "FB/internal/transport/http/middleware"
	"FB/model-api/entrypoints"

	"github.com/gin-gonic/gin"
	_ "golang.org/x/image/webp"
)

const (
	postAnalysisTimeout      = 125 * time.Second
	postMediaProcessTimeout  = 15 * time.Second
	maxPostTextBytes         = 16 << 10
	maxPostAnalysisBodyBytes = secureimage.MaxInputBytes + maxPostTextBytes + (64 << 10)
)

type postAnalysisImageProcessor interface {
	Process(ctx context.Context, original []byte) (secureimage.Result, error)
}

type issuePostAnalyzer interface {
	AnalyzePost(ctx context.Context, input entrypoints.Model1Input, userPostText string) (entrypoints.PipelineResult, error)
}

type PostAnalysisHandler struct {
	processor    postAnalysisImageProcessor
	analyzer     issuePostAnalyzer
	accessTokens httpmiddleware.AccessTokenVerifier
	logger       *slog.Logger
}

type postAnalysisInput struct {
	ImageBytes []byte
	Body       string
}

type postAnalysisResponse struct {
	Status        string                    `json:"status"`
	IssueEligible bool                      `json:"issue_eligible"`
	Persisted     bool                      `json:"persisted"`
	AI            entrypoints.PipelineResult `json:"ai"`
	Media         postAnalysisMediaSummary  `json:"media"`
}

type postAnalysisMediaSummary struct {
	SanitizedFormat  string                      `json:"sanitized_format"`
	Quality          *quality.ImageQualityResult `json:"quality,omitempty"`
	EditingFootprint postAnalysisFootprint       `json:"editing_footprint"`
}

type postAnalysisFootprint struct {
	Status         string                          `json:"status"`
	IndicatorCount int                             `json:"indicator_count"`
	Candidates     []postAnalysisFootprintCandidate `json:"candidates"`
}

type postAnalysisFootprintCandidate struct {
	Code          string `json:"code"`
	Category      string `json:"category"`
	MatchStrength string `json:"match_strength"`
}

func NewPostAnalysisHandler(
	processor postAnalysisImageProcessor,
	analyzer issuePostAnalyzer,
	accessTokens httpmiddleware.AccessTokenVerifier,
	logger *slog.Logger,
) (*PostAnalysisHandler, error) {
	if processor == nil {
		return nil, errors.New("post analysis image processor is required")
	}
	if accessTokens == nil {
		return nil, errors.New("post analysis access token verifier is required")
	}
	if logger == nil {
		logger = slog.Default()
	}

	return &PostAnalysisHandler{
		processor:    processor,
		analyzer:     analyzer,
		accessTokens: accessTokens,
		logger:       logger,
	}, nil
}

// RegisterRoutes exposes an issue-analysis preflight. It is separate from
// ordinary social-post creation and deliberately does not persist anything.
func (h *PostAnalysisHandler) RegisterRoutes(engine *gin.Engine) {
	engine.POST(
		"/v1/posts/analyze",
		httpmiddleware.Authentication(h.accessTokens),
		h.Analyze,
	)
}

func (h *PostAnalysisHandler) Analyze(c *gin.Context) {
	if _, ok := httpmiddleware.PrincipalFromContext(c); !ok {
		c.JSON(http.StatusUnauthorized, gin.H{"error": "unauthorized"})
		return
	}
	if h.analyzer == nil {
		c.JSON(http.StatusServiceUnavailable, gin.H{"error": "ai_unavailable"})
		return
	}

	input, statusCode, errorCode := readPostAnalysisInput(c)
	if errorCode != "" {
		c.JSON(statusCode, gin.H{"error": errorCode})
		return
	}

	requestCtx, cancelRequest := context.WithTimeout(c.Request.Context(), postAnalysisTimeout)
	defer cancelRequest()

	mediaCtx, cancelMedia := context.WithTimeout(requestCtx, postMediaProcessTimeout)
	processed, err := h.processor.Process(mediaCtx, input.ImageBytes)
	cancelMedia()
	if err != nil {
		h.failMedia(c, requestCtx, err)
		return
	}
	if len(processed.SanitizedBytes) == 0 {
		c.JSON(http.StatusUnprocessableEntity, gin.H{"error": "image_unprocessable"})
		return
	}

	// Quality is advisory. A low-quality result does not suppress relevance
	// analysis or change whether SecureImage could process the original.
	qualityResult := h.inspectQuality(requestCtx, input.ImageBytes)
	mimeType := sanitizedImageMIME(processed.Evidence.Fingerprint.SanitizedFormat, processed.SanitizedExtension)
	if mimeType == "" {
		h.logger.WarnContext(requestCtx, "posts.issue_analysis.unsupported_sanitized_format",
			"component", "post_analysis", "reason_code", "POST_ANALYSIS_SANITIZED_FORMAT_UNSUPPORTED")
		c.JSON(http.StatusUnprocessableEntity, gin.H{"error": "image_unprocessable"})
		return
	}

	pipeline, err := h.analyzer.AnalyzePost(
		requestCtx,
		entrypoints.Model1Input{ImageBytes: processed.SanitizedBytes, MIMEType: mimeType},
		input.Body,
	)
	if err != nil {
		h.failAI(c, requestCtx, err)
		return
	}

	publicStatus, eligible, ok := postAnalysisStatus(pipeline.Status)
	if !ok {
		h.logger.ErrorContext(requestCtx, "posts.issue_analysis.invalid_pipeline_status",
			"component", "post_analysis", "reason_code", "POST_ANALYSIS_INVALID_PIPELINE_STATUS")
		c.JSON(http.StatusBadGateway, gin.H{"error": "ai_invalid_response"})
		return
	}

	candidates := make([]postAnalysisFootprintCandidate, 0, len(processed.Evidence.EditingFootprint.Indicators))
	for _, candidate := range processed.Evidence.EditingFootprint.Indicators {
		candidates = append(candidates, postAnalysisFootprintCandidate{
			Code: candidate.Code, Category: string(candidate.Category), MatchStrength: string(candidate.MatchStrength),
		})
	}

	response := postAnalysisResponse{
		Status: publicStatus, IssueEligible: eligible, Persisted: false, AI: pipeline,
		Media: postAnalysisMediaSummary{
			SanitizedFormat: processed.Evidence.Fingerprint.SanitizedFormat,
			Quality: qualityResult,
			EditingFootprint: postAnalysisFootprint{
				Status: string(processed.Evidence.EditingFootprint.Status),
				IndicatorCount: len(candidates), Candidates: candidates,
			},
		},
	}

	// Raw EXIF, GPS, source metadata, raw software declarations, and image
	// bytes are not returned. This endpoint is an in-memory preflight only.
	c.JSON(http.StatusOK, gin.H{"data": response})
}

func (h *PostAnalysisHandler) inspectQuality(ctx context.Context, original []byte) *quality.ImageQualityResult {
	decoded, _, err := image.Decode(bytes.NewReader(original))
	if err != nil {
		h.logger.WarnContext(ctx, "posts.issue_analysis.quality_decode_failed",
			"component", "media_quality", "reason_code", "MEDIA_QUALITY_DECODE_FAILED")
		return nil
	}
	result, err := quality.CheckImageQuality(decoded)
	decoded = nil
	if err != nil {
		h.logger.WarnContext(ctx, "posts.issue_analysis.quality_check_failed",
			"component", "media_quality", "reason_code", "MEDIA_QUALITY_CHECK_FAILED")
		return nil
	}
	return &result
}

func readPostAnalysisInput(c *gin.Context) (postAnalysisInput, int, string) {
	if c.Request.ContentLength > maxPostAnalysisBodyBytes {
		return postAnalysisInput{}, http.StatusRequestEntityTooLarge, "request_too_large"
	}
	mediaType, parameters, err := mime.ParseMediaType(c.GetHeader("Content-Type"))
	if err != nil || mediaType != "multipart/form-data" || strings.TrimSpace(parameters["boundary"]) == "" {
		return postAnalysisInput{}, http.StatusBadRequest, "multipart_request_required"
	}

	c.Request.Body = http.MaxBytesReader(c.Writer, c.Request.Body, maxPostAnalysisBodyBytes)
	reader := multipart.NewReader(c.Request.Body, parameters["boundary"])
	var result postAnalysisInput
	seenImage, seenBody := false, false

	for {
		part, nextErr := reader.NextPart()
		if errors.Is(nextErr, io.EOF) {
			break
		}
		if nextErr != nil {
			status, code := postAnalysisMultipartError(nextErr)
			return postAnalysisInput{}, status, code
		}

		switch part.FormName() {
		case "image":
			if seenImage || part.FileName() == "" {
				_ = part.Close()
				return postAnalysisInput{}, http.StatusBadRequest, "invalid_image_field"
			}
			seenImage = true
			result.ImageBytes, err = io.ReadAll(io.LimitReader(part, secureimage.MaxInputBytes+1))
			if err != nil {
				_ = part.Close()
				status, code := postAnalysisMultipartError(err)
				return postAnalysisInput{}, status, code
			}
			if int64(len(result.ImageBytes)) > secureimage.MaxInputBytes {
				_ = part.Close()
				return postAnalysisInput{}, http.StatusRequestEntityTooLarge, "image_too_large"
			}
		case "body":
			if seenBody || part.FileName() != "" {
				_ = part.Close()
				return postAnalysisInput{}, http.StatusBadRequest, "invalid_post_body"
			}
			seenBody = true
			bodyBytes, readErr := io.ReadAll(io.LimitReader(part, maxPostTextBytes+1))
			if readErr != nil {
				_ = part.Close()
				status, code := postAnalysisMultipartError(readErr)
				return postAnalysisInput{}, status, code
			}
			if len(bodyBytes) > maxPostTextBytes || !utf8.Valid(bodyBytes) {
				_ = part.Close()
				return postAnalysisInput{}, http.StatusBadRequest, "invalid_post_body"
			}
			result.Body = strings.TrimSpace(string(bodyBytes))
		default:
			_ = part.Close()
			return postAnalysisInput{}, http.StatusBadRequest, "unexpected_multipart_field"
		}

		if closeErr := part.Close(); closeErr != nil {
			return postAnalysisInput{}, http.StatusBadRequest, "invalid_multipart_request"
		}
	}

	if !seenImage || len(result.ImageBytes) == 0 {
		return postAnalysisInput{}, http.StatusBadRequest, "image_required"
	}
	if utf8.RuneCountInString(result.Body) > 4000 {
		return postAnalysisInput{}, http.StatusBadRequest, "post_body_too_long"
	}
	return result, http.StatusOK, ""
}

func postAnalysisMultipartError(err error) (int, string) {
	var maxBytesError *http.MaxBytesError
	if errors.As(err, &maxBytesError) {
		return http.StatusRequestEntityTooLarge, "request_too_large"
	}
	return http.StatusBadRequest, "invalid_multipart_request"
}

func sanitizedImageMIME(format, extension string) string {
	normalized := strings.ToLower(strings.TrimSpace(format))
	if normalized == "" {
		normalized = strings.TrimPrefix(strings.ToLower(strings.TrimSpace(extension)), ".")
	}
	switch normalized {
	case "jpeg", "jpg":
		return "image/jpeg"
	case "png":
		return "image/png"
	case "webp":
		return "image/webp"
	default:
		return ""
	}
}

func postAnalysisStatus(status entrypoints.PipelineStatus) (string, bool, bool) {
	switch status {
	case entrypoints.PipelineCompleted:
		return "ISSUE_ELIGIBLE", true, true
	case entrypoints.PipelineEarlyExit:
		return "EARLY_EXIT", false, true
	case entrypoints.PipelineNeedsReview:
		return "NEEDS_REVIEW", false, true
	case entrypoints.PipelineRejected:
		return "REJECTED", false, true
	default:
		return "", false, false
	}
}

func (h *PostAnalysisHandler) failMedia(c *gin.Context, ctx context.Context, err error) {
	switch {
	case errors.Is(err, secureimage.ErrEmptyInput):
		c.JSON(http.StatusBadRequest, gin.H{"error": "image_required"})
	case errors.Is(err, secureimage.ErrInputTooLarge):
		c.JSON(http.StatusRequestEntityTooLarge, gin.H{"error": "image_too_large"})
	case errors.Is(err, secureimage.ErrUnsupportedFormat):
		c.JSON(http.StatusUnsupportedMediaType, gin.H{"error": "unsupported_image_format"})
	case errors.Is(err, context.Canceled):
		return
	case errors.Is(err, context.DeadlineExceeded):
		c.JSON(http.StatusGatewayTimeout, gin.H{"error": "media_processing_timeout"})
	default:
		h.logger.WarnContext(ctx, "posts.issue_analysis.media_processing_failed",
			"component", "post_analysis", "reason_code", "POST_ANALYSIS_IMAGE_UNPROCESSABLE")
		c.JSON(http.StatusUnprocessableEntity, gin.H{"error": "image_unprocessable"})
	}
}

func (h *PostAnalysisHandler) failAI(c *gin.Context, ctx context.Context, err error) {
	switch {
	case errors.Is(err, context.Canceled):
		return
	case errors.Is(err, context.DeadlineExceeded):
		c.JSON(http.StatusGatewayTimeout, gin.H{"error": "ai_timeout"})
	default:
		var aiErr *entrypoints.AIError
		if errors.As(err, &aiErr) {
			switch aiErr.Code {
			case entrypoints.AIErrorProviderTimeout, entrypoints.AIErrorRequestCancelled:
				c.JSON(http.StatusGatewayTimeout, gin.H{"error": "ai_timeout"})
			case entrypoints.AIErrorInvalidInput:
				c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_ai_input"})
			case entrypoints.AIErrorInvalidOutput:
				h.logger.ErrorContext(ctx, "posts.issue_analysis.invalid_ai_output",
					"component", "post_analysis", "reason_code", string(aiErr.Code))
				c.JSON(http.StatusBadGateway, gin.H{"error": "ai_invalid_response"})
			default:
				h.logger.WarnContext(ctx, "posts.issue_analysis.provider_unavailable",
					"component", "post_analysis", "reason_code", string(aiErr.Code))
				c.JSON(http.StatusServiceUnavailable, gin.H{"error": "ai_unavailable"})
			}
			return
		}
		h.logger.ErrorContext(ctx, "posts.issue_analysis.failed",
			"component", "post_analysis", "reason_code", "POST_ANALYSIS_FAILED")
		c.JSON(http.StatusServiceUnavailable, gin.H{"error": "ai_unavailable"})
	}
}
