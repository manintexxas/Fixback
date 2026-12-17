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

	mediaimage "FB/internal/media/secureimage"
	secureimageapi "github.com/manintexxas/idiomatic-desain-pattern/03-SecureImage"
	"FB/internal/platform/security/token"
	"github.com/gin-gonic/gin"
)

const mediaInspectionTestUserID = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"

type mediaProcessorStub struct {
	result mediaimage.Result
	err error
	calls int
	input []byte
}

func (s *mediaProcessorStub) Process(_ context.Context, original []byte) (mediaimage.Result, error) {
	s.calls++
	s.input = bytes.Clone(original)
	return s.result, s.err
}

type mediaInspectionVerifierStub struct{}

func (mediaInspectionVerifierStub) Verify(raw string) (token.Claims, error) {
	if raw != "valid" {
		return token.Claims{}, token.ErrInvalidAccessToken
	}
	return token.Claims{Subject: mediaInspectionTestUserID, SessionFamilyID: "media-test-session"}, nil
}

func newMediaInspectionTestEngine(t *testing.T, processor mediaImageProcessor) *gin.Engine {
	t.Helper()
	gin.SetMode(gin.TestMode)
	h, err := NewMediaInspectionHandler(processor, mediaInspectionVerifierStub{}, nil)
	if err != nil {
		t.Fatalf("NewMediaInspectionHandler() error = %v", err)
	}
	engine := gin.New()
	h.RegisterRoutes(engine)
	return engine
}

func makeMultipartImageRequest(t *testing.T, authorization string, content []byte) *http.Request {
	t.Helper()
	var body bytes.Buffer
	writer := multipart.NewWriter(&body)
	part, err := writer.CreateFormFile("image", "source.png")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := part.Write(content); err != nil {
		t.Fatal(err)
	}
	if err := writer.Close(); err != nil {
		t.Fatal(err)
	}
	request := httptest.NewRequest(http.MethodPost, "/v1/media/inspect", &body)
	request.Header.Set("Content-Type", writer.FormDataContentType())
	if authorization != "" {
		request.Header.Set("Authorization", authorization)
	}
	return request
}

func validPNG(t *testing.T) []byte {
	t.Helper()
	img := image.NewRGBA(image.Rect(0, 0, 32, 24))
	for y := 0; y < 24; y++ {
		for x := 0; x < 32; x++ {
			img.Set(x, y, color.RGBA{R:uint8(x*7), G:uint8(y*9), B:uint8(x+y), A:255})
		}
	}
	var output bytes.Buffer
	if err := png.Encode(&output, img); err != nil {
		t.Fatal(err)
	}
	return output.Bytes()
}

func TestMediaInspectionRequiresAuthentication(t *testing.T) {
	processor := &mediaProcessorStub{}
	engine := newMediaInspectionTestEngine(t, processor)
	response := httptest.NewRecorder()
	engine.ServeHTTP(response, makeMultipartImageRequest(t, "", validPNG(t)))
	if response.Code != http.StatusUnauthorized {
		t.Fatalf("status = %d, want %d", response.Code, http.StatusUnauthorized)
	}
	if processor.calls != 0 {
		t.Fatalf("processor calls = %d, want 0", processor.calls)
	}
}

func TestMediaInspectionReturnsProcessableSummaryWithoutEvidenceLeaks(t *testing.T) {
	processor := &mediaProcessorStub{
		result: mediaimage.Result{
			Evidence: mediaimage.EvidenceSnapshot{
				Fingerprint: mediaimage.ImageFingerprint{
					OriginalSHA256: "original-hash", OriginalFormat: "png", OriginalSizeBytes: 1200,
					OriginalWidth: 32, OriginalHeight: 24,
					SanitizedSHA256: "clean-hash", SanitizedFormat: "png", SanitizedSizeBytes: 900,
					SanitizedWidth: 32, SanitizedHeight: 24,
				},
				EditingFootprint: mediaimage.EditingFootprint{
					Status: mediaimage.FootprintCandidatesFound,
					Indicators: []mediaimage.FootprintIndicator{{
						Code: "IMAGE_EDITOR_DECLARED",
						Category: mediaimage.FootprintImageEditor,
						MatchStrength: mediaimage.FootprintMatchStrong,
					}},
				},
			},
			SanitizedBytes: []byte("temporary-only"),
		},
	}
	processor.result.Evidence.SourceReport.Processing = &secureimageProcessingReportFixture

	engine := newMediaInspectionTestEngine(t, processor)
	response := httptest.NewRecorder()
	original := validPNG(t)
	engine.ServeHTTP(response, makeMultipartImageRequest(t, "Bearer valid", original))

	if response.Code != http.StatusOK {
		t.Fatalf("status = %d body=%s, want %d", response.Code, response.Body.String(), http.StatusOK)
	}
	if processor.calls != 1 || !bytes.Equal(processor.input, original) {
		t.Fatal("processor did not receive the original image bytes")
	}
	body := response.Body.String()
	for _, expected := range []string{
		"\"status\":\"PROCESSABLE\"",
		"\"format\":\"png\"",
		"\"indicator_count\":1",
		"\"category\":\"IMAGE_EDITOR\"",
		"\"match_strength\":\"STRONG_METADATA_MATCH\"",
		"\"quality\":",
		"\"mean_luminance\":",
	} {
		if !strings.Contains(body, expected) {
			t.Fatalf("response does not contain %q: %s", expected, body)
		}
	}
	for _, forbidden := range []string{"latitude", "longitude", "raw_tags", "temporary-only", "declared_software"} {
		if strings.Contains(strings.ToLower(body), forbidden) {
			t.Fatalf("response leaked internal data %q: %s", forbidden, body)
		}
	}
}

