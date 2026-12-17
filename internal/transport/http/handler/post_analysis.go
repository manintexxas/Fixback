package handler

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"image"
	_ "image/jpeg"
	_ "image/png"
	"io"
	"log/slog"
	"mime"
	"mime/multipart"
	"net/http"
	"strconv"
	"strings"
	"time"
	"unicode/utf8"

	domainNotification "FB/internal/domain/notification"
	domainpost "FB/internal/domain/post"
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
	maxPostRequestIDBytes    = 128
	maxPostAnalysisBodyBytes = secureimage.MaxInputBytes + maxPostTextBytes + maxPostRequestIDBytes + (64 << 10)
)

type postAnalysisImageProcessor interface {
	Process(ctx context.Context, original []byte) (secureimage.Result, error)
}
type issuePostAnalyzer interface {
	AnalyzePost(ctx context.Context, input entrypoints.Model1Input, userPostText string) (entrypoints.PipelineResult, error)
}
type PostAnalysisDraftCreator interface {
	CreateAnalyzedDraft(ctx context.Context, input domainpost.AnalyzedDraftInput, sanitizedBytes []byte, extension string) (domainpost.Post, error)
}

type postAnalysisNotificationPublisher interface {
	Publish(context.Context, domainNotification.Event) error
}

type PostAnalysisOptions struct {
	Workflow PostAnalysisDraftCreator
	Mode string
}

type PostAnalysisHandler struct {
	processor postAnalysisImageProcessor
	analyzer issuePostAnalyzer
	workflow PostAnalysisDraftCreator
	notifications postAnalysisNotificationPublisher
	accessTokens httpmiddleware.AccessTokenVerifier
	logger *slog.Logger
	mode string
}

type postAnalysisInput struct {
	ImageBytes []byte
	Body string
	ClientRequestID string
	Location *domainpost.PostLocation
}
type postAnalysisResponse struct {
	Status string `json:"status"`
	IssueEligible bool `json:"issue_eligible"`
	Persisted bool `json:"persisted"`
	Mode string `json:"mode"`
	Post *domainpost.Post `json:"post,omitempty"`
	AI entrypoints.PipelineResult `json:"ai"`
	Media postAnalysisMediaSummary `json:"media"`
}
type postAnalysisMediaSummary struct {
	SanitizedFormat string `json:"sanitized_format"`
	Quality *quality.ImageQualityResult `json:"quality,omitempty"`
	EditingFootprint postAnalysisFootprint `json:"editing_footprint"`
}
type postAnalysisFootprint struct {
	Status string `json:"status"`
	IndicatorCount int `json:"indicator_count"`
	Candidates []postAnalysisFootprintCandidate `json:"candidates"`
}
type postAnalysisFootprintCandidate struct {
	Code string `json:"code"`
	Category string `json:"category"`
	MatchStrength string `json:"match_strength"`
}

func NewPostAnalysisHandler(
	processor postAnalysisImageProcessor,
	analyzer issuePostAnalyzer,
	accessTokens httpmiddleware.AccessTokenVerifier,
	logger *slog.Logger,
	options ...PostAnalysisOptions,
) (*PostAnalysisHandler, error) {
	if processor == nil { return nil, errors.New("post analysis image processor is required") }
	if accessTokens == nil { return nil, errors.New("post analysis access token verifier is required") }
	if len(options) > 1 { return nil, errors.New("only one post analysis options value may be configured") }
	if logger == nil { logger = slog.Default() }
	postsMode := "LIVE"
	if len(options) == 1 && options[0].Mode != "" { postsMode = normalizePostsMode(options[0].Mode) }
	handler := &PostAnalysisHandler{processor: processor, analyzer: analyzer, accessTokens: accessTokens, logger: logger, mode: postsMode}
	if len(options) == 1 { handler.workflow = options[0].Workflow }
	return handler, nil
}

