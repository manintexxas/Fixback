package domain

import "time"

type OrganizationStatus string

const (
	OrganizationActive    OrganizationStatus = "ACTIVE"
	OrganizationInactive  OrganizationStatus = "INACTIVE"
	OrganizationSuspended OrganizationStatus = "SUSPENDED"
)

type AccessGrantStatus string

const (
	AccessGrantPending   AccessGrantStatus = "PENDING"
	AccessGrantActive    AccessGrantStatus = "ACTIVE"
	AccessGrantSuspended AccessGrantStatus = "SUSPENDED"
	AccessGrantRevoked   AccessGrantStatus = "REVOKED"
)

type MembershipStatus string

const (
	MembershipInvited   MembershipStatus = "INVITED"
	MembershipActive    MembershipStatus = "ACTIVE"
	MembershipSuspended MembershipStatus = "SUSPENDED"
	MembershipRevoked   MembershipStatus = "REVOKED"
)

type LocationStatus string

const (
	LocationActive   LocationStatus = "ACTIVE"
	LocationInactive LocationStatus = "INACTIVE"
	LocationArchived LocationStatus = "ARCHIVED"
)

type LocationType string

const (
	LocationSite       LocationType = "SITE"
	LocationBuilding   LocationType = "BUILDING"
	LocationFloor      LocationType = "FLOOR"
	LocationZone       LocationType = "ZONE"
	LocationUnit       LocationType = "UNIT"
	LocationAccessArea LocationType = "ACCESS_AREA"
)

type IntegrationStatus string

const (
	IntegrationPending    IntegrationStatus = "PENDING"
	IntegrationActive     IntegrationStatus = "ACTIVE"
	IntegrationSuspended  IntegrationStatus = "SUSPENDED"
	IntegrationTerminated IntegrationStatus = "TERMINATED"
)

type ParticipationStatus string

const (
	ParticipationRequested ParticipationStatus = "REQUESTED"
	ParticipationActive    ParticipationStatus = "ACTIVE"
	ParticipationDeclined  ParticipationStatus = "DECLINED"
	ParticipationSuspended ParticipationStatus = "SUSPENDED"
	ParticipationEnded     ParticipationStatus = "ENDED"
)

type AssignmentStatus string

const (
	AssignmentActive  AssignmentStatus = "ACTIVE"
	AssignmentRevoked AssignmentStatus = "REVOKED"
	AssignmentExpired AssignmentStatus = "EXPIRED"
)

type ScopeMode string

const (
	ScopeSelfOnly           ScopeMode = "SELF_ONLY"
	ScopeSelfAndDescendants ScopeMode = "SELF_AND_DESCENDANTS"
)

type Organization struct {
	ID                   string             `json:"id"`
	ParentOrganizationID *string            `json:"parent_organization_id,omitempty"`
	Name                 string             `json:"name"`
	OrganizationType     string             `json:"organization_type"`
	Status               OrganizationStatus `json:"status"`
	CreatedAt            time.Time          `json:"created_at"`
	UpdatedAt            time.Time          `json:"updated_at"`
}

type OrganizationAccessGrant struct {
	ID                      string            `json:"id"`
	OrganizationID          string            `json:"organization_id"`
	GrantedByOrganizationID *string           `json:"granted_by_organization_id,omitempty"`
	Status                  AccessGrantStatus `json:"status"`
	GrantedAt               *time.Time        `json:"granted_at,omitempty"`
	ExpiresAt               *time.Time        `json:"expires_at,omitempty"`
	RevokedAt               *time.Time        `json:"revoked_at,omitempty"`
	CreatedAt               time.Time         `json:"created_at"`
	UpdatedAt               time.Time         `json:"updated_at"`
}

type OrganizationMembership struct {
	ID              string           `json:"id"`
	OrganizationID  string           `json:"organization_id"`
	UserID          string           `json:"user_id"`
	RoleCode        string           `json:"role_code"`
	Status          MembershipStatus `json:"status"`
	InvitedByUserID *string          `json:"invited_by_user_id,omitempty"`
	JoinedAt        *time.Time       `json:"joined_at,omitempty"`
	CreatedAt       time.Time        `json:"created_at"`
	UpdatedAt       time.Time        `json:"updated_at"`
}

type Coordinate struct {
	Latitude  float64 `json:"latitude"`
	Longitude float64 `json:"longitude"`
}

