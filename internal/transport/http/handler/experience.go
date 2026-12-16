package handler

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"time"

	appExperience "FB/internal/application/experience"
	domainExperience "FB/internal/domain/experience"
	httpMiddleware "FB/internal/transport/http/middleware"

	"github.com/gin-gonic/gin"
)

type experienceService interface {
	FindSnapshot(context.Context, string) (domainExperience.Snapshot, error)
	ListNotifications(context.Context, string, int) ([]domainExperience.Notification, error)
	CreateFixtureRun(context.Context, string, string) (string, error)
	SetLevelFixture(context.Context, string, string, int64, int64) (domainExperience.LevelFixtureResult, error)
	CleanupFixtureRun(context.Context, string, string) error
	AwardPhotoPost(context.Context, string, string, bool, string, string) ([]domainExperience.RewardResult, error)
	AwardConnectPoint(context.Context, string, string, bool, string, string) ([]domainExperience.RewardResult, error)
	AwardMapContributorCompletion(context.Context, string, []string, int, bool, string, string) ([]domainExperience.RewardResult, error)
}

type ExperienceHandler struct {
	service experienceService
	verifier httpMiddleware.AccessTokenVerifier
	environment string
	logger *slog.Logger
}

func NewExperienceHandler(service *appExperience.Service, verifier httpMiddleware.AccessTokenVerifier, environment string, logger *slog.Logger) (*ExperienceHandler, error) {
	if service == nil { return nil, errors.New("experience service is required") }
	if verifier == nil { return nil, errors.New("experience access token verifier is required") }
	if logger == nil { logger = slog.Default() }
	return &ExperienceHandler{service: service, verifier: verifier, environment: environment, logger: logger}, nil
}

func (h *ExperienceHandler) RegisterRoutes(engine *gin.Engine) {
	auth := httpMiddleware.Authentication(h.verifier)
	engine.GET("/v1/experience/me", auth, h.current)
	engine.GET("/v1/experience/notifications", auth, h.notifications)
	if h.environment != "development" { return }

	dev := engine.Group("/v1/dev/experience", auth)
	dev.POST("/fixture-runs", h.createFixtureRun)
	dev.POST("/fixture-runs/:runID/set-level", h.setLevelFixture)
	dev.POST("/fixture-runs/:runID/photo-post", h.fixturePhotoPost)
	dev.POST("/fixture-runs/:runID/connect-point", h.fixtureConnectPoint)
	dev.POST("/fixture-runs/:runID/map-contributor", h.fixtureMapContributor)
	dev.DELETE("/fixture-runs/:runID", h.cleanupFixtureRun)
}

func (h *ExperienceHandler) current(c *gin.Context) {
	principal, ok := httpMiddleware.PrincipalFromContext(c)
	if !ok { c.JSON(http.StatusUnauthorized, gin.H{"error":"unauthorized"}); return }
	ctx, cancel := context.WithTimeout(c.Request.Context(), 5*time.Second); defer cancel()
	snapshot, err := h.service.FindSnapshot(ctx, principal.UserID)
	if err != nil { h.fail(c, ctx, "experience.current.read_failed", err); return }
	c.JSON(http.StatusOK, gin.H{"data": snapshot})
}

func (h *ExperienceHandler) notifications(c *gin.Context) {
	principal, ok := httpMiddleware.PrincipalFromContext(c)
	if !ok { c.JSON(http.StatusUnauthorized, gin.H{"error":"unauthorized"}); return }
	ctx, cancel := context.WithTimeout(c.Request.Context(), 5*time.Second); defer cancel()
	items, err := h.service.ListNotifications(ctx, principal.UserID, 20)
	if err != nil { h.fail(c, ctx, "experience.notifications.read_failed", err); return }
	c.JSON(http.StatusOK, gin.H{"data": items})
}

type createFixtureRunRequest struct { Scenario string `json:"scenario" binding:"required"` }
func (h *ExperienceHandler) createFixtureRun(c *gin.Context) {
	principal, _ := httpMiddleware.PrincipalFromContext(c)
	var request createFixtureRunRequest
	if err := c.ShouldBindJSON(&request); err != nil { c.JSON(http.StatusBadRequest, gin.H{"error":"invalid_request"}); return }
	ctx, cancel := context.WithTimeout(c.Request.Context(), 5*time.Second); defer cancel()
	id, err := h.service.CreateFixtureRun(ctx, principal.UserID, request.Scenario)
	if err != nil { h.fail(c, ctx, "experience.fixture.create_failed", err); return }
	c.JSON(http.StatusCreated, gin.H{"data": gin.H{"fixture_run_id": id, "scenario": request.Scenario}})
}

type fixturePhotoPostRequest struct { PostID string `json:"post_id" binding:"required"`; Validated bool `json:"validated"` }
func (h *ExperienceHandler) fixturePhotoPost(c *gin.Context) {
	principal, _ := httpMiddleware.PrincipalFromContext(c)
	var request fixturePhotoPostRequest
	if err := c.ShouldBindJSON(&request); err != nil { c.JSON(http.StatusBadRequest, gin.H{"error":"invalid_request"}); return }
	ctx, cancel := context.WithTimeout(c.Request.Context(), 5*time.Second); defer cancel()
	results, err := h.service.AwardPhotoPost(ctx, principal.UserID, request.PostID, request.Validated, c.Param("runID"), principal.UserID)
	if err != nil { h.fail(c, ctx, "experience.fixture.photo_post_failed", err); return }
	c.JSON(http.StatusOK, gin.H{"data": results})
}

