package domain

import (
	"context"
	"time"
)

type Repository interface {
	CreateOrganization(context.Context, string, string, *string) (Organization, error)
	GetOrganization(context.Context, string) (Organization, error)
	IsOrganizationWithinHierarchy(context.Context, string, string) (bool, error)
	ListOrganizations(context.Context, OrganizationFilter) ([]Organization, error)
	UpdateOrganizationStatus(context.Context, string, OrganizationStatus) (Organization, error)

	CreateAccessGrant(context.Context, string, *string) (OrganizationAccessGrant, error)
	GetAccessGrant(context.Context, string) (OrganizationAccessGrant, error)
	TransitionAccessGrant(context.Context, string, AccessGrantStatus, AccessGrantStatus) (OrganizationAccessGrant, error)

	CreateMembership(context.Context, string, string, string, *string) (OrganizationMembership, error)
	GetMembership(context.Context, string) (OrganizationMembership, error)
	ListMemberships(context.Context, string) ([]OrganizationMembership, error)
	TransitionMembership(context.Context, string, MembershipStatus, MembershipStatus) (OrganizationMembership, error)

	CreateLocation(context.Context, Location) (Location, error)
	GetLocation(context.Context, string) (Location, error)
	ListLocations(context.Context, LocationFilter) ([]Location, error)
	UpdateLocationStatus(context.Context, string, LocationStatus) (Location, error)

	CreateIntegration(context.Context, string, string) (Integration, error)
	GetIntegration(context.Context, string) (Integration, error)
	GetCurrentIntegrationByBuilding(context.Context, string) (Integration, error)
	TransitionIntegration(context.Context, string, IntegrationStatus, IntegrationStatus) (Integration, error)

	IsParticipationWithinScope(context.Context, string, string, string) (bool, error)
	CreateParticipation(context.Context, string, string, string) (Participation, error)
	GetParticipation(context.Context, string) (Participation, error)
	ListParticipations(context.Context, string) ([]Participation, error)
	TransitionParticipation(context.Context, string, ParticipationStatus, ParticipationStatus) (Participation, error)

	CreateAssignment(context.Context, LocationAssignment) (LocationAssignment, error)
	ListAssignments(context.Context, string) ([]LocationAssignment, error)
	IsMembershipActive(context.Context, string) (bool, error)
}

type AssignmentAuthorizer interface {
	CanAssignLocationRole(
		ctx context.Context,
		actorMembershipID string,
		targetMembershipID string,
		locationID string,
		scope ScopeMode,
	) error
}

type PresenceRepository interface {
	GetPresenceGrant(
		ctx context.Context,
		principalID string,
		locationID string,
	) (PresenceGrant, error)

	SavePresenceGrant(
		ctx context.Context,
		grant PresenceGrant,
	) (PresenceGrant, error)
}

type PresenceTargetRepository interface {
	GetPresenceTargets(
		ctx context.Context,
		locationID string,
		at time.Time,
	) (PresenceTarget, error)
}

type GeofenceEvaluator interface {
	SignedDistance(
		ctx context.Context,
		geofenceID string,
		coordinate Coordinate,
	) (float64, error)
}

type LocationCodeRepository interface {
	CreateLocationCode(
		ctx context.Context,
		accessPointID string,
		tokenHash [32]byte,
		expiresAt *time.Time,
		at time.Time,
	) (LocationCode, error)

	ResolveLocationCode(
		ctx context.Context,
		tokenHash [32]byte,
		at time.Time,
	) (LocationCodeResolution, error)

	RevokeLocationCode(
		ctx context.Context,
		codeID string,
		at time.Time,
	) (LocationCode, error)
}
