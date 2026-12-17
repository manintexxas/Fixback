package handler

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"image"
	"image/color"
	"image/png"
	"mime/multipart"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	domainNotification "FB/internal/domain/notification"
	"FB/internal/media/secureimage"
	"FB/model-api/entrypoints"

	"github.com/gin-gonic/gin"
)

type postAnalysisProcessorStub struct {
	result secureimage.Result
	err    error
	got    []byte
}

func (s *postAnalysisProcessorStub) Process(_ context.Context, original []byte) (secureimage.Result, error) {
	s.got = append([]byte(nil), original...)
	if s.err != nil {
		return secureimage.Result{}, s.err
	}
	return s.result, nil
}

type issuePostAnalyzerStub struct {
	result       entrypoints.PipelineResult
	err          error
	calls        int
	gotImage     []byte
	gotMIME      string
	gotPostText  string
}

func (s *issuePostAnalyzerStub) AnalyzePost(
	_ context.Context,
	input entrypoints.Model1Input,
	userPostText string,
) (entrypoints.PipelineResult, error) {
	s.calls++
	s.gotImage = append([]byte(nil), input.ImageBytes...)
	s.gotMIME = input.MIMEType
	s.gotPostText = userPostText
	if s.err != nil {
		return entrypoints.PipelineResult{}, s.err
	}
	return s.result, nil
}

type notificationPublisherStub struct {
	events []domainNotification.Event
	err error
}

func (s *notificationPublisherStub) Publish(_ context.Context, event domainNotification.Event) error {
	s.events = append(s.events, event)
	return s.err
}

func postAnalysisTestPNG(t *testing.T) []byte {
	t.Helper()
	img := image.NewRGBA(image.Rect(0, 0, 32, 32))
	for y := 0; y < 32; y++ {
		for x := 0; x < 32; x++ {
			if (x/4+y/4)%2 == 0 {
				img.Set(x, y, color.RGBA{R: 40, G: 90, B: 120, A: 255})
			} else {
				img.Set(x, y, color.RGBA{R: 210, G: 190, B: 70, A: 255})
			}
		}
	}
	var output bytes.Buffer
	if err := png.Encode(&output, img); err != nil {
		t.Fatalf("encode test PNG: %v", err)
	}
	return output.Bytes()
}

func newPostAnalysisEngine(t *testing.T, processor postAnalysisImageProcessor, analyzer issuePostAnalyzer) *gin.Engine {
	t.Helper()
	gin.SetMode(gin.TestMode)
	handler, err := NewPostAnalysisHandler(processor, analyzer, postsVerifierStub{}, nil)
	if err != nil {
		t.Fatalf("NewPostAnalysisHandler() error = %v", err)
	}
	engine := gin.New()
	handler.RegisterRoutes(engine)
	return engine
}

func postAnalysisRequest(t *testing.T, imageBytes []byte, body string, authenticated bool) *http.Request {
	t.Helper()
	var payload bytes.Buffer
	writer := multipart.NewWriter(&payload)
	imagePart, err := writer.CreateFormFile("image", "evidence.png")
	if err != nil {
		t.Fatalf("CreateFormFile() error = %v", err)
	}
	if _, err := imagePart.Write(imageBytes); err != nil {
		t.Fatalf("write image part: %v", err)
	}
	if body != "" {
		if err := writer.WriteField("body", body); err != nil {
			t.Fatalf("WriteField() error = %v", err)
		}
	}
	if err := writer.WriteField("client_request_id", "analysis-request-123"); err != nil {
		t.Fatalf("WriteField(client_request_id) error = %v", err)
	}
	if err := writer.Close(); err != nil {
		t.Fatalf("close multipart writer: %v", err)
	}

	request := httptest.NewRequest(http.MethodPost, "/v1/posts/analyze", &payload)
	request.Header.Set("Content-Type", writer.FormDataContentType())
	if authenticated {
		request.Header.Set("Authorization", "Bearer valid")
	}
	return request
}

func TestAnalyzePostServerMediaFailureCreatesActivityNotification(t *testing.T) {
	processor := &postAnalysisProcessorStub{err: errors.New("internal image processor failure")}
	analyzer := &issuePostAnalyzerStub{}
	handler, err := NewPostAnalysisHandler(processor, analyzer, postsVerifierStub{}, nil)
	if err != nil {
		t.Fatalf("NewPostAnalysisHandler() error = %v", err)
	}
	publisher := &notificationPublisherStub{}
	handler.SetNotificationPublisher(publisher)

	engine := gin.New()
	handler.RegisterRoutes(engine)
	response := httptest.NewRecorder()
	engine.ServeHTTP(response, postAnalysisRequest(t, postAnalysisTestPNG(t), "Pothole", true))

	if response.Code != http.StatusUnprocessableEntity {
		t.Fatalf("status = %d body=%s, want 422", response.Code, response.Body.String())
	}
	if len(publisher.events) != 1 {
		t.Fatalf("published failure notifications = %d, want 1", len(publisher.events))
	}
	event := publisher.events[0]
	if event.Type != domainNotification.EventPostUploadFailed ||
		event.Category != domainNotification.CategorySystem ||
		event.IdempotencyKey != "post-upload-failed:analysis-request-123" ||
		event.ResourceType != "POST_SUBMISSION" {
		t.Fatalf("failure notification event = %+v", event)
	}
	if !strings.Contains(string(event.Payload), "could not be processed") {
		t.Fatalf("failure payload = %s", event.Payload)
	}
}