func (h *PostAnalysisHandler) RegisterRoutes(engine *gin.Engine) {
	engine.POST("/v1/posts/analyze", httpmiddleware.Authentication(h.accessTokens), h.Analyze)
}

func (h *PostAnalysisHandler) Analyze(c *gin.Context) {
	principal, ok := httpmiddleware.PrincipalFromContext(c)
	if !ok { c.JSON(http.StatusUnauthorized, gin.H{"error":"unauthorized"}); return }
	markPostsMode(c, h.mode)
	if h.analyzer == nil { c.JSON(http.StatusServiceUnavailable, gin.H{"error":"ai_unavailable"}); return }

	input, statusCode, errorCode := readPostAnalysisInput(c)
	if errorCode != "" { c.JSON(statusCode, gin.H{"error":errorCode}); return }
	if h.workflow != nil {
		if _, err := domainpost.NormalizeClientRequestID(input.ClientRequestID); err != nil {
			c.JSON(http.StatusBadRequest, gin.H{"error":"invalid_client_request_id"}); return
		}
	}

	requestCtx, cancelRequest := context.WithTimeout(c.Request.Context(), postAnalysisTimeout)
	defer cancelRequest()
	mediaCtx, cancelMedia := context.WithTimeout(requestCtx, postMediaProcessTimeout)
	processed, err := h.processor.Process(mediaCtx, input.ImageBytes)
	cancelMedia()
	if err != nil { h.failMedia(c, requestCtx, principal.UserID, input.ClientRequestID, err); return }
	if len(processed.SanitizedBytes) == 0 {
		c.JSON(http.StatusUnprocessableEntity, gin.H{"error":"image_unprocessable"}); return
	}

	qualityResult := h.inspectQuality(requestCtx, input.ImageBytes)
	fingerprint := processed.Evidence.Fingerprint
	mimeType := sanitizedImageMIME(fingerprint.SanitizedFormat, processed.SanitizedExtension)
	if mimeType == "" {
		h.logger.WarnContext(requestCtx, "posts.issue_analysis.unsupported_sanitized_format",
			"component","post_analysis","reason_code","POST_ANALYSIS_SANITIZED_FORMAT_UNSUPPORTED")
		c.JSON(http.StatusUnprocessableEntity, gin.H{"error":"image_unprocessable"}); return
	}

	pipeline, err := h.analyzer.AnalyzePost(
		requestCtx,
		entrypoints.Model1Input{ImageBytes:processed.SanitizedBytes, MIMEType:mimeType},
		input.Body,
	)
	if err != nil { h.failAI(c, requestCtx, principal.UserID, input.ClientRequestID, err); return }
	publicStatus, eligible, valid := postAnalysisStatus(pipeline.Status)
	if !valid {
		h.logger.ErrorContext(requestCtx, "posts.issue_analysis.invalid_pipeline_status",
			"component","post_analysis","reason_code","POST_ANALYSIS_INVALID_PIPELINE_STATUS")
		c.JSON(http.StatusBadGateway, gin.H{"error":"ai_invalid_response"}); return
	}

	candidates := make([]postAnalysisFootprintCandidate, 0, len(processed.Evidence.EditingFootprint.Indicators))
	for _, candidate := range processed.Evidence.EditingFootprint.Indicators {
		candidates = append(candidates, postAnalysisFootprintCandidate{
			Code:candidate.Code, Category:string(candidate.Category), MatchStrength:string(candidate.MatchStrength),
		})
	}
	response := postAnalysisResponse{
		Status:publicStatus, IssueEligible:eligible, Persisted:false, Mode:h.mode, AI:pipeline,
		Media:postAnalysisMediaSummary{
			SanitizedFormat:fingerprint.SanitizedFormat, Quality:qualityResult,
			EditingFootprint:postAnalysisFootprint{
				Status:string(processed.Evidence.EditingFootprint.Status),
				IndicatorCount:len(candidates), Candidates:candidates,
			},
		},
	}

	if eligible && h.workflow != nil {
		if pipeline.Model2 == nil {
			h.logger.ErrorContext(requestCtx, "posts.issue_analysis.model2_missing",
				"component","post_analysis","reason_code","POST_ANALYSIS_MODEL2_MISSING")
			c.JSON(http.StatusBadGateway, gin.H{"error":"ai_invalid_response"}); return
		}
		model2 := pipeline.Model2
		var body *string
		if input.Body != "" { value := input.Body; body = &value }
		draft, createErr := h.workflow.CreateAnalyzedDraft(requestCtx, domainpost.AnalyzedDraftInput{
			AuthorID:principal.UserID,
			ClientRequestID:input.ClientRequestID,
			Body:body,
			Location:input.Location,
			TitleDisplay:model2.Content.TitleDisplay,
			DescDisplay:model2.Content.DescDisplay,
			CivicCategory:model2.CivicCategory,
			Identity:domainpost.DuplicateIdentity{
				ObjectClass:model2.PrimaryObject.ObjectClass,
				ObjectType:model2.PrimaryObject.ObjectType,
				EventType:model2.PrimaryObject.EventType,
				ObjectCondition:model2.PrimaryObject.ObjectCondition,
				Material:model2.PrimaryObject.Material,
				SceneContext:model2.VisualContext.SceneContext,
				VisualFeatures:model2.VisualCharacteristics.VisualFeatures,
			},
			Media:domainpost.MediaAsset{
				ContentType:mimeType,
				SHA256:fingerprint.SanitizedSHA256,
				Width:fingerprint.SanitizedWidth,
				Height:fingerprint.SanitizedHeight,
			},
		}, processed.SanitizedBytes, processed.SanitizedExtension)
		if createErr != nil {
			var duplicate *domainpost.DuplicateActiveReportError
			if errors.As(createErr, &duplicate) {
				c.JSON(http.StatusConflict, gin.H{
					"error":"duplicate_active_report",
					"active_post_id":duplicate.PostID,
				})
				return
			}
			h.failDraft(c, requestCtx, principal.UserID, input.ClientRequestID, createErr)
			return
		}
		response.Persisted = true
		response.Post = &draft
	}

	// Raw EXIF/GPS, original bytes and source software declarations are never returned.
	c.JSON(http.StatusOK, gin.H{"data":response})
}

