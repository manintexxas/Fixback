package main

import (
	"context"
	"errors"
	"fmt"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"time"

	"FB/internal/domain/identity"
	domainpost "FB/internal/domain/post"
	"FB/internal/infrastructure/persistence/postgres"
	"FB/internal/infrastructure/storage/localmedia"
	"FB/internal/media/secureimage"
	"FB/internal/platform/config"
	"FB/internal/platform/database"
	"FB/internal/platform/sanitizer"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

const uiSeedClientRequestID = "ui-seed-post-001"

type uiSeedProfile struct {
	Username           string
	Email              string
	ProfileLocation    string
	ContributionsCount int64
	ImpactCount        int64
	Post               uiSeedPost
}

type uiSeedPost struct {
	ImageFile       string
	Title           string
	Description     string
	Body            string
	Category        string
	LocationLabel   string
	Latitude        float64
	Longitude       float64
	ObjectClass     string
	ObjectType      string
	EventType       string
	ObjectCondition string
	Material        string
	SceneContext    string
	VisualFeatures  []string
}

type uiSeedEdge struct {
	First  int
	Second int
}

// runUISeed inserts six explicitly labelled UI-test accounts and one
// illustrative Post per account. It bypasses AI analysis but still uses the
// SecureImage adapter, local media store, Post lifecycle repository, and
// normal publish operation.
func runUISeed() error {
	cfg, err := config.Load()
	if err != nil {
		return fmt.Errorf("load configuration: %w", err)
	}
	if cfg.App.Environment != "development" {
		return fmt.Errorf("UI seed is disabled for APP_ENV=%q", cfg.App.Environment)
	}
	if os.Getenv("DEV_SEED_ENABLED") != "true" {
		return errors.New("DEV_SEED_ENABLED must explicitly be set to true")
	}

	plainPassword := os.Getenv("DEV_SEED_PASSWORD")
	if plainPassword == "" {
		return errors.New("DEV_SEED_PASSWORD is required")
	}
	confirmedDatabase := strings.TrimSpace(os.Getenv("DEV_SEED_CONFIRM_DATABASE"))
	if confirmedDatabase == "" {
		return errors.New("DEV_SEED_CONFIRM_DATABASE must exactly match the local database name")
	}
	if err := requireLocalDatabaseURL(cfg.Database.URL); err != nil {
		return err
	}

	passwordValidator, err := sanitizer.NewPasswordValidator()
	if err != nil {
		return fmt.Errorf("initialize password validator: %w", err)
	}
	validPassword, violations, err := passwordValidator.ValidateNewPassword(plainPassword)
	if err != nil {
		return fmt.Errorf("validate development password: %w", err)
	}
	if !validPassword {
		return fmt.Errorf("development password violates password policy: %d violations", violations)
	}

	usernameValidator, err := sanitizer.NewUsernameValidator()
	if err != nil {
		return fmt.Errorf("initialize username validator: %w", err)
	}

	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Minute)
	defer cancel()

	pool, err := database.Open(ctx, cfg.Database)
	if err != nil {
		return fmt.Errorf("open development database: %w", err)
	}
	defer pool.Close()

	var currentDatabase string
	if err := pool.QueryRow(ctx, "SELECT current_database()").Scan(&currentDatabase); err != nil {
		return fmt.Errorf("identify connected database: %w", err)
	}
	if currentDatabase != confirmedDatabase {
		return fmt.Errorf(
			"database confirmation mismatch: connected to %q, DEV_SEED_CONFIRM_DATABASE is %q",
			currentDatabase,
			confirmedDatabase,
		)
	}

	profiles := uiSeedProfiles()
	registrationService, grantService, err := newUISeedRegistrationServices(
		pool,
		cfg.Auth.RegistrationGrantHMACKey,
		usernameValidator,
		passwordValidator,
	)
	if err != nil {
		return fmt.Errorf("initialize UI seed Registration services: %w", err)
	}
	userIDs := make([]string, len(profiles))

	for index, profile := range profiles {
		username := identity.NormalizeUsername(profile.Username)
		valid, usernameViolations, err := usernameValidator.ValidateUsername(username)
		if err != nil {
			return fmt.Errorf("validate UI account %q: %w", profile.Username, err)
		}
		if !valid {
			return fmt.Errorf("UI account %q violates username policy: %d violations", profile.Username, usernameViolations)
		}

		userID, err := ensureUISeedAccount(
			ctx,
			pool,
			profile,
			username,
			plainPassword,
			registrationService,
			grantService,
		)
		if err != nil {
			return fmt.Errorf("ensure UI account %q: %w", username, err)
		}
		userIDs[index] = userID
	}

	storage, err := localmedia.New(cfg.Storage.LocalRoot)
	if err != nil {
		return fmt.Errorf("initialize sanitized media store: %w", err)
	}
	processor := secureimage.NewProcessor()
	postRepository := postgres.NewPostRepository(pool)
	assetDir := strings.TrimSpace(os.Getenv("DEV_SEED_ASSET_DIR"))
	if assetDir == "" {
		assetDir = filepath.Join("cmd", "dev", "ui_seed_assets")
	}

	for index, profile := range profiles {
		if err := ensureUISeedPost(ctx, pool, storage, processor, postRepository, assetDir, userIDs[index], profile.Post); err != nil {
			return fmt.Errorf("seed one Post for %q: %w", profile.Username, err)
		}
	}

	edges := []uiSeedEdge{
		{First: 0, Second: 1},
		{First: 0, Second: 2},
		{First: 0, Second: 3},
		{First: 0, Second: 4},
		{First: 1, Second: 2},
		{First: 1, Second: 3},
		{First: 2, Second: 5},
	}
	connectionCounts, err := ensureUISeedConnections(ctx, pool, userIDs, edges)
	if err != nil {
		return fmt.Errorf("seed UI account connections: %w", err)
	}

	for index, profile := range profiles {
		if err := seedUIProfileStatistics(ctx, pool, userIDs[index], profile, connectionCounts[index]); err != nil {
			return fmt.Errorf("seed Profile statistics for %q: %w", profile.Username, err)
		}
		if err := verifyOneUISeedPost(ctx, pool, userIDs[index]); err != nil {
			return fmt.Errorf("verify Post count for %q: %w", profile.Username, err)
		}
	}

	fmt.Printf("UI seed complete in local development database %q.\n", currentDatabase)
	fmt.Println("Six active accounts were checked; each has exactly one UI-test Post.")
	fmt.Println("New accounts use DEV_SEED_PASSWORD; existing reserved accounts keep their current password.")
	for _, profile := range profiles {
		fmt.Printf("  %-12s %s\n", profile.Username, profile.Email)
	}
	fmt.Println("Photos and map points are illustrative UI-test data, not verified incident evidence.")
	return nil
}

