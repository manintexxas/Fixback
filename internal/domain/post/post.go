package post

import (
	"crypto/sha256"
	"math"
	"encoding/hex"
	"encoding/json"
	"errors"
	"sort"
	"strings"
	"time"
	"unicode/utf8"
)

const MaximumBodyRunes = 4000

var (
	ErrInvalidRequestID       = errors.New("invalid post client request ID")
	ErrInvalidBody            = errors.New("invalid post body")
	ErrBodyTooLong            = errors.New("post body is too long")
	ErrIdempotencyConflict    = errors.New("post request ID was reused with different content")
	ErrDuplicateActiveReport  = errors.New("an identical active report already exists")
	ErrPostNotFound           = errors.New("post not found")
	ErrPostNotPublishable     = errors.New("post is not ready to publish")
	ErrInvalidAnalyzedContent = errors.New("invalid analyzed post content")
	ErrInvalidReportLocation = errors.New("invalid report location")
	ErrInvalidMapBounds = errors.New("invalid map bounds")
)

type DuplicateActiveReportError struct { PostID string }
func (e *DuplicateActiveReportError) Error() string { return ErrDuplicateActiveReport.Error() }
func (e *DuplicateActiveReportError) Unwrap() error { return ErrDuplicateActiveReport }

type Status string
const (
	StatusDraft Status = "DRAFT"
	StatusMediaPending Status = "MEDIA_PENDING"
	StatusProcessing Status = "PROCESSING"
	StatusPublished Status = "PUBLISHED"
	StatusSoftRejected Status = "SOFT_REJECTED"
	StatusRejected Status = "REJECTED"
	StatusArchived Status = "ARCHIVED"
)

type ReportStatus string
const (
	ReportStatusCycle ReportStatus = "CYCLE"
	ReportStatusConfirmed ReportStatus = "CONFIRMED"
	ReportStatusFixed ReportStatus = "FIXED"
	ReportStatusArchived ReportStatus = "ARCHIVED"
)

type PostLocation struct {
	Latitude  float64 `json:"latitude"`
	Longitude float64 `json:"longitude"`
	Label     string  `json:"label,omitempty"`
}

func (location PostLocation) Validate() error {
	if math.IsNaN(location.Latitude) || math.IsInf(location.Latitude, 0) ||
		math.IsNaN(location.Longitude) || math.IsInf(location.Longitude, 0) ||
		location.Latitude < -90 || location.Latitude > 90 ||
		location.Longitude < -180 || location.Longitude > 180 ||
		!utf8.ValidString(location.Label) ||
		utf8.RuneCountInString(strings.TrimSpace(location.Label)) > 160 {
		return ErrInvalidReportLocation
	}
	return nil
}

type MapBounds struct {
	West  float64
	South float64
	East  float64
	North float64
}

func (bounds MapBounds) Validate() error {
	for _, value := range []float64{bounds.West, bounds.South, bounds.East, bounds.North} {
		if math.IsNaN(value) || math.IsInf(value, 0) {
			return ErrInvalidMapBounds
		}
	}
	if bounds.West < -180 || bounds.East > 180 ||
		bounds.South < -90 || bounds.North > 90 ||
		bounds.West >= bounds.East || bounds.South >= bounds.North {
		return ErrInvalidMapBounds
	}
	return nil
}

type MapPost struct {
	ID            string       `json:"id"`
	Username      string       `json:"username"`
	TitleDisplay  string       `json:"title_display"`
	DescDisplay   string       `json:"desc_display"`
	CivicCategory string       `json:"civic_category"`
	ReportStatus  ReportStatus `json:"report_status"`
	PublishedAt   time.Time    `json:"published_at"`
	MediaURL      string       `json:"media_url"`
	Location      PostLocation `json:"location"`
}

type Post struct {
	ID string `json:"id"`
	AuthorID string `json:"-"`
	Body *string `json:"body"`
	TitleDisplay string `json:"title_display,omitempty"`
	DescDisplay string `json:"desc_display,omitempty"`
	CivicCategory string `json:"civic_category,omitempty"`
	Status Status `json:"status"`
	ReportStatus ReportStatus `json:"report_status,omitempty"`
	MediaURL string `json:"media_url,omitempty"`
	CreatedAt time.Time `json:"created_at"`
	UpdatedAt time.Time `json:"updated_at"`
	PublishedAt *time.Time `json:"published_at,omitempty"`
	Location    *PostLocation `json:"location,omitempty"`
}