func (h *PostAnalysisHandler) inspectQuality(ctx context.Context, original []byte) *quality.ImageQualityResult {
	decoded, _, err := image.Decode(bytes.NewReader(original))
	if err != nil {
		h.logger.WarnContext(ctx,"posts.issue_analysis.quality_decode_failed","component","media_quality","reason_code","MEDIA_QUALITY_DECODE_FAILED")
		return nil
	}
	result, err := quality.CheckImageQuality(decoded)
	decoded = nil
	if err != nil {
		h.logger.WarnContext(ctx,"posts.issue_analysis.quality_check_failed","component","media_quality","reason_code","MEDIA_QUALITY_CHECK_FAILED")
		return nil
	}
	return &result
}

func readPostAnalysisInput(c *gin.Context) (postAnalysisInput, int, string) {
	if c.Request.ContentLength > maxPostAnalysisBodyBytes {
		return postAnalysisInput{},http.StatusRequestEntityTooLarge,"request_too_large"
	}
	mediaType, parameters, err := mime.ParseMediaType(c.GetHeader("Content-Type"))
	if err != nil || mediaType != "multipart/form-data" || strings.TrimSpace(parameters["boundary"]) == "" {
		return postAnalysisInput{},http.StatusBadRequest,"multipart_request_required"
	}
	c.Request.Body = http.MaxBytesReader(c.Writer,c.Request.Body,maxPostAnalysisBodyBytes)
	reader := multipart.NewReader(c.Request.Body,parameters["boundary"])
	var result postAnalysisInput
	seenImage,seenBody,seenRequestID := false,false,false
	seenLatitude, seenLongitude, seenLocationLabel := false, false, false
	var latitude, longitude float64
	var locationLabel string
	for {
		part,nextErr := reader.NextPart()
		if errors.Is(nextErr,io.EOF) { break }
		if nextErr != nil { status,code := postAnalysisMultipartError(nextErr); return postAnalysisInput{},status,code }
		switch part.FormName() {
		case "image":
			if seenImage || part.FileName() == "" { _=part.Close(); return postAnalysisInput{},http.StatusBadRequest,"invalid_image_field" }
			seenImage = true
			result.ImageBytes,err = io.ReadAll(io.LimitReader(part,secureimage.MaxInputBytes+1))
			if err != nil { _=part.Close(); status,code:=postAnalysisMultipartError(err); return postAnalysisInput{},status,code }
			if int64(len(result.ImageBytes)) > secureimage.MaxInputBytes { _=part.Close(); return postAnalysisInput{},http.StatusRequestEntityTooLarge,"image_too_large" }
		case "body":
			if seenBody || part.FileName() != "" { _=part.Close(); return postAnalysisInput{},http.StatusBadRequest,"invalid_post_body" }
			seenBody = true
			bodyBytes,readErr:=io.ReadAll(io.LimitReader(part,maxPostTextBytes+1))
			if readErr != nil { _=part.Close(); status,code:=postAnalysisMultipartError(readErr); return postAnalysisInput{},status,code }
			if len(bodyBytes)>maxPostTextBytes || !utf8.Valid(bodyBytes) { _=part.Close(); return postAnalysisInput{},http.StatusBadRequest,"invalid_post_body" }
			result.Body=strings.TrimSpace(string(bodyBytes))
		case "latitude", "longitude", "location_label":
			if part.FileName() != "" {
				_ = part.Close()
				return postAnalysisInput{}, http.StatusBadRequest, "invalid_location"
			}
			value, readErr := io.ReadAll(io.LimitReader(part, 257))
			if readErr != nil || len(value) > 256 || !utf8.Valid(value) {
				_ = part.Close()
				return postAnalysisInput{}, http.StatusBadRequest, "invalid_location"
			}
			switch part.FormName() {
			case "latitude":
				if seenLatitude { _ = part.Close(); return postAnalysisInput{}, http.StatusBadRequest, "invalid_location" }
				seenLatitude = true
				var parseErr error
				latitude, parseErr = strconv.ParseFloat(strings.TrimSpace(string(value)), 64)
				if parseErr != nil { _ = part.Close(); return postAnalysisInput{}, http.StatusBadRequest, "invalid_location" }
			case "longitude":
				if seenLongitude { _ = part.Close(); return postAnalysisInput{}, http.StatusBadRequest, "invalid_location" }
				seenLongitude = true
				var parseErr error
				longitude, parseErr = strconv.ParseFloat(strings.TrimSpace(string(value)), 64)
				if parseErr != nil { _ = part.Close(); return postAnalysisInput{}, http.StatusBadRequest, "invalid_location" }
			case "location_label":
				if seenLocationLabel { _ = part.Close(); return postAnalysisInput{}, http.StatusBadRequest, "invalid_location" }
				seenLocationLabel = true
				locationLabel = strings.TrimSpace(string(value))
				if len([]rune(locationLabel)) > 160 {
					_ = part.Close()
					return postAnalysisInput{}, http.StatusBadRequest, "invalid_location"
				}
			}
		case "client_request_id":
			if seenRequestID || part.FileName() != "" { _=part.Close(); return postAnalysisInput{},http.StatusBadRequest,"invalid_client_request_id" }
			seenRequestID=true
			value,readErr:=io.ReadAll(io.LimitReader(part,maxPostRequestIDBytes+1))
			if readErr != nil { _=part.Close(); status,code:=postAnalysisMultipartError(readErr); return postAnalysisInput{},status,code }
			if len(value)>maxPostRequestIDBytes || !utf8.Valid(value) { _=part.Close(); return postAnalysisInput{},http.StatusBadRequest,"invalid_client_request_id" }
			result.ClientRequestID=strings.TrimSpace(string(value))
		default:
			_=part.Close()
			return postAnalysisInput{},http.StatusBadRequest,"unexpected_multipart_field"
		}
		if closeErr:=part.Close(); closeErr!=nil { return postAnalysisInput{},http.StatusBadRequest,"invalid_multipart_request" }
	}
	if !seenImage || len(result.ImageBytes)==0 { return postAnalysisInput{},http.StatusBadRequest,"image_required" }
	if utf8.RuneCountInString(result.Body)>4000 { return postAnalysisInput{},http.StatusBadRequest,"post_body_too_long" }
	if seenLatitude != seenLongitude || (seenLocationLabel && !seenLatitude) {
		return postAnalysisInput{}, http.StatusBadRequest, "invalid_location"
	}
	if seenLatitude {
		location := &domainpost.PostLocation{Latitude: latitude, Longitude: longitude, Label: locationLabel}
		if err := location.Validate(); err != nil {
			return postAnalysisInput{}, http.StatusBadRequest, "invalid_location"
		}
		result.Location = location
	}
	return result,http.StatusOK,""
}