func requireLocalDatabaseURL(raw string) error {
	parsed, err := url.Parse(strings.TrimSpace(raw))
	if err != nil {
		return fmt.Errorf("parse DATABASE_URL for UI seed safety: %w", err)
	}
	host := strings.ToLower(parsed.Hostname())
	switch host {
	case "localhost", "127.0.0.1", "::1":
		return nil
	default:
		return fmt.Errorf("UI seed refuses non-local database host %q", host)
	}
}

func ensureUISeedUser(
	ctx context.Context,
	pool *pgxpool.Pool,
	profile uiSeedProfile,
	username string,
	passwordHash string,
) (string, error) {
	const findByUsername = `
SELECT id::text, COALESCE(email, ''), status
FROM public.users
WHERE username = $1
  AND deleted_at IS NULL
`
	var (
		userID string
		email  string
		status string
	)
	err := pool.QueryRow(ctx, findByUsername, username).Scan(&userID, &email, &status)
	if err == nil {
		if email != profile.Email || status != "ACTIVE" {
			return "", errors.New("existing account is not the expected active UI seed identity")
		}
		// This username and reserved .local email identify only this development
		// seed account, so a rerun may align its password with the supplied value.
		if _, err := pool.Exec(ctx, `
UPDATE public.users
SET password_hash = $3, updated_at = clock_timestamp()
WHERE id = $1::uuid AND username = $2 AND email = $4
  AND status = 'ACTIVE' AND deleted_at IS NULL
`, userID, username, passwordHash, profile.Email); err != nil {
			return "", fmt.Errorf("refresh UI seed password hash: %w", err)
		}
		return userID, nil
	}
	if !errors.Is(err, pgx.ErrNoRows) {
		return "", fmt.Errorf("look up existing username: %w", err)
	}

	const insert = `
INSERT INTO public.users (
    id, username, password_hash, status, email, email_verified_at, profile_location
)
VALUES (
    gen_random_uuid(), $1, $2, 'ACTIVE', $3, clock_timestamp(), $4
)
ON CONFLICT DO NOTHING
RETURNING id::text
`
	if err := pool.QueryRow(ctx, insert, username, passwordHash, profile.Email, profile.ProfileLocation).Scan(&userID); err == nil {
		return userID, nil
	} else if !errors.Is(err, pgx.ErrNoRows) {
		return "", fmt.Errorf("insert UI account: %w", err)
	}

	// A uniqueness conflict may be a simultaneous idempotent seed run. Accept
	// it only when both the canonical username and seed email match exactly.
	err = pool.QueryRow(ctx, findByUsername, username).Scan(&userID, &email, &status)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return "", errors.New("username or email conflicts with a non-seed account")
		}
		return "", fmt.Errorf("resolve concurrent UI account creation: %w", err)
	}
	if email != profile.Email || status != "ACTIVE" {
		return "", errors.New("username conflict does not belong to the expected UI seed account")
	}
	return userID, nil
}