func TestAnalyzePostRequiresAuthentication(t *testing.T) {
	processor := &postAnalysisProcessorStub{}
	analyzer := &issuePostAnalyzerStub{}
	engine := newPostAnalysisEngine(t, processor, analyzer)
	response := httptest.NewRecorder()
	engine.ServeHTTP(response, postAnalysisRequest(t, postAnalysisTestPNG(t), "A pothole near the bus stop", false))

	if response.Code != http.StatusUnauthorized {
		t.Fatalf("status = %d, want %d", response.Code, http.StatusUnauthorized)
	}
	if analyzer.calls != 0 {
		t.Fatalf("AI calls = %d, want 0", analyzer.calls)
	}
}

func TestAnalyzePostRunsSecureImageBeforeAIAndPassesCaption(t *testing.T) {
	source := postAnalysisTestPNG(t)
	sanitized := postAnalysisTestPNG(t)
	processor := &postAnalysisProcessorStub{
		result: secureimage.Result{
			SanitizedBytes: sanitized,
			SanitizedExtension: ".png",
			Evidence: secureimage.EvidenceSnapshot{
				Fingerprint: secureimage.ImageFingerprint{SanitizedFormat: "png"},
				EditingFootprint: secureimage.EditingFootprint{
					Status: secureimage.FootprintNoStrongCandidate,
					Indicators: []secureimage.FootprintIndicator{},
				},
			},
		},
	}
	analyzer := &issuePostAnalyzerStub{
		result: entrypoints.PipelineResult{Status: entrypoints.PipelineCompleted},
	}
	engine := newPostAnalysisEngine(t, processor, analyzer)
	response := httptest.NewRecorder()
	engine.ServeHTTP(response, postAnalysisRequest(t, source, "Aspal berlubang di dekat halte.", true))

	if response.Code != http.StatusOK {
		t.Fatalf("status = %d body=%s, want %d", response.Code, response.Body.String(), http.StatusOK)
	}
	if !bytes.Equal(processor.got, source) {
		t.Fatal("SecureImage did not receive the original image bytes")
	}
	if analyzer.calls != 1 {
		t.Fatalf("AI calls = %d, want 1", analyzer.calls)
	}
	if !bytes.Equal(analyzer.gotImage, sanitized) {
		t.Fatal("AI must receive the sanitized derivative, not the original bytes")
	}
	if analyzer.gotMIME != "image/png" {
		t.Fatalf("AI MIME type = %q, want image/png", analyzer.gotMIME)
	}
	if analyzer.gotPostText != "Aspal berlubang di dekat halte." {
		t.Fatalf("AI post text = %q", analyzer.gotPostText)
	}

	var payload struct {
		Data postAnalysisResponse `json:"data"`
	}
	if err := json.Unmarshal(response.Body.Bytes(), &payload); err != nil {
		t.Fatalf("decode response: %v", err)
	}
	if payload.Data.Status != "ISSUE_ELIGIBLE" || !payload.Data.IssueEligible {
		t.Fatalf("unexpected analysis status: %+v", payload.Data)
	}
	if payload.Data.Persisted {
		t.Fatal("analysis preflight must not persist a post")
	}
	if strings.Contains(response.Body.String(), "GPS") || strings.Contains(response.Body.String(), "source_report") {
		t.Fatal("response must not expose raw GPS or source metadata")
	}
}

func TestAnalyzePostKeepsModel2ReviewAsTerminalNotEligible(t *testing.T) {
	pngBytes := postAnalysisTestPNG(t)
	processor := &postAnalysisProcessorStub{
		result: secureimage.Result{
			SanitizedBytes: pngBytes,
			SanitizedExtension: ".png",
			Evidence: secureimage.EvidenceSnapshot{
				Fingerprint: secureimage.ImageFingerprint{SanitizedFormat: "png"},
			},
		},
	}
	analyzer := &issuePostAnalyzerStub{
		result: entrypoints.PipelineResult{Status: entrypoints.PipelineNeedsReview},
	}
	engine := newPostAnalysisEngine(t, processor, analyzer)
	response := httptest.NewRecorder()
	engine.ServeHTTP(response, postAnalysisRequest(t, pngBytes, "Laporan ini mungkin terkait fasilitas umum.", true))

	if response.Code != http.StatusOK {
		t.Fatalf("status = %d body=%s", response.Code, response.Body.String())
	}
	if analyzer.calls != 1 {
		t.Fatalf("AI calls = %d, want 1", analyzer.calls)
	}
	if !strings.Contains(response.Body.String(), `"status":"NEEDS_REVIEW"`) ||
		!strings.Contains(response.Body.String(), `"issue_eligible":false`) {
		t.Fatalf("review must be terminal and not issue eligible: %s", response.Body.String())
	}
}

func TestAnalyzePostReturnsUnavailableWhenAIIsNotConfigured(t *testing.T) {
	engine := newPostAnalysisEngine(t, &postAnalysisProcessorStub{}, nil)
	response := httptest.NewRecorder()
	request := httptest.NewRequest(http.MethodPost, "/v1/posts/analyze", strings.NewReader(""))
	request.Header.Set("Authorization", "Bearer valid")
	engine.ServeHTTP(response, request)

	if response.Code != http.StatusServiceUnavailable {
		t.Fatalf("status = %d body=%s, want %d", response.Code, response.Body.String(), http.StatusServiceUnavailable)
	}
	if !strings.Contains(response.Body.String(), "ai_unavailable") {
		t.Fatalf("response = %s", response.Body.String())
	}
}
