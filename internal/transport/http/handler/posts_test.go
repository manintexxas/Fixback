package handler

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	domainpost "FB/internal/domain/post"
	"FB/internal/platform/security/token"

	"github.com/gin-gonic/gin"
)

const postTestUserID = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"

type postDraftServiceStub struct {
	authorID        string
	clientRequestID string
	body            string
	result          domainpost.Post
	err             error
	calls           int
	mapCalls        int
	mapBounds       domainpost.MapBounds
	mapStatus       domainpost.ReportStatus
	mapLimit        int
	mapPosts        []domainpost.MapPost
	mapErr          error
}

func (s *postDraftServiceStub) ListMapPosts(
	_ context.Context,
	bounds domainpost.MapBounds,
	status domainpost.ReportStatus,
	limit int,
) ([]domainpost.MapPost, error) {
	s.mapCalls++
	s.mapBounds = bounds
	s.mapStatus = status
	s.mapLimit = limit
	return s.mapPosts, s.mapErr
}

func (s *postDraftServiceStub) CreateDraft(
	_ context.Context,
	authorID string,
	clientRequestID string,
	body string,
) (domainpost.Post, error) {
	s.calls++
	s.authorID = authorID
	s.clientRequestID = clientRequestID
	s.body = body
	if s.err != nil {
		return domainpost.Post{}, s.err
	}
	return s.result, nil
}

type postsVerifierStub struct{}

func (postsVerifierStub) Verify(raw string) (token.Claims, error) {
	if raw != "valid" {
		return token.Claims{}, token.ErrInvalidAccessToken
	}
	return token.Claims{
		Subject:         postTestUserID,
		SessionFamilyID: "posts-test-session",
	}, nil
}

func newPostsHandlerForTest(t *testing.T, service postDraftCreator) *gin.Engine {
	t.Helper()
	gin.SetMode(gin.TestMode)
	handler, err := NewPostsHandler(service, postsVerifierStub{}, nil)
	if err != nil {
		t.Fatalf("NewPostsHandler() error = %v", err)
	}
	engine := gin.New()
	handler.RegisterRoutes(engine)
	return engine
}

func TestListMapPostsRequiresAuthentication(t *testing.T) {
	service := &postDraftServiceStub{}
	engine := newPostsHandlerForTest(t, service)
	response := httptest.NewRecorder()
	request := httptest.NewRequest(
		http.MethodGet,
		"/v1/posts/map?west=106.7&south=-6.3&east=106.9&north=-6.1",
		nil,
	)
	engine.ServeHTTP(response, request)

	if response.Code != http.StatusUnauthorized {
		t.Fatalf("status = %d, want %d", response.Code, http.StatusUnauthorized)
	}
	if service.mapCalls != 0 {
		t.Fatalf("map reader calls = %d, want 0", service.mapCalls)
	}
}

func TestListMapPostsUsesAuthenticatedViewportAndStatus(t *testing.T) {
	service := &postDraftServiceStub{
		mapPosts: []domainpost.MapPost{{
			ID: "post-map-1",
			Username: "reporter",
			TitleDisplay: "Damaged road",
			DescDisplay: "A damaged road surface.",
			CivicCategory: "ROAD_DAMAGE",
			ReportStatus: domainpost.ReportStatusCycle,
			PublishedAt: time.Date(2026, 12, 17, 6, 0, 0, 0, time.UTC),
			MediaURL: "/v1/posts/post-map-1/media",
			Location: domainpost.PostLocation{
				Latitude: -6.2,
				Longitude: 106.8,
				Label: "Jalan Sudirman",
			},
		}},
	}
	engine := newPostsHandlerForTest(t, service)
	response := httptest.NewRecorder()
	request := httptest.NewRequest(
		http.MethodGet,
		"/v1/posts/map?west=106.7&south=-6.3&east=106.9&north=-6.1&status=cycle&limit=32",
		nil,
	)
	request.Header.Set("Authorization", "Bearer valid")
	engine.ServeHTTP(response, request)

	if response.Code != http.StatusOK {
		t.Fatalf("status = %d body=%s, want %d", response.Code, response.Body.String(), http.StatusOK)
	}
	if service.mapCalls != 1 {
		t.Fatalf("map reader calls = %d, want 1", service.mapCalls)
	}
	if service.mapBounds != (domainpost.MapBounds{
		West: 106.7, South: -6.3, East: 106.9, North: -6.1,
	}) {
		t.Fatalf("bounds = %+v", service.mapBounds)
	}
	if service.mapStatus != domainpost.ReportStatusCycle || service.mapLimit != 32 {
		t.Fatalf("status = %q limit = %d", service.mapStatus, service.mapLimit)
	}
	for _, expected := range []string{
		"\"username\":\"reporter\"",
		"\"report_status\":\"CYCLE\"",
		"\"latitude\":-6.2",
		"\"longitude\":106.8",
		"\"label\":\"Jalan Sudirman\"",
	} {
		if !strings.Contains(response.Body.String(), expected) {
			t.Fatalf("map response %s does not contain %s", response.Body.String(), expected)
		}
	}
}

