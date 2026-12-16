package experience

import (
	"context"
	"errors"
	"fmt"
	"sort"
	"strings"
	"time"

	domainExperience "FB/internal/domain/experience"
)

const (
	reportContributorThreshold = 20
	jakartaTimezone             = "Asia/Jakarta"
)

type Repository interface {
	GrantBatch(
		ctx context.Context,
		activity domainExperience.ActivityType,
		sourceKey string,
		recipientIDs []string,
		policy domainExperience.Policy,
		earningDay time.Time,
		fixtureRunID string,
		fixtureOwnerID string,
	) ([]domainExperience.RewardResult, error)
	FindSnapshot(ctx context.Context, userID string) (domainExperience.Snapshot, error)
	ListNotifications(ctx context.Context, userID string, limit int) ([]domainExperience.Notification, error)
	CreateFixtureRun(ctx context.Context, creatorUserID, scenario string) (string, error)
	ApplyLevelFixture(ctx context.Context, fixtureRunID, userID string, targetLevel, totalEXP int64) error
	CleanupFixtureRun(ctx context.Context, fixtureRunID, creatorUserID string) error
}

type Service struct {
	repository Repository
	now        func() time.Time
	location   *time.Location
}

func NewService(repository Repository) (*Service, error) {
	return NewServiceWithClock(repository, time.Now)
}

func NewServiceWithClock(repository Repository, now func() time.Time) (*Service, error) {
	if repository == nil {
		return nil, errors.New("experience repository is required")
	}
	if now == nil {
		return nil, errors.New("experience clock is required")
	}
	location, err := time.LoadLocation(jakartaTimezone)
	if err != nil {
		return nil, fmt.Errorf("load experience timezone: %w", err)
	}
	return &Service{repository: repository, now: now, location: location}, nil
}

func (s *Service) AwardPhotoPost(
	ctx context.Context,
	userID, postID string,
	validated bool,
	fixtureRunID, fixtureOwnerID string,
) ([]domainExperience.RewardResult, error) {
	if !validated {
		return []domainExperience.RewardResult{{
			UserID: userID, Activity: domainExperience.ActivityPhotoPost,
			Status: domainExperience.RewardStatusNotEligible, CreatedAt: s.now(),
		}}, nil
	}
	if postID = strings.TrimSpace(postID); postID == "" {
		return nil, domainExperience.ErrInvalidActivity
	}
	return s.grant(ctx, domainExperience.ActivityPhotoPost, s.fixtureSource(fixtureRunID, "photo-post:"+postID),
		[]string{userID}, fixtureRunID, fixtureOwnerID)
}

func (s *Service) AwardConnectPoint(
	ctx context.Context,
	userA, userB string,
	connected bool,
	fixtureRunID, fixtureOwnerID string,
) ([]domainExperience.RewardResult, error) {
	if !connected {
		return []domainExperience.RewardResult{{Activity: domainExperience.ActivityConnectPoint,
			Status: domainExperience.RewardStatusNotEligible}}, nil
	}
	left, right := strings.TrimSpace(userA), strings.TrimSpace(userB)
	if left == "" || right == "" || strings.EqualFold(left, right) {
		return nil, domainExperience.ErrInvalidRecipient
	}
	recipients := []string{left, right}
	sort.Strings(recipients)
	sourceKey := s.fixtureSource(fixtureRunID, "connection:"+recipients[0]+":"+recipients[1])
	return s.grant(ctx, domainExperience.ActivityConnectPoint, sourceKey, recipients, fixtureRunID, fixtureOwnerID)
}

func (s *Service) AwardMapContributorCompletion(
	ctx context.Context,
	reportID string,
	contributorIDs []string,
	confirmationCount int,
	reportCompleted bool,
	fixtureRunID, fixtureOwnerID string,
) ([]domainExperience.RewardResult, error) {
	if strings.TrimSpace(reportID) == "" || !reportCompleted || confirmationCount != reportContributorThreshold {
		return nil, domainExperience.ErrReportNotComplete
	}
	recipients := make([]string, 0, len(contributorIDs))
	seen := make(map[string]struct{}, len(contributorIDs))
	for _, rawID := range contributorIDs {
		userID := strings.TrimSpace(rawID)
		if userID == "" {
			return nil, domainExperience.ErrInvalidRecipient
		}
		if _, exists := seen[userID]; exists {
			return nil, domainExperience.ErrInvalidRecipient
		}
		seen[userID] = struct{}{}
		recipients = append(recipients, userID)
	}
	if len(recipients) != reportContributorThreshold {
		return nil, domainExperience.ErrReportNotComplete
	}
	sort.Strings(recipients)
	sourceKey := s.fixtureSource(fixtureRunID, "report:"+strings.TrimSpace(reportID))
	return s.grant(ctx, domainExperience.ActivityMapContributor, sourceKey, recipients, fixtureRunID, fixtureOwnerID)
}