func TestMediaInspectionRunsSecureImageInMemory(t *testing.T) {
	engine := newMediaInspectionTestEngine(t, mediaimage.NewProcessor())
	response := httptest.NewRecorder()
	engine.ServeHTTP(response, makeMultipartImageRequest(t, "Bearer valid", validPNG(t)))

	if response.Code != http.StatusOK {
		t.Fatalf("status = %d body=%s, want %d", response.Code, response.Body.String(), http.StatusOK)
	}

	var payload struct {
		Data struct {
			Status string `json:"status"`
			Sanitized struct {
				VerificationState string `json:"verification_state"`
			} `json:"sanitized"`
			Quality struct {
				Status string `json:"status"`
				Blur struct {
					Status string `json:"status"`
				} `json:"blur"`
			} `json:"quality"`
		} `json:"data"`
	}
	if err := json.Unmarshal(response.Body.Bytes(), &payload); err != nil {
		t.Fatalf("decode inspection response: %v", err)
	}
	if payload.Data.Status != "PROCESSABLE" {
		t.Fatalf("status = %q, want PROCESSABLE", payload.Data.Status)
	}
	if payload.Data.Sanitized.VerificationState != "passed" {
		t.Fatalf("sanitized verification = %q, want passed", payload.Data.Sanitized.VerificationState)
	}
	if payload.Data.Quality.Status == "" || payload.Data.Quality.Blur.Status == "" {
		t.Fatalf("quality result missing from response: %+v", payload.Data.Quality)
	}
}

func TestMediaInspectionMapsUnsupportedFormat(t *testing.T) {
	processor := &mediaProcessorStub{err: mediaimage.ErrUnsupportedFormat}
	engine := newMediaInspectionTestEngine(t, processor)
	response := httptest.NewRecorder()
	engine.ServeHTTP(response, makeMultipartImageRequest(t, "Bearer valid", []byte("not an image")))
	if response.Code != http.StatusUnsupportedMediaType {
		t.Fatalf("status = %d body=%s", response.Code, response.Body.String())
	}
	if !strings.Contains(response.Body.String(), "unsupported_image_format") {
		t.Fatalf("response = %s", response.Body.String())
	}
}

func TestMediaInspectionMapsUnprocessableImage(t *testing.T) {
	processor := &mediaProcessorStub{err: errors.New("decoder internal error with sensitive details")}
	engine := newMediaInspectionTestEngine(t, processor)
	response := httptest.NewRecorder()
	engine.ServeHTTP(response, makeMultipartImageRequest(t, "Bearer valid", []byte("broken image")))
	if response.Code != http.StatusUnprocessableEntity {
		t.Fatalf("status = %d body=%s", response.Code, response.Body.String())
	}
	if strings.Contains(response.Body.String(), "sensitive details") {
		t.Fatalf("internal error was exposed: %s", response.Body.String())
	}
}

func TestMediaInspectionRejectsWrongMultipartField(t *testing.T) {
	var body bytes.Buffer
	writer := multipart.NewWriter(&body)
	part, err := writer.CreateFormFile("file", "source.png")
	if err != nil { t.Fatal(err) }
	_, _ = part.Write(validPNG(t))
	_ = writer.Close()

	request := httptest.NewRequest(http.MethodPost, "/v1/media/inspect", &body)
	request.Header.Set("Content-Type", writer.FormDataContentType())
	request.Header.Set("Authorization", "Bearer valid")
	response := httptest.NewRecorder()
	engine := newMediaInspectionTestEngine(t, &mediaProcessorStub{})
	engine.ServeHTTP(response, request)

	if response.Code != http.StatusBadRequest || !strings.Contains(response.Body.String(), "image_field_required") {
		t.Fatalf("status = %d body=%s", response.Code, response.Body.String())
	}
}

var secureimageProcessingReportFixture = secureimageapi.ProcessingReport{
	DecodeState:"passed", ReencodeState:"passed", SanitizationState:"passed",
	VerificationState:"passed", OutputFormat:"png", OutputWidth:32, OutputHeight:24,
	OutputSizeBytes:900, OutputSHA256:"clean-hash",
}