func TestListMapPostsRejectsInvalidBoundsBeforeRepository(t *testing.T) {
	service := &postDraftServiceStub{}
	engine := newPostsHandlerForTest(t, service)
	response := httptest.NewRecorder()
	request := httptest.NewRequest(
		http.MethodGet,
		"/v1/posts/map?west=106.9&south=-6.3&east=106.7&north=-6.1",
		nil,
	)
	request.Header.Set("Authorization", "Bearer valid")
	engine.ServeHTTP(response, request)

	if response.Code != http.StatusBadRequest {
		t.Fatalf("status = %d body=%s, want %d", response.Code, response.Body.String(), http.StatusBadRequest)
	}
	if service.mapCalls != 0 {
		t.Fatalf("map reader calls = %d, want 0", service.mapCalls)
	}
}

func TestCreatePostDraftRequiresAuthentication(t *testing.T) {
	service := &postDraftServiceStub{}
	engine := newPostsHandlerForTest(t, service)
	response := httptest.NewRecorder()
	request := httptest.NewRequest(
		http.MethodPost,
		"/v1/posts",
		strings.NewReader(`{"client_request_id":"request-123"}`),
	)
	request.Header.Set("Content-Type", "application/json")
	engine.ServeHTTP(response, request)

	if response.Code != http.StatusUnauthorized {
		t.Fatalf("status = %d, want %d", response.Code, http.StatusUnauthorized)
	}
	if service.calls != 0 {
		t.Fatalf("service calls = %d, want 0", service.calls)
	}
}

func TestCreatePostDraftUsesAuthenticatedAuthor(t *testing.T) {
	service := &postDraftServiceStub{
		result: domainpost.Post{
			ID:        "post-id",
			Status:    domainpost.StatusDraft,
			CreatedAt: time.Date(2026, 12, 17, 6, 0, 0, 0, time.UTC),
			UpdatedAt: time.Date(2026, 12, 17, 6, 0, 0, 0, time.UTC),
		},
	}
	engine := newPostsHandlerForTest(t, service)
	response := httptest.NewRecorder()
	request := httptest.NewRequest(
		http.MethodPost,
		"/v1/posts",
		strings.NewReader(`{"client_request_id":"request-123","body":"Street light is broken"}`),
	)
	request.Header.Set("Authorization", "Bearer valid")
	request.Header.Set("Content-Type", "application/json")
	engine.ServeHTTP(response, request)

	if response.Code != http.StatusCreated {
		t.Fatalf("status = %d body=%s, want %d", response.Code, response.Body.String(), http.StatusCreated)
	}
	if service.authorID != postTestUserID {
		t.Fatalf("author ID = %q, want authenticated principal %q", service.authorID, postTestUserID)
	}
	if service.clientRequestID != "request-123" {
		t.Fatalf("client request ID = %q", service.clientRequestID)
	}
	if service.body != "Street light is broken" {
		t.Fatalf("body = %q", service.body)
	}
	if !strings.Contains(response.Body.String(), `"status":"DRAFT"`) {
		t.Fatalf("response = %s, want DRAFT status", response.Body.String())
	}
}

func TestCreatePostDraftRejectsUnknownFields(t *testing.T) {
	service := &postDraftServiceStub{}
	engine := newPostsHandlerForTest(t, service)
	response := httptest.NewRecorder()
	request := httptest.NewRequest(
		http.MethodPost,
		"/v1/posts",
		strings.NewReader(`{"client_request_id":"request-123","is_admin":true}`),
	)
	request.Header.Set("Authorization", "Bearer valid")
	request.Header.Set("Content-Type", "application/json")
	engine.ServeHTTP(response, request)

	if response.Code != http.StatusBadRequest {
		t.Fatalf("status = %d body=%s, want %d", response.Code, response.Body.String(), http.StatusBadRequest)
	}
	if service.calls != 0 {
		t.Fatalf("service calls = %d, want 0", service.calls)
	}
}