func postAnalysisMultipartError(err error) (int,string) {
	var maxBytesError *http.MaxBytesError
	if errors.As(err,&maxBytesError) { return http.StatusRequestEntityTooLarge,"request_too_large" }
	return http.StatusBadRequest,"invalid_multipart_request"
}
func sanitizedImageMIME(format,extension string) string {
	normalized:=strings.ToLower(strings.TrimSpace(format))
	if normalized=="" { normalized=strings.TrimPrefix(strings.ToLower(strings.TrimSpace(extension)),".") }
	switch normalized { case "jpeg","jpg": return "image/jpeg"; case "png": return "image/png"; case "webp": return "image/webp"; default:return "" }
}
func postAnalysisStatus(status entrypoints.PipelineStatus) (string,bool,bool) {
	switch status {
	case entrypoints.PipelineCompleted:return "ISSUE_ELIGIBLE",true,true
	case entrypoints.PipelineEarlyExit:return "EARLY_EXIT",false,true
	case entrypoints.PipelineNeedsReview:return "NEEDS_REVIEW",false,true
	case entrypoints.PipelineRejected:return "REJECTED",false,true
	default:return "",false,false
	}
}
func (h *PostAnalysisHandler) SetNotificationPublisher(publisher postAnalysisNotificationPublisher) {
	h.notifications = publisher
}