type Location struct {
	ID               string         `json:"id"`
	ParentLocationID *string        `json:"parent_location_id,omitempty"`
	LocationType     LocationType   `json:"location_type"`
	Name             string         `json:"name"`
	Code             *string        `json:"code,omitempty"`
	Status           LocationStatus `json:"status"`
	AddressText      *string        `json:"address_text,omitempty"`
	Center           *Coordinate    `json:"center,omitempty"`
	CreatedAt        time.Time      `json:"created_at"`
	UpdatedAt        time.Time      `json:"updated_at"`
}

type Integration struct {
	ID                 string            `json:"id"`
	BuildingLocationID string            `json:"building_location_id"`
	OrganizationID     string            `json:"organization_id"`
	Status             IntegrationStatus `json:"status"`
	ActivatedAt        *time.Time        `json:"activated_at,omitempty"`
	TerminatedAt       *time.Time        `json:"terminated_at,omitempty"`
	CreatedAt          time.Time         `json:"created_at"`
	UpdatedAt          time.Time         `json:"updated_at"`
}

type Participation struct {
	ID             string              `json:"id"`
	IntegrationID  string              `json:"integration_id"`
	LocationID     string              `json:"location_id"`
	OrganizationID string              `json:"organization_id"`
	Status         ParticipationStatus `json:"status"`
	DecidedAt      *time.Time          `json:"decided_at,omitempty"`
	StartsAt       *time.Time          `json:"starts_at,omitempty"`
	EndsAt         *time.Time          `json:"ends_at,omitempty"`
	CreatedAt      time.Time           `json:"created_at"`
	UpdatedAt      time.Time           `json:"updated_at"`
}

type LocationAssignment struct {
	ID                       string           `json:"id"`
	OrganizationMembershipID string           `json:"organization_membership_id"`
	LocationID               string           `json:"location_id"`
	RoleCode                 string           `json:"role_code"`
	ScopeMode                ScopeMode        `json:"scope_mode"`
	Status                   AssignmentStatus `json:"status"`
	AssignedByMembershipID   *string          `json:"assigned_by_membership_id,omitempty"`
	StartsAt                 time.Time        `json:"starts_at"`
	EndsAt                   *time.Time       `json:"ends_at,omitempty"`
	CreatedAt                time.Time        `json:"created_at"`
	UpdatedAt                time.Time        `json:"updated_at"`
}

type OrganizationFilter struct {
	ParentID *string
	RootOnly bool
	Status   *OrganizationStatus
}

type LocationFilter struct {
	ParentID *string
	RootOnly bool
	Type     *LocationType
	Status   *LocationStatus
}

type PresenceStatus string

const (
	PresenceUnverified PresenceStatus = "UNVERIFIED"
	PresenceInRange    PresenceStatus = "IN_RANGE"
	PresenceOutOfRange PresenceStatus = "OUT_OF_RANGE"
)

// PresenceGrant represents the server-authoritative presence state
// for one principal at one physical location.

type PresenceGrant struct {
	ID                   string         `json:"id,omitempty"`
	PrincipalID          string         `json:"principal_id"`
	LocationID           string         `json:"location_id"`
	Status               PresenceStatus `json:"status"`
	VerifiedAt           time.Time      `json:"verified_at,omitempty"`
	ExpiresAt            time.Time      `json:"expires_at,omitempty"`
	LastObservationAt    time.Time      `json:"last_observation_at"`
	LastEvaluatedAt      time.Time      `json:"last_evaluated_at"`
	AccuracyBucketMeters float64        `json:"accuracy_bucket_m,omitempty"`
	PolicyVersion        string         `json:"policy_version"`
}

type PresenceTarget struct {
	LocationID  string   `json:"location_id"`
	GeofenceIDs []string `json:"geofence_ids"`
}

type LocationCodeStatus string

const (
	LocationCodeActive  LocationCodeStatus = "ACTIVE"
	LocationCodeRevoked LocationCodeStatus = "REVOKED"
)

type LocationCode struct {
	ID            string             `json:"id"`
	AccessPointID string             `json:"access_point_id"`
	Status        LocationCodeStatus `json:"status"`
	ExpiresAt     *time.Time         `json:"expires_at,omitempty"`
	RevokedAt     *time.Time         `json:"revoked_at,omitempty"`
	CreatedAt     time.Time          `json:"created_at"`
}

type LocationCodeResolution struct {
	CodeID          string       `json:"code_id"`
	AccessPointID   string       `json:"access_point_id"`
	AccessPointName string       `json:"access_point_name"`
	AccessType      string       `json:"access_type"`
	LocationID      string       `json:"location_id"`
	LocationName    string       `json:"location_name"`
	LocationType    LocationType `json:"location_type"`
}