type fixtureConnectPointRequest struct { OtherUserID string `json:"other_user_id" binding:"required"`; Connected bool `json:"connected"` }
func (h *ExperienceHandler) fixtureConnectPoint(c *gin.Context) {
	principal, _ := httpMiddleware.PrincipalFromContext(c)
	var request fixtureConnectPointRequest
	if err := c.ShouldBindJSON(&request); err != nil { c.JSON(http.StatusBadRequest, gin.H{"error":"invalid_request"}); return }
	ctx, cancel := context.WithTimeout(c.Request.Context(), 5*time.Second); defer cancel()
	results, err := h.service.AwardConnectPoint(ctx, principal.UserID, request.OtherUserID, request.Connected, c.Param("runID"), principal.UserID)
	if err != nil { h.fail(c, ctx, "experience.fixture.connect_point_failed", err); return }
	c.JSON(http.StatusOK, gin.H{"data": results})
}

type fixtureMapContributorRequest struct {
	ReportID string `json:"report_id" binding:"required"`
	ContributorUserIDs []string `json:"contributor_user_ids" binding:"required"`
	ConfirmationCount int `json:"confirmation_count" binding:"required"`
	ReportCompleted bool `json:"report_completed"`
}
func (h *ExperienceHandler) fixtureMapContributor(c *gin.Context) {
	principal, _ := httpMiddleware.PrincipalFromContext(c)
	var request fixtureMapContributorRequest
	if err := c.ShouldBindJSON(&request); err != nil { c.JSON(http.StatusBadRequest, gin.H{"error":"invalid_request"}); return }
	ctx, cancel := context.WithTimeout(c.Request.Context(), 10*time.Second); defer cancel()
	results, err := h.service.AwardMapContributorCompletion(ctx, request.ReportID, request.ContributorUserIDs, request.ConfirmationCount, request.ReportCompleted, c.Param("runID"), principal.UserID)
	if err != nil { h.fail(c, ctx, "experience.fixture.map_contributor_failed", err); return }
	c.JSON(http.StatusOK, gin.H{"data": results})
}

type setLevelFixtureRequest struct {
	TargetLevel int64 `json:"target_level" binding:"required,min=1,max=100"`
	ProgressEXP int64 `json:"progress_exp" binding:"gte=0"`
}

func (h *ExperienceHandler) setLevelFixture(c *gin.Context) {
	principal, ok := httpMiddleware.PrincipalFromContext(c)
	if !ok { c.JSON(http.StatusUnauthorized, gin.H{"error": "unauthorized"}); return }
	var request setLevelFixtureRequest
	if err := c.ShouldBindJSON(&request); err != nil { c.JSON(http.StatusBadRequest, gin.H{"error": "invalid_request"}); return }
	ctx, cancel := context.WithTimeout(c.Request.Context(), 5*time.Second)
	defer cancel()
	result, err := h.service.SetLevelFixture(ctx, c.Param("runID"), principal.UserID, request.TargetLevel, request.ProgressEXP)
	if err != nil { h.fail(c, ctx, "experience.fixture.set_level_failed", err); return }
	c.JSON(http.StatusOK, gin.H{"data": result})
}

func (h *ExperienceHandler) cleanupFixtureRun(c *gin.Context) {
	principal, _ := httpMiddleware.PrincipalFromContext(c)
	ctx, cancel := context.WithTimeout(c.Request.Context(), 5*time.Second); defer cancel()
	if err := h.service.CleanupFixtureRun(ctx, c.Param("runID"), principal.UserID); err != nil {
		h.fail(c, ctx, "experience.fixture.cleanup_failed", err); return
	}
	c.Status(http.StatusNoContent)
}

func (h *ExperienceHandler) fail(c *gin.Context, ctx context.Context, event string, err error) {
	switch {
	case errors.Is(err, domainExperience.ErrFixtureRunNotFound):
		c.JSON(http.StatusNotFound, gin.H{"error":"fixture_run_not_found"})
	case errors.Is(err, domainExperience.ErrUserNotFound):
		c.JSON(http.StatusNotFound, gin.H{"error":"account_not_found"})
	case errors.Is(err, domainExperience.ErrReportNotComplete):
		c.JSON(http.StatusUnprocessableEntity, gin.H{"error":"report_not_complete"})
	case errors.Is(err, domainExperience.ErrFixtureScenarioMismatch):
		c.JSON(http.StatusBadRequest, gin.H{"error":"fixture_scenario_mismatch"})
	case errors.Is(err, domainExperience.ErrInvalidLevel):
		c.JSON(http.StatusBadRequest, gin.H{"error":"invalid_level"})
	case errors.Is(err, domainExperience.ErrInvalidRecipient), errors.Is(err, domainExperience.ErrInvalidActivity), errors.Is(err, domainExperience.ErrUnsupportedActivity):
		c.JSON(http.StatusBadRequest, gin.H{"error":"invalid_experience_activity"})
	case errors.Is(err, context.Canceled):
		return
	case errors.Is(err, context.DeadlineExceeded):
		c.JSON(http.StatusGatewayTimeout, gin.H{"error":"request_timeout"})
	default:
		h.logger.ErrorContext(ctx, event, "component", "experience", "reason_code", "EXPERIENCE_OPERATION_FAILED")
		c.JSON(http.StatusServiceUnavailable, gin.H{"error":"experience_unavailable"})
	}
}