func (h *PostAnalysisHandler) publishUploadFailure(
	requestCtx context.Context,
	userID string,
	clientRequestID string,
) {
	if h.notifications == nil || strings.TrimSpace(userID) == "" ||
		strings.TrimSpace(clientRequestID) == "" {
		return
	}

	ctx, cancel := context.WithTimeout(context.WithoutCancel(requestCtx), 2*time.Second)
	defer cancel()

	err := h.notifications.Publish(ctx, domainNotification.Event{
		RecipientUserID: userID,
		Type: domainNotification.EventPostUploadFailed,
		Category: domainNotification.CategorySystem,
		ResourceType: "POST_SUBMISSION",
		ResourceID: clientRequestID,
		IdempotencyKey: "post-upload-failed:" + clientRequestID,
		Payload: json.RawMessage(`{"failure_message":"The post could not be processed. Please try again."}`),
	})
	if err != nil {
		h.logger.WarnContext(ctx, "posts.notification.upload_failure_write_failed",
			"component", "notifications",
			"reason_code", "POST_UPLOAD_FAILURE_NOTIFICATION_FAILED",
		)
	}
}

func (h *PostAnalysisHandler) failMedia(c *gin.Context, ctx context.Context, userID, requestID string, err error) {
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
		h.publishUploadFailure(ctx, userID, requestID)
		c.JSON(http.StatusGatewayTimeout, gin.H{"error": "media_processing_timeout"})
	default:
		h.publishUploadFailure(ctx, userID, requestID)
		h.logger.WarnContext(ctx, "posts.issue_analysis.media_processing_failed", "component", "post_analysis", "reason_code", "POST_ANALYSIS_IMAGE_UNPROCESSABLE")
		c.JSON(http.StatusUnprocessableEntity, gin.H{"error": "image_unprocessable"})
	}
}