func (s *Service) grant(
	ctx context.Context,
	activity domainExperience.ActivityType,
	sourceKey string,
	recipients []string,
	fixtureRunID, fixtureOwnerID string,
) ([]domainExperience.RewardResult, error) {
	if strings.TrimSpace(sourceKey) == "" || len(recipients) == 0 {
		return nil, domainExperience.ErrInvalidActivity
	}
	policy, err := domainExperience.PolicyFor(activity)
	if err != nil {
		return nil, err
	}
	now := s.now().In(s.location)
	earningDay := time.Date(now.Year(), now.Month(), now.Day(), 0, 0, 0, 0, s.location)
	return s.repository.GrantBatch(ctx, activity, sourceKey, recipients, policy, earningDay, fixtureRunID, fixtureOwnerID)
}

func (s *Service) fixtureSource(runID, source string) string {
	if strings.TrimSpace(runID) == "" {
		return source
	}
	return "fixture:" + strings.TrimSpace(runID) + ":" + source
}

func (s *Service) FindSnapshot(ctx context.Context, userID string) (domainExperience.Snapshot, error) {
	return s.repository.FindSnapshot(ctx, userID)
}

func (s *Service) ListNotifications(ctx context.Context, userID string, limit int) ([]domainExperience.Notification, error) {
	if limit <= 0 || limit > 50 {
		limit = 20
	}
	return s.repository.ListNotifications(ctx, userID, limit)
}

func (s *Service) CreateFixtureRun(ctx context.Context, creatorUserID, scenario string) (string, error) {
	switch scenario {
	case "PHOTO_POST", "CONNECT_POINT", "MAP_CONTRIBUTOR", "SET_LEVEL":
	default:
		return "", domainExperience.ErrInvalidActivity
	}
	return s.repository.CreateFixtureRun(ctx, creatorUserID, scenario)
}

func (s *Service) SetLevelFixture(ctx context.Context, fixtureRunID, userID string, targetLevel, progressEXP int64) (domainExperience.LevelFixtureResult, error) {
	if strings.TrimSpace(fixtureRunID) == "" || strings.TrimSpace(userID) == "" {
		return domainExperience.LevelFixtureResult{}, domainExperience.ErrFixtureRunNotFound
	}
	if targetLevel < 1 || targetLevel > domainExperience.MaximumLevel || progressEXP < 0 {
		return domainExperience.LevelFixtureResult{}, domainExperience.ErrInvalidLevel
	}
	levelStartEXP, ok := domainExperience.TotalEXPRequiredForLevel(targetLevel)
	if !ok {
		return domainExperience.LevelFixtureResult{}, domainExperience.ErrInvalidLevel
	}
	requiredEXP := domainExperience.RequiredEXPForNextLevel(targetLevel)
	if progressEXP >= requiredEXP || progressEXP > int64(^uint64(0)>>1)-levelStartEXP {
		return domainExperience.LevelFixtureResult{}, domainExperience.ErrInvalidLevel
	}
	totalEXP := levelStartEXP + progressEXP
	if err := s.repository.ApplyLevelFixture(ctx, fixtureRunID, userID, targetLevel, totalEXP); err != nil {
		return domainExperience.LevelFixtureResult{}, err
	}
	return domainExperience.LevelFixtureResult{
		FixtureRunID: fixtureRunID,
		Level: targetLevel,
		TotalEXP: totalEXP,
		ProgressEXP: progressEXP,
		RequiredEXP: requiredEXP,
		NextLevelTotalEXP: levelStartEXP + requiredEXP,
	}, nil
}

func (s *Service) CleanupFixtureRun(ctx context.Context, fixtureRunID, creatorUserID string) error {
	if strings.TrimSpace(fixtureRunID) == "" {
		return domainExperience.ErrFixtureRunNotFound
	}
	return s.repository.CleanupFixtureRun(ctx, fixtureRunID, creatorUserID)
}
