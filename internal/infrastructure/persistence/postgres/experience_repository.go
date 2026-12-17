package postgres

import (
	"context"
	"errors"
	"fmt"
	"sort"
	"time"

	appExperience "FB/internal/application/experience"
	domainNotification "FB/internal/domain/notification"
	domainExperience "FB/internal/domain/experience"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

type ExperienceRepository struct {
	pool *pgxpool.Pool
}

var _ appExperience.Repository = (*ExperienceRepository)(nil)

func NewExperienceRepository(pool *pgxpool.Pool) *ExperienceRepository {
	return &ExperienceRepository{pool: pool}
}

func (r *ExperienceRepository) GrantBatch(
	ctx context.Context,
	activity domainExperience.ActivityType,
	sourceKey string,
	recipientIDs []string,
	policy domainExperience.Policy,
	earningDay time.Time,
	fixtureRunID string,
	fixtureOwnerID string,
) ([]domainExperience.RewardResult, error) {
	if r == nil || r.pool == nil {
		return nil, errors.New("experience repository database pool is nil")
	}
	if len(recipientIDs) == 0 || sourceKey == "" || policy.RewardExp <= 0 || policy.DailyCap <= 0 {
		return nil, domainExperience.ErrInvalidActivity
	}

	recipients := append([]string(nil), recipientIDs...)
	sort.Strings(recipients)
	for i := range recipients {
		if recipients[i] == "" || (i > 0 && recipients[i] == recipients[i-1]) {
			return nil, domainExperience.ErrInvalidRecipient
		}
	}

	tx, err := r.pool.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return nil, fmt.Errorf("begin EXP reward transaction: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()

	var fixtureArg any
	if fixtureRunID != "" {
		if fixtureOwnerID == "" {
			return nil, domainExperience.ErrFixtureRunNotFound
		}
		fixtureArg = fixtureRunID
		var fixtureScenario string
		err = tx.QueryRow(ctx, `
SELECT scenario
FROM public.user_experience_fixture_runs
WHERE id = $1::uuid
  AND created_by_user_id = $2::uuid
FOR KEY SHARE
`, fixtureRunID, fixtureOwnerID).Scan(&fixtureScenario)
		if errors.Is(err, pgx.ErrNoRows) {
			return nil, domainExperience.ErrFixtureRunNotFound
		}
		if err != nil {
			return nil, fmt.Errorf("verify EXP fixture ownership: %w", err)
		}
		if fixtureScenario != string(activity) {
			return nil, domainExperience.ErrFixtureScenarioMismatch
		}
	} else if fixtureOwnerID != "" {
		return nil, domainExperience.ErrFixtureRunNotFound
	}

	// Lock every recipient in stable UUID order. This serializes reward
	// transactions per account and prevents concurrent requests overshooting
	// the daily cap.
	rows, err := tx.Query(ctx, `
SELECT id::text
FROM public.users
WHERE id = ANY($1::uuid[])
  AND status = 'ACTIVE'
  AND deleted_at IS NULL
ORDER BY id
FOR UPDATE
`, recipients)
	if err != nil {
		return nil, fmt.Errorf("lock EXP reward recipients: %w", err)
	}
	found := make([]string, 0, len(recipients))
	for rows.Next() {
		var id string
		if err := rows.Scan(&id); err != nil {
			rows.Close()
			return nil, fmt.Errorf("scan EXP reward recipient: %w", err)
		}
		found = append(found, id)
	}
	rowsErr := rows.Err()
	rows.Close()
	if rowsErr != nil {
		return nil, fmt.Errorf("iterate EXP reward recipients: %w", rowsErr)
	}
	if len(found) != len(recipients) {
		return nil, domainExperience.ErrUserNotFound
	}

	results := make([]domainExperience.RewardResult, 0, len(recipients))
	for _, userID := range recipients {
		var existing domainExperience.RewardResult
		err := tx.QueryRow(ctx, `
SELECT id::text, user_id::text, activity_type, reward_exp,
       reward_status, level_before, level_after, created_at
FROM public.user_experience_rewards
WHERE user_id = $1::uuid
  AND activity_type = $2
  AND source_key = $3
`, userID, string(activity), sourceKey).Scan(
			&existing.RewardID,
			&existing.UserID,
			&existing.Activity,
			&existing.RewardEXP,
			&existing.Status,
			&existing.LevelBefore,
			&existing.LevelAfter,
			&existing.CreatedAt,
		)
		if err == nil {
			existing.Duplicate = true
			results = append(results, existing)
			continue
		}
		if !errors.Is(err, pgx.ErrNoRows) {
			return nil, fmt.Errorf("check EXP reward idempotency: %w", err)
		}

		var grantedToday int
		if err := tx.QueryRow(ctx, `
SELECT COUNT(*)
FROM public.user_experience_rewards
WHERE user_id = $1::uuid
  AND activity_type = $2
  AND earned_on = $3::date
  AND reward_status = 'GRANTED'
`, userID, string(activity), earningDay).Scan(&grantedToday); err != nil {
			return nil, fmt.Errorf("count daily EXP rewards: %w", err)
		}

		var totalEXP int64
		if err := tx.QueryRow(ctx, `
SELECT COALESCE(SUM(reward_exp), 0)
FROM public.user_experience_rewards
WHERE user_id = $1::uuid
  AND reward_status = 'GRANTED'
`, userID).Scan(&totalEXP); err != nil {
			return nil, fmt.Errorf("read total EXP before reward: %w", err)
		}

		if totalEXP > int64(^uint64(0)>>1)-policy.RewardExp {
			return nil, domainExperience.ErrTotalExpOverflow
		}
		levelBefore := domainExperience.LevelForTotalEXP(totalEXP)
		status := domainExperience.RewardStatusGranted
		rewardEXP := policy.RewardExp
		levelAfter := domainExperience.LevelForTotalEXP(totalEXP + rewardEXP)
		if grantedToday >= policy.DailyCap {
			status = domainExperience.RewardStatusDailyCap
			rewardEXP = 0
			levelAfter = levelBefore
		}

		var result domainExperience.RewardResult
		err = tx.QueryRow(ctx, `
INSERT INTO public.user_experience_rewards (
    user_id, activity_type, source_key, reward_exp, reward_status,
    earned_on, level_before, level_after, fixture_run_id
)
VALUES ($1::uuid, $2, $3, $4, $5, $6::date, $7, $8, $9::uuid)
RETURNING id::text, created_at
`, userID, string(activity), sourceKey, rewardEXP, string(status),
			earningDay.Format("2006-01-02"), levelBefore, levelAfter, fixtureArg).Scan(
			&result.RewardID,
			&result.CreatedAt,
		)
		if err != nil {
			return nil, fmt.Errorf("insert EXP reward ledger entry: %w", err)
		}

		result.UserID = userID
		result.Activity = activity
		result.RewardEXP = rewardEXP
		result.Status = status
		result.LevelBefore = levelBefore
		result.LevelAfter = levelAfter

		if status == domainExperience.RewardStatusGranted {
			if _, err := tx.Exec(ctx, `
INSERT INTO public.user_experience_notifications (user_id, reward_id)
VALUES ($1::uuid, $2::uuid)
`, userID, result.RewardID); err != nil {
				return nil, fmt.Errorf("create EXP system notification: %w", err)
			}
		}
		if status == domainExperience.RewardStatusGranted {
			if err := recordSystemNotification(
				ctx, tx, userID, domainNotification.EventEXPRewarded,
				"exp-reward:"+result.RewardID,
				"REWARD", result.RewardID,
				map[string]any{
					"activity_type": string(activity),
					"reward_exp": rewardEXP,
				},
				fixtureRunID,
			); err != nil {
				return nil, err
			}
		}
		results = append(results, result)
	}

	if err := tx.Commit(ctx); err != nil {
		return nil, fmt.Errorf("commit EXP reward transaction: %w", err)
	}
	return results, nil
}

func (r *ExperienceRepository) FindSnapshot(
	ctx context.Context,
	userID string,
) (domainExperience.Snapshot, error) {
	if r == nil || r.pool == nil {
		return domainExperience.Snapshot{}, errors.New("experience repository database pool is nil")
	}
	var totalEXP int64
	var hasLevelFixture bool
	if err := r.pool.QueryRow(ctx, `
SELECT COALESCE(level_fixture.total_exp_override, earned.total_exp),
       level_fixture.user_id IS NOT NULL
FROM (SELECT $1::uuid AS user_id) AS account
LEFT JOIN public.user_experience_level_fixtures AS level_fixture
       ON level_fixture.user_id = account.user_id
CROSS JOIN LATERAL (
    SELECT COALESCE(SUM(reward_exp), 0) AS total_exp
    FROM public.user_experience_rewards
    WHERE user_id = account.user_id AND reward_status = 'GRANTED'
) AS earned
`, userID).Scan(&totalEXP, &hasLevelFixture); err != nil {
		return domainExperience.Snapshot{}, fmt.Errorf("read account EXP balance: %w", err)
	}
	snapshot := domainExperience.SnapshotForTotalEXP(totalEXP)
	if hasLevelFixture { return snapshot, nil }

	var recent domainExperience.RecentReward
	err := r.pool.QueryRow(ctx, `
SELECT activity_type, reward_exp, created_at
FROM public.user_experience_rewards
WHERE user_id = $1::uuid AND reward_status = 'GRANTED'
ORDER BY created_at DESC, id DESC LIMIT 1
`, userID).Scan(&recent.Activity, &recent.RewardEXP, &recent.CreatedAt)
	if err == nil { snapshot.RecentReward = &recent
	} else if !errors.Is(err, pgx.ErrNoRows) {
		return domainExperience.Snapshot{}, fmt.Errorf("read recent EXP reward: %w", err)
	}
	return snapshot, nil
}

func (r *ExperienceRepository) ListNotifications(
	ctx context.Context,
	userID string,
	limit int,
) ([]domainExperience.Notification, error) {
	if r == nil || r.pool == nil {
		return nil, errors.New("experience repository database pool is nil")
	}
	rows, err := r.pool.Query(ctx, `
SELECT n.id::text, r.activity_type, r.reward_exp, n.created_at, n.read_at
FROM public.user_experience_notifications n
JOIN public.user_experience_rewards r ON r.id = n.reward_id
WHERE n.user_id = $1::uuid
ORDER BY n.created_at DESC, n.id DESC
LIMIT $2
`, userID, limit)
	if err != nil {
		return nil, fmt.Errorf("query EXP notifications: %w", err)
	}
	defer rows.Close()

	notifications := make([]domainExperience.Notification, 0)
	for rows.Next() {
		var notification domainExperience.Notification
		if err := rows.Scan(
			&notification.ID,
			&notification.Activity,
			&notification.RewardEXP,
			&notification.CreatedAt,
			&notification.ReadAt,
		); err != nil {
			return nil, fmt.Errorf("scan EXP notification: %w", err)
		}
		notifications = append(notifications, notification)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate EXP notifications: %w", err)
	}
	return notifications, nil
}

func (r *ExperienceRepository) CreateFixtureRun(
	ctx context.Context,
	creatorUserID string,
	scenario string,
) (string, error) {
	if r == nil || r.pool == nil {
		return "", errors.New("experience repository database pool is nil")
	}
	var id string
	err := r.pool.QueryRow(ctx, `
INSERT INTO public.user_experience_fixture_runs (created_by_user_id, scenario)
SELECT id, $2
FROM public.users
WHERE id = $1::uuid
  AND status = 'ACTIVE'
  AND deleted_at IS NULL
RETURNING id::text
`, creatorUserID, scenario).Scan(&id)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", domainExperience.ErrUserNotFound
	}
	if err != nil {
		return "", fmt.Errorf("create EXP fixture run: %w", err)
	}
	return id, nil
}

func (r *ExperienceRepository) ApplyLevelFixture(
	ctx context.Context, fixtureRunID, userID string, targetLevel, totalEXP int64,
) error {
	if r == nil || r.pool == nil { return errors.New("experience repository database pool is nil") }
	if targetLevel < 1 || targetLevel > domainExperience.MaximumLevel || totalEXP < 0 {
		return domainExperience.ErrInvalidLevel
	}
	tx, err := r.pool.BeginTx(ctx, pgx.TxOptions{})
	if err != nil { return fmt.Errorf("begin Level fixture transaction: %w", err) }
	defer func() { _ = tx.Rollback(ctx) }()

	var scenario string
	err = tx.QueryRow(ctx, `
SELECT scenario FROM public.user_experience_fixture_runs
WHERE id = $1::uuid AND created_by_user_id = $2::uuid
FOR KEY SHARE
`, fixtureRunID, userID).Scan(&scenario)
	if errors.Is(err, pgx.ErrNoRows) { return domainExperience.ErrFixtureRunNotFound }
	if err != nil { return fmt.Errorf("verify Level fixture ownership: %w", err) }
	if scenario != "SET_LEVEL" { return domainExperience.ErrFixtureScenarioMismatch }

	var activeUserID string
	err = tx.QueryRow(ctx, `
SELECT id::text FROM public.users
WHERE id = $1::uuid AND status = 'ACTIVE' AND deleted_at IS NULL
FOR UPDATE
`, userID).Scan(&activeUserID)
	if errors.Is(err, pgx.ErrNoRows) { return domainExperience.ErrUserNotFound }
	if err != nil { return fmt.Errorf("lock Level fixture account: %w", err) }

	_, err = tx.Exec(ctx, `
INSERT INTO public.user_experience_level_fixtures (
    fixture_run_id, user_id, target_level, total_exp_override
) VALUES ($1::uuid, $2::uuid, $3, $4)
ON CONFLICT (user_id) DO UPDATE
SET fixture_run_id = EXCLUDED.fixture_run_id,
    target_level = EXCLUDED.target_level,
    total_exp_override = EXCLUDED.total_exp_override,
    created_at = CURRENT_TIMESTAMP
`, fixtureRunID, userID, targetLevel, totalEXP)
	if err != nil { return fmt.Errorf("apply Level fixture override: %w", err) }
	if err := tx.Commit(ctx); err != nil { return fmt.Errorf("commit Level fixture transaction: %w", err) }
	return nil
}

func (r *ExperienceRepository) CleanupFixtureRun(
	ctx context.Context,
	fixtureRunID string,
	creatorUserID string,
) error {
	if r == nil || r.pool == nil {
		return errors.New("experience repository database pool is nil")
	}
	tag, err := r.pool.Exec(ctx, `
DELETE FROM public.user_experience_fixture_runs
WHERE id = $1::uuid
  AND created_by_user_id = $2::uuid
`, fixtureRunID, creatorUserID)
	if err != nil {
		return fmt.Errorf("delete EXP fixture run: %w", err)
	}
	if tag.RowsAffected() == 0 {
		return domainExperience.ErrFixtureRunNotFound
	}
	return nil
}