func (h *PostAnalysisHandler) failAI(c *gin.Context, ctx context.Context, userID, requestID string, err error) {
	switch {
	case errors.Is(err, context.Canceled):
		return
	case errors.Is(err, context.DeadlineExceeded):
		h.publishUploadFailure(ctx, userID, requestID)
		c.JSON(http.StatusGatewayTimeout, gin.H{"error": "ai_timeout"})
	default:
		var aiErr *entrypoints.AIError
		if errors.As(err, &aiErr) {
			switch aiErr.Code {
			case entrypoints.AIErrorProviderTimeout, entrypoints.AIErrorRequestCancelled:
				h.publishUploadFailure(ctx, userID, requestID)
				c.JSON(http.StatusGatewayTimeout, gin.H{"error": "ai_timeout"})
			case entrypoints.AIErrorInvalidInput:
				c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_ai_input"})
			case entrypoints.AIErrorInvalidOutput:
				h.publishUploadFailure(ctx, userID, requestID)
				h.logger.ErrorContext(ctx, "posts.issue_analysis.invalid_ai_output", "component", "post_analysis", "reason_code", string(aiErr.Code))
				c.JSON(http.StatusBadGateway, gin.H{"error": "ai_invalid_response"})
			default:
				h.publishUploadFailure(ctx, userID, requestID)
				h.logger.WarnContext(ctx, "posts.issue_analysis.provider_unavailable", "component", "post_analysis", "reason_code", string(aiErr.Code))
				c.JSON(http.StatusServiceUnavailable, gin.H{"error": "ai_unavailable"})
			}
			return
		}
		h.publishUploadFailure(ctx, userID, requestID)
		h.logger.ErrorContext(ctx, "posts.issue_analysis.failed", "component", "post_analysis", "reason_code", "POST_ANALYSIS_FAILED")
		c.JSON(http.StatusServiceUnavailable, gin.H{"error": "ai_unavailable"})
	}
}

func (h *PostAnalysisHandler) failDraft(c *gin.Context, ctx context.Context, userID, requestID string, err error) {
	switch {
	case errors.Is(err, domainpost.ErrInvalidRequestID):
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_client_request_id"})
	case errors.Is(err, domainpost.ErrInvalidBody):
		c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_post_body"})
	case errors.Is(err, domainpost.ErrBodyTooLong):
		c.JSON(http.StatusBadRequest, gin.H{"error": "post_body_too_long"})
	case errors.Is(err, domainpost.ErrIdempotencyConflict):
		c.JSON(http.StatusConflict, gin.H{"error": "idempotency_conflict"})
	case errors.Is(err, domainpost.ErrInvalidAnalyzedContent):
		h.publishUploadFailure(ctx, userID, requestID)
		c.JSON(http.StatusBadGateway, gin.H{"error": "ai_invalid_response"})
	case errors.Is(err, context.Canceled):
		return
	case errors.Is(err, context.DeadlineExceeded):
		h.publishUploadFailure(ctx, userID, requestID)
		c.JSON(http.StatusGatewayTimeout, gin.H{"error": "request_timeout"})
	default:
		h.publishUploadFailure(ctx, userID, requestID)
		h.logger.ErrorContext(ctx, "posts.issue_analysis.draft_persistence_failed", "component", "posts", "reason_code", "POST_DRAFT_PERSISTENCE_FAILED")
		c.JSON(http.StatusServiceUnavailable, gin.H{"error": "posts_unavailable"})
	}
}
