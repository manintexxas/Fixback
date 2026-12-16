package handler

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	appExperience "FB/internal/application/experience"
	domainExperience "FB/internal/domain/experience"
	"FB/internal/platform/security/token"

	"github.com/gin-gonic/gin"
)

type experienceHandlerStub struct{}
func (experienceHandlerStub) GrantBatch(context.Context, domainExperience.ActivityType, string, []string, domainExperience.Policy, time.Time, string, string) ([]domainExperience.RewardResult, error) {
	return nil, nil
}
func (experienceHandlerStub) FindSnapshot(context.Context, string) (domainExperience.Snapshot, error) {
	return domainExperience.Snapshot{Level: 1}, nil
}
func (experienceHandlerStub) ListNotifications(context.Context, string, int) ([]domainExperience.Notification, error) {
	return nil, nil
}
func (experienceHandlerStub) CreateFixtureRun(context.Context, string, string) (string, error) {
	return "fixture-id", nil
}
func (experienceHandlerStub) ApplyLevelFixture(context.Context, string, string, int64, int64) error { return nil }
func (experienceHandlerStub) CleanupFixtureRun(context.Context, string, string) error { return nil }
func (experienceHandlerStub) AwardPhotoPost(context.Context, string, string, bool, string, string) ([]domainExperience.RewardResult, error) {
	return nil, nil
}
func (experienceHandlerStub) AwardConnectPoint(context.Context, string, string, bool, string, string) ([]domainExperience.RewardResult, error) {
	return nil, nil
}
func (experienceHandlerStub) AwardMapContributorCompletion(context.Context, string, []string, int, bool, string, string) ([]domainExperience.RewardResult, error) {
	return nil, nil
}

type experienceVerifierStub struct{}
func (experienceVerifierStub) Verify(raw string) (token.Claims, error) {
	if raw != "valid" { return token.Claims{}, token.ErrInvalidAccessToken }
	return token.Claims{Subject: profileTestUserID, SessionFamilyID:"experience-test"}, nil
}

func newExperienceHandlerForTest(t *testing.T, environment string) *gin.Engine {
	t.Helper()
	gin.SetMode(gin.TestMode)
	service, err := appExperience.NewService(experienceHandlerStub{})
	if err != nil { t.Fatal(err) }
	handler, err := NewExperienceHandler(service, experienceVerifierStub{}, environment, nil)
	if err != nil { t.Fatal(err) }
	engine := gin.New()
	handler.RegisterRoutes(engine)
	return engine
}

func TestExperienceCurrentRequiresAuthentication(t *testing.T) {
	engine := newExperienceHandlerForTest(t, "production")
	response := httptest.NewRecorder()
	request := httptest.NewRequest(http.MethodGet, "/v1/experience/me", nil)
	engine.ServeHTTP(response, request)
	if response.Code != http.StatusUnauthorized {
		t.Fatalf("status = %d, want %d", response.Code, http.StatusUnauthorized)
	}
}

func TestExperienceFixtureRoutesOnlyRegisterInDevelopment(t *testing.T) {
	production := newExperienceHandlerForTest(t, "production")
	prodResponse := httptest.NewRecorder()
	prodRequest := httptest.NewRequest(http.MethodPost, "/v1/dev/experience/fixture-runs", nil)
	production.ServeHTTP(prodResponse, prodRequest)
	if prodResponse.Code != http.StatusNotFound {
		t.Fatalf("production fixture route status = %d, want %d", prodResponse.Code, http.StatusNotFound)
	}

	development := newExperienceHandlerForTest(t, "development")
	devResponse := httptest.NewRecorder()
	devRequest := httptest.NewRequest(http.MethodPost, "/v1/dev/experience/fixture-runs", strings.NewReader(`{"scenario":"PHOTO_POST"}`))
	devRequest.Header.Set("Authorization", "Bearer valid")
	devRequest.Header.Set("Content-Type", "application/json")
	development.ServeHTTP(devResponse, devRequest)
	if devResponse.Code != http.StatusCreated {
		t.Fatalf("development fixture route status = %d body=%s, want %d", devResponse.Code, devResponse.Body.String(), http.StatusCreated)
	}
}

func TestExperienceSetLevelFixtureIsDevelopmentOnly(t *testing.T) {
	production := newExperienceHandlerForTest(t, "production")
	prodRequest := httptest.NewRequest(http.MethodPost, "/v1/dev/experience/fixture-runs/fixture-id/set-level", strings.NewReader(`{"target_level":100}`))
	prodRequest.Header.Set("Authorization", "Bearer valid")
	prodRequest.Header.Set("Content-Type", "application/json")
	prodResponse := httptest.NewRecorder()
	production.ServeHTTP(prodResponse, prodRequest)
	if prodResponse.Code != http.StatusNotFound { t.Fatalf("production status = %d, want 404", prodResponse.Code) }

	development := newExperienceHandlerForTest(t, "development")
	request := httptest.NewRequest(http.MethodPost, "/v1/dev/experience/fixture-runs/fixture-id/set-level", strings.NewReader(`{"target_level":100,"progress_exp":500}`))
	request.Header.Set("Authorization", "Bearer valid")
	request.Header.Set("Content-Type", "application/json")
	response := httptest.NewRecorder()
	development.ServeHTTP(response, request)
	if response.Code != http.StatusOK { t.Fatalf("development status = %d body=%s, want 200", response.Code, response.Body.String()) }
	body := response.Body.String()
	for _, expected := range []string{`"level":100`, `"total_exp":50000`, `"progress_exp":500`, `"required_exp":1000`, `"next_level_total_exp":50500`} {
		if !strings.Contains(body, expected) {
			t.Fatalf("response = %s, want %s", body, expected)
		}
	}
}
