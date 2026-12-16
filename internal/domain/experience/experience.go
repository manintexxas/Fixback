package experience

import (
	"errors"
	"math"
	"time"
)

type ActivityType string

const MaximumLevel int64 = 100

const (
	ActivityPhotoPost     ActivityType = "PHOTO_POST"
	ActivityConnectPoint  ActivityType = "CONNECT_POINT"
	ActivityMapContributor ActivityType = "MAP_CONTRIBUTOR"
)

type RewardStatus string

const (
	RewardStatusGranted       RewardStatus = "GRANTED"
	RewardStatusDailyCap      RewardStatus = "DAILY_CAP_REACHED"
	RewardStatusNotEligible   RewardStatus = "NOT_ELIGIBLE"
)

type Policy struct {
	RewardExp int64
	DailyCap  int
}

var (
	ErrUnsupportedActivity = errors.New("activity does not produce EXP")
	ErrInvalidActivity     = errors.New("invalid experience activity")
	ErrInvalidRecipient    = errors.New("invalid experience recipient")
	ErrReportNotComplete   = errors.New("report contributor validation is not complete")
	ErrUserNotFound        = errors.New("active experience account not found")
	ErrTotalExpOverflow    = errors.New("total experience exceeds supported range")
	ErrFixtureRunNotFound  = errors.New("experience fixture run not found")
	ErrFixtureScenarioMismatch = errors.New("experience fixture scenario does not match activity")
	ErrInvalidLevel = errors.New("invalid experience level")
)

func PolicyFor(activity ActivityType) (Policy, error) {
	switch activity {
	case ActivityPhotoPost:
		return Policy{RewardExp: 5, DailyCap: 2}, nil
	case ActivityConnectPoint:
		return Policy{RewardExp: 2, DailyCap: 3}, nil
	case ActivityMapContributor:
		return Policy{RewardExp: 8, DailyCap: 1}, nil
	default:
		return Policy{}, ErrUnsupportedActivity
	}
}

// LevelForTotalEXP uses cumulative thresholds:
// Level 1 -> 2 costs 10 EXP, Level 2 -> 3 costs 20 EXP, and so on.
func LevelForTotalEXP(totalEXP int64) int64 {
	if totalEXP <= 0 {
		return 1
	}

	low := int64(1)
	high := int64(2_000_000_000)

	for low < high {
		mid := low + (high-low+1)/2
		required, ok := totalEXPRequiredForLevel(mid)
		if ok && required <= totalEXP {
			low = mid
		} else {
			high = mid - 1
		}
	}

	return low
}

func totalEXPRequiredForLevel(level int64) (int64, bool) {
	if level <= 1 {
		return 0, true
	}

	previous := level - 1
	if previous > math.MaxInt64/5/level {
		return 0, false
	}

	return 5 * previous * level, true
}

func TotalEXPRequiredForLevel(level int64) (int64, bool) {
	return totalEXPRequiredForLevel(level)
}

func SnapshotForTotalEXP(totalEXP int64) Snapshot {
	if totalEXP < 0 { totalEXP = 0 }
	level := LevelForTotalEXP(totalEXP)
	levelStart, ok := totalEXPRequiredForLevel(level)
	if !ok { levelStart = totalEXP }
	required := RequiredEXPForNextLevel(level)
	if required > math.MaxInt64-levelStart { required = math.MaxInt64-levelStart }
	return Snapshot{
		Level: level,
		TotalEXP: totalEXP,
		ProgressEXP: totalEXP-levelStart,
		RequiredEXP: required,
		NextLevelTotalEXP: levelStart+required,
	}
}

func RequiredEXPForNextLevel(level int64) int64 {
	if level < 1 {
		level = 1
	}
	if level > math.MaxInt64/10 {
		return math.MaxInt64
	}
	return level * 10
}

type RewardResult struct {
	RewardID    string       `json:"reward_id"`
	UserID      string       `json:"user_id"`
	Activity    ActivityType `json:"activity_type"`
	RewardEXP   int64        `json:"reward_exp"`
	Status      RewardStatus `json:"status"`
	LevelBefore int64        `json:"level_before"`
	LevelAfter  int64        `json:"level_after"`
	CreatedAt   time.Time    `json:"created_at"`
	Duplicate   bool         `json:"duplicate"`
}

type RecentReward struct {
	Activity  ActivityType `json:"activity_type"`
	RewardEXP int64        `json:"reward_exp"`
	CreatedAt time.Time    `json:"created_at"`
}

type Snapshot struct {
	Level             int64         `json:"level"`
	TotalEXP          int64         `json:"total_exp"`
	ProgressEXP       int64         `json:"progress_exp"`
	RequiredEXP       int64         `json:"required_exp"`
	NextLevelTotalEXP int64         `json:"next_level_total_exp"`
	RecentReward      *RecentReward `json:"recent_reward"`
}

type LevelFixtureResult struct {
	FixtureRunID string `json:"fixture_run_id"`
	Level int64 `json:"level"`
	TotalEXP int64 `json:"total_exp"`
	ProgressEXP int64 `json:"progress_exp"`
	RequiredEXP int64 `json:"required_exp"`
	NextLevelTotalEXP int64 `json:"next_level_total_exp"`
}

type Notification struct {
	ID        string       `json:"id"`
	Activity  ActivityType `json:"activity_type"`
	RewardEXP int64        `json:"reward_exp"`
	CreatedAt time.Time    `json:"created_at"`
	ReadAt    *time.Time   `json:"read_at"`
}