type FeedPost struct {
	ID string `json:"id"`
	Username string `json:"username"`
	TitleDisplay string `json:"title_display"`
	DescDisplay string `json:"desc_display"`
	CivicCategory string `json:"civic_category"`
	ReportStatus ReportStatus `json:"report_status"`
	PublishedAt time.Time `json:"published_at"`
	MediaURL string `json:"media_url"`
}

type MediaAsset struct {
	PostID string
	StorageKey string
	ContentType string
	ByteSize int64
	SHA256 string
	Width int
	Height int
}

type AnalyzedDraftInput struct {
	AuthorID string
	ClientRequestID string
	Body *string
	TitleDisplay string
	DescDisplay string
	CivicCategory string
	DuplicateSignature string
	Identity DuplicateIdentity
	Media MediaAsset
	Location *PostLocation
}

type DuplicateIdentity struct {
	SanitizedSHA256 string
	CivicCategory string
	ObjectClass string
	ObjectType string
	EventType string
	ObjectCondition string
	Material string
	SceneContext string
	VisualFeatures []string
}

// BuildDuplicateSignature identifies exact repeated sanitized evidence for the
// same structured issue. The author is scoped separately by the repository.
func BuildDuplicateSignature(identity DuplicateIdentity) (string, error) {
	imageHash := strings.ToLower(strings.TrimSpace(identity.SanitizedSHA256))
	if len(imageHash) != 64 { return "", ErrInvalidAnalyzedContent }
	if _, err := hex.DecodeString(imageHash); err != nil { return "", ErrInvalidAnalyzedContent }

	canonical := struct {
		ImageSHA256 string `json:"image_sha256"`
		CivicCategory string `json:"civic_category"`
		ObjectClass string `json:"object_class"`
		ObjectType string `json:"object_type"`
		EventType string `json:"event_type"`
		ObjectCondition string `json:"object_condition"`
		Material string `json:"material"`
		SceneContext string `json:"scene_context"`
		VisualFeatures []string `json:"visual_features"`
	}{
		ImageSHA256: imageHash,
		CivicCategory: normalizeIdentityText(identity.CivicCategory),
		ObjectClass: normalizeIdentityText(identity.ObjectClass),
		ObjectType: normalizeIdentityText(identity.ObjectType),
		EventType: normalizeIdentityText(identity.EventType),
		ObjectCondition: normalizeIdentityText(identity.ObjectCondition),
		Material: normalizeIdentityText(identity.Material),
		SceneContext: normalizeIdentityText(identity.SceneContext),
		VisualFeatures: normalizeIdentityList(identity.VisualFeatures),
	}
	if canonical.CivicCategory == "" || canonical.ObjectClass == "" ||
		canonical.ObjectType == "" || canonical.EventType == "" ||
		canonical.ObjectCondition == "" || canonical.Material == "" ||
		canonical.SceneContext == "" {
		return "", ErrInvalidAnalyzedContent
	}
	encoded, err := json.Marshal(canonical)
	if err != nil { return "", ErrInvalidAnalyzedContent }
	sum := sha256.Sum256(encoded)
	return hex.EncodeToString(sum[:]), nil
}

func normalizeIdentityText(value string) string {
	return strings.Join(strings.Fields(strings.ToUpper(strings.TrimSpace(value))), " ")
}
func normalizeIdentityList(values []string) []string {
	normalized := make([]string, 0, len(values))
	seen := make(map[string]struct{}, len(values))
	for _, value := range values {
		value = normalizeIdentityText(value)
		if value == "" { continue }
		if _, exists := seen[value]; exists { continue }
		seen[value] = struct{}{}
		normalized = append(normalized, value)
	}
	sort.Strings(normalized)
	return normalized
}
func NormalizeBody(raw string) (*string, error) {
	if !utf8.ValidString(raw) { return nil, ErrInvalidBody }
	normalized := strings.TrimSpace(raw)
	if normalized == "" { return nil, nil }
	if utf8.RuneCountInString(normalized) > MaximumBodyRunes { return nil, ErrBodyTooLong }
	return &normalized, nil
}
func NormalizeClientRequestID(raw string) (string, error) {
	value := strings.TrimSpace(raw)
	if len(value) < 8 || len(value) > 128 { return "", ErrInvalidRequestID }
	for _, character := range value {
		if (character >= 'a' && character <= 'z') || (character >= 'A' && character <= 'Z') ||
			(character >= '0' && character <= '9') || character == '-' || character == '_' ||
			character == '.' || character == ':' { continue }
		return "", ErrInvalidRequestID
	}
	return value, nil
}