func ensureUISeedPost(
	ctx context.Context,
	pool *pgxpool.Pool,
	storage *localmedia.Store,
	processor *secureimage.Processor,
	repository *postgres.PostRepository,
	assetDir string,
	authorID string,
	spec uiSeedPost,
) error {
	original, err := os.ReadFile(filepath.Join(assetDir, spec.ImageFile))
	if err != nil {
		return fmt.Errorf("read UI seed image %q: %w", spec.ImageFile, err)
	}
	processed, err := processor.Process(ctx, original)
	if err != nil {
		return fmt.Errorf("sanitize UI seed image %q: %w", spec.ImageFile, err)
	}
	fingerprint := processed.Evidence.Fingerprint
	if fingerprint.SanitizedSHA256 == "" ||
		fingerprint.SanitizedSizeBytes < 1 ||
		fingerprint.SanitizedWidth < 1 ||
		fingerprint.SanitizedHeight < 1 {
		return fmt.Errorf("sanitizer returned incomplete media metadata for %q", spec.ImageFile)
	}
	contentType := uiSeedContentType(fingerprint.SanitizedFormat)
	if contentType == "" {
		return fmt.Errorf("unsupported sanitized format %q for %q", fingerprint.SanitizedFormat, spec.ImageFile)
	}

	var (
		existingID     string
		existingStatus string
		existingHash   string
	)
	err = pool.QueryRow(ctx, `
SELECT p.id::text, p.status, COALESCE(m.sha256, '')
FROM public.posts AS p
LEFT JOIN public.post_media AS m ON m.post_id = p.id
WHERE p.author_id = $1::uuid
  AND p.client_request_id = $2
`, authorID, uiSeedClientRequestID).Scan(&existingID, &existingStatus, &existingHash)
	if err == nil {
		if existingHash != fingerprint.SanitizedSHA256 {
			return errors.New("existing idempotent UI Post uses a different sanitized image")
		}
		switch existingStatus {
		case "PUBLISHED":
			return nil
		case "DRAFT":
			_, err := repository.Publish(ctx, authorID, existingID)
			return err
		default:
			return fmt.Errorf("existing UI Post is in unexpected state %q", existingStatus)
		}
	}
	if !errors.Is(err, pgx.ErrNoRows) {
		return fmt.Errorf("check existing UI Post: %w", err)
	}

	// Reserved UI usernames may not be repurposed after they accumulate any
	// other Post. Stop before writing media or a new Post row.
	var existingPostCount int64
	if err := pool.QueryRow(ctx, `
SELECT COUNT(*)
FROM public.posts
WHERE author_id = $1::uuid
`, authorID).Scan(&existingPostCount); err != nil {
		return fmt.Errorf("preflight existing account Posts: %w", err)
	}
	if existingPostCount != 0 {
		return errors.New("reserved UI account already owns Posts outside the UI seed; refusing to add another")
	}

	identity := domainpost.DuplicateIdentity{
		SanitizedSHA256: fingerprint.SanitizedSHA256,
		CivicCategory:   spec.Category,
		ObjectClass:     spec.ObjectClass,
		ObjectType:      spec.ObjectType,
		EventType:       spec.EventType,
		ObjectCondition: spec.ObjectCondition,
		Material:        spec.Material,
		SceneContext:    spec.SceneContext,
		VisualFeatures:  spec.VisualFeatures,
	}
	signature, err := domainpost.BuildDuplicateSignature(identity)
	if err != nil {
		return fmt.Errorf("build duplicate signature: %w", err)
	}
	location := &domainpost.PostLocation{
		Latitude:  spec.Latitude,
		Longitude: spec.Longitude,
		Label:     spec.LocationLabel,
	}
	if err := location.Validate(); err != nil {
		return fmt.Errorf("validate UI test map point: %w", err)
	}

	storageKey, err := storage.Save(ctx, processed.SanitizedBytes, processed.SanitizedExtension)
	if err != nil {
		return fmt.Errorf("save sanitized UI image: %w", err)
	}
	body := spec.Body
	draft, created, err := repository.CreateAnalyzedDraft(ctx, domainpost.AnalyzedDraftInput{
		AuthorID:           authorID,
		ClientRequestID:    uiSeedClientRequestID,
		Body:               &body,
		TitleDisplay:       spec.Title,
		DescDisplay:        spec.Description,
		CivicCategory:      spec.Category,
		DuplicateSignature: signature,
		Identity:           identity,
		Media: domainpost.MediaAsset{
			StorageKey: storageKey,
			ContentType: contentType,
			ByteSize: fingerprint.SanitizedSizeBytes,
			SHA256: fingerprint.SanitizedSHA256,
			Width: fingerprint.SanitizedWidth,
			Height: fingerprint.SanitizedHeight,
		},
		Location: location,
	})
	if err != nil {
		_ = storage.Delete(ctx, storageKey)
		return fmt.Errorf("create UI Post draft: %w", err)
	}
	if !created {
		_ = storage.Delete(ctx, storageKey)
	}
	if draft.Status == domainpost.StatusPublished {
		return nil
	}
	if draft.Status != domainpost.StatusDraft {
		return fmt.Errorf("new UI Post draft has unexpected state %q", draft.Status)
	}
	_, err = repository.Publish(ctx, authorID, draft.ID)
	if err != nil {
		return fmt.Errorf("publish UI Post: %w", err)
	}
	return nil
}

func uiSeedContentType(format string) string {
	switch strings.ToLower(strings.TrimSpace(format)) {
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

func ensureUISeedConnections(
	ctx context.Context,
	pool *pgxpool.Pool,
	userIDs []string,
	edges []uiSeedEdge,
) ([]int64, error) {
	counts := make([]int64, len(userIDs))
	for _, edge := range edges {
		if edge.First < 0 || edge.Second < 0 ||
			edge.First >= len(userIDs) || edge.Second >= len(userIDs) ||
			edge.First == edge.Second {
			return nil, errors.New("invalid UI seed connection edge")
		}
		first, second := userIDs[edge.First], userIDs[edge.Second]
		low, high := first, second
		if high < low {
			low, high = high, low
		}
		_, err := pool.Exec(ctx, `
INSERT INTO public.user_connections AS existing (
    participant_low_id, participant_high_id, requested_by_user_id,
    status, requested_at, accepted_at, updated_at
)
VALUES ($1::uuid, $2::uuid, $1::uuid, 'CONNECTED', clock_timestamp(), clock_timestamp(), clock_timestamp())
ON CONFLICT (participant_low_id, participant_high_id) DO UPDATE
SET status = 'CONNECTED',
    accepted_at = COALESCE(existing.accepted_at, clock_timestamp()),
    updated_at = clock_timestamp()
`, low, high)
		if err != nil {
			return nil, fmt.Errorf("insert connection edge: %w", err)
		}
	}

	// Derive the displayed count from the authoritative relationship table,
	// not from the number of seed statements, so reruns remain exact.
	for index, userID := range userIDs {
		if err := pool.QueryRow(ctx, `
SELECT COUNT(*)
FROM public.user_connections
WHERE status = 'CONNECTED'
  AND (participant_low_id = $1::uuid OR participant_high_id = $1::uuid)
`, userID).Scan(&counts[index]); err != nil {
			return nil, fmt.Errorf("count connected relationships for UI account %d: %w", index, err)
		}
	}
	return counts, nil
}

func seedUIProfileStatistics(
	ctx context.Context,
	pool *pgxpool.Pool,
	userID string,
	profile uiSeedProfile,
	connectionCount int64,
) error {
	tx, err := pool.Begin(ctx)
	if err != nil {
		return fmt.Errorf("begin Profile statistics transaction: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()

	const lifetime = `
INSERT INTO public.user_profile_statistics (
    user_id, posts_count, contributions_count, connections_count, impact_count
)
VALUES ($1::uuid, 1, $2, $3, $4)
ON CONFLICT (user_id) DO UPDATE
SET posts_count = EXCLUDED.posts_count,
    contributions_count = EXCLUDED.contributions_count,
    connections_count = EXCLUDED.connections_count,
    impact_count = EXCLUDED.impact_count,
    updated_at = clock_timestamp()
`
	if _, err := tx.Exec(ctx, lifetime, userID, profile.ContributionsCount, connectionCount, profile.ImpactCount); err != nil {
		return fmt.Errorf("upsert cumulative counters: %w", err)
	}

	const season = `
INSERT INTO public.user_profile_season_statistics (
    user_id, season_start, posts_actual, contributions_actual,
    connections_actual, impact_actual
)
VALUES (
    $1::uuid,
    date_trunc('month', clock_timestamp() AT TIME ZONE 'Asia/Jakarta')::date,
    1, $2, $3, $4
)
ON CONFLICT (user_id, season_start) DO UPDATE
SET posts_actual = EXCLUDED.posts_actual,
    contributions_actual = EXCLUDED.contributions_actual,
    connections_actual = EXCLUDED.connections_actual,
    impact_actual = EXCLUDED.impact_actual,
    updated_at = clock_timestamp()
`
	if _, err := tx.Exec(ctx, season, userID, profile.ContributionsCount, connectionCount, profile.ImpactCount); err != nil {
		return fmt.Errorf("upsert Season counters: %w", err)
	}
	if err := tx.Commit(ctx); err != nil {
		return fmt.Errorf("commit Profile statistics: %w", err)
	}
	return nil
}

func verifyOneUISeedPost(ctx context.Context, pool *pgxpool.Pool, userID string) error {
	var ( total int64; published int64 )
	if err := pool.QueryRow(ctx, `
SELECT COUNT(*), COUNT(*) FILTER (
    WHERE status = 'PUBLISHED' AND client_request_id = $2
)
FROM public.posts
WHERE author_id = $1::uuid
`, userID, uiSeedClientRequestID).Scan(&total, &published); err != nil {
		return fmt.Errorf("count account Posts: %w", err)
	}
	if total != 1 || published != 1 {
		return fmt.Errorf("expected exactly one total Post and one published UI Post; found total=%d published=%d", total, published)
	}
	return nil
}

func uiSeedProfiles() []uiSeedProfile {
	return []uiSeedProfile{
		{
			Username: "ui.maya", Email: "ui.maya@fixback.local", ProfileLocation: "Jakarta Pusat",
			ContributionsCount: 12, ImpactCount: 23,
			Post: uiSeedPost{
				ImageFile: "road_pothole.jpg",
				Title: "UI TEST: Damaged road surface",
				Description: "UI TEST DATA. Illustrative pothole image and map point for feed and Maps testing. This is not a verified incident report.",
				Body: "UI TEST DATA ONLY. The photo and point are illustrative examples for testing FIXBACK. They are not evidence of a real incident.",
				Category: "ROAD_DAMAGE", LocationLabel: "Titik uji peta · Jakarta Selatan",
				Latitude: -6.2146, Longitude: 106.8451,
				ObjectClass: "ROAD", ObjectType: "ROAD_SURFACE", EventType: "SURFACE_DAMAGE",
				ObjectCondition: "DAMAGED", Material: "ASPHALT", SceneContext: "URBAN_ROAD",
				VisualFeatures: []string{"POTHOLE", "BROKEN_SURFACE"},
			},
		},
		{
			Username: "ui.dimas", Email: "ui.dimas@fixback.local", ProfileLocation: "Jakarta Pusat",
			ContributionsCount: 8, ImpactCount: 17,
			Post: uiSeedPost{
				ImageFile: "streetlight.jpg",
				Title: "UI TEST: Public streetlight",
				Description: "UI TEST DATA. Illustrative streetlight image and map point for category and marker testing. This is not a verified outage.",
				Body: "UI TEST DATA ONLY. This image represents the public-lighting category for UI testing, not a verified outage.",
				Category: "PUBLIC_LIGHTING", LocationLabel: "Titik uji peta · Gambir",
				Latitude: -6.1754, Longitude: 106.8272,
				ObjectClass: "PUBLIC_UTILITY", ObjectType: "STREETLIGHT", EventType: "LIGHTING_OUTAGE",
				ObjectCondition: "NOT_WORKING", Material: "METAL", SceneContext: "URBAN_STREET",
				VisualFeatures: []string{"LIGHT_POLE", "LAMP"},
			},
		},
		{
			Username: "ui.alya", Email: "ui.alya@fixback.local", ProfileLocation: "Jakarta Barat",
			ContributionsCount: 5, ImpactCount: 11,
			Post: uiSeedPost{
				ImageFile: "blocked_sidewalk.jpg",
				Title: "UI TEST: Obstructed sidewalk",
				Description: "UI TEST DATA. Illustrative sidewalk obstruction image and map point for pedestrian-access UI testing. This is not a verified field report.",
				Body: "UI TEST DATA ONLY. This image illustrates a sidewalk-access category for UI testing and is not field evidence.",
				Category: "PEDESTRIAN_ACCESS", LocationLabel: "Titik uji peta · Menteng",
				Latitude: -6.1901, Longitude: 106.8229,
				ObjectClass: "PEDESTRIAN_INFRASTRUCTURE", ObjectType: "SIDEWALK", EventType: "PATH_OBSTRUCTION",
				ObjectCondition: "OBSTRUCTED", Material: "CONCRETE", SceneContext: "URBAN_SIDEWALK",
				VisualFeatures: []string{"SIDEWALK", "OBSTRUCTION"},
			},
		},
		{
			Username: "ui.rina", Email: "ui.rina@fixback.local", ProfileLocation: "Jakarta Pusat",
			ContributionsCount: 9, ImpactCount: 19,
			Post: uiSeedPost{
				ImageFile: "broken_pedestrian_path.jpg",
				Title: "UI TEST: Uneven pedestrian path",
				Description: "UI TEST DATA. Illustrative broken walkway image and map point for post-card and Maps testing. This is not a verified incident.",
				Body: "UI TEST DATA ONLY. This image illustrates damaged pedestrian paving for UI testing, not a verified incident.",
				Category: "PEDESTRIAN_ACCESS", LocationLabel: "Titik uji peta · Senen",
				Latitude: -6.1352, Longitude: 106.8133,
				ObjectClass: "PEDESTRIAN_INFRASTRUCTURE", ObjectType: "WALKWAY", EventType: "PAVING_DAMAGE",
				ObjectCondition: "DAMAGED", Material: "PAVING_BLOCK", SceneContext: "URBAN_WALKWAY",
				VisualFeatures: []string{"LOOSE_PAVING", "UNEVEN_SURFACE"},
			},
		},
		{
			Username: "ui.bayu", Email: "ui.bayu@fixback.local", ProfileLocation: "Jakarta Timur",
			ContributionsCount: 3, ImpactCount: 6,
			Post: uiSeedPost{
				ImageFile: "waste_drain.jpg",
				Title: "UI TEST: Drainage and waste",
				Description: "UI TEST DATA. Illustrative drainage image and map point for drainage-category testing. This is not a verified obstruction report.",
				Body: "UI TEST DATA ONLY. This photo and location are illustrative fixtures for UI testing, not verified evidence.",
				Category: "DRAINAGE", LocationLabel: "Titik uji peta · Jakarta Timur",
				Latitude: -6.2251, Longitude: 106.9004,
				ObjectClass: "DRAINAGE_INFRASTRUCTURE", ObjectType: "DRAIN", EventType: "DRAINAGE_OBSTRUCTION",
				ObjectCondition: "OBSTRUCTED", Material: "CONCRETE", SceneContext: "URBAN_DRAINAGE",
				VisualFeatures: []string{"DRAIN", "WASTE"},
			},
		},
		{
			Username: "ui.sarah", Email: "ui.sarah@fixback.local", ProfileLocation: "Jakarta Utara",
			ContributionsCount: 15, ImpactCount: 31,
			Post: uiSeedPost{
				ImageFile: "fallen_tree_branch.jpg",
				Title: "UI TEST: Fallen tree branch",
				Description: "UI TEST DATA. Illustrative fallen-branch image and map point for tree-hazard marker and card testing. This is not a verified hazard report.",
				Body: "UI TEST DATA ONLY. This example illustrates a fallen-tree-branch category and does not describe a confirmed real-world hazard.",
				Category: "TREE_HAZARD", LocationLabel: "Titik uji peta · Jakarta Utara",
				Latitude: -6.1214, Longitude: 106.8753,
				ObjectClass: "PUBLIC_GREENERY", ObjectType: "TREE_BRANCH", EventType: "FALLEN_BRANCH",
				ObjectCondition: "FALLEN", Material: "WOOD", SceneContext: "URBAN_STREET",
				VisualFeatures: []string{"TREE_BRANCH", "ROAD_EDGE"},
			},
		},
	}
}
