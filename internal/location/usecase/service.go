package usecase

import (
	"context"
	"fmt"
	"regexp"
	"strings"
	"time"

	"FB/internal/location/domain"
)

var uuidPattern = regexp.MustCompile(
	`(?i)^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$`,
)

type Service struct {
	repo                 domain.Repository
	assignmentAuthorizer domain.AssignmentAuthorizer
}

func New(
	repo domain.Repository,
	assignmentAuthorizer domain.AssignmentAuthorizer,
) *Service {
	return &Service{
		repo:                 repo,
		assignmentAuthorizer: assignmentAuthorizer,
	}
}

func requireUUID(value, field string) error {
	if !uuidPattern.MatchString(value) {
		return fmt.Errorf("%w: %s must be a valid UUID", domain.ErrInvalid, field)
	}

	return nil
}

func requiredText(value, field string, max int) (string, error) {
	value = strings.TrimSpace(value)

	if value == "" {
		return "", fmt.Errorf("%w: %s is required", domain.ErrInvalid, field)
	}

	if len(value) > max {
		return "", fmt.Errorf("%w: %s exceeds %d characters", domain.ErrInvalid, field, max)
	}

	return value, nil
}

func validOrganizationStatus(status domain.OrganizationStatus) bool {
	switch status {
	case domain.OrganizationActive,
		domain.OrganizationInactive,
		domain.OrganizationSuspended:
		return true
	default:
		return false
	}
}

func validLocationType(locationType domain.LocationType) bool {
	switch locationType {
	case domain.LocationSite,
		domain.LocationBuilding,
		domain.LocationFloor,
		domain.LocationZone,
		domain.LocationUnit,
		domain.LocationAccessArea:
		return true
	default:
		return false
	}
}

// Organizations

func (s *Service) CreateOrganization(
	ctx context.Context,
	name, organizationType string,
	parentID *string,
) (domain.Organization, error) {
	var err error

	if name, err = requiredText(name, "name", 200); err != nil {
		return domain.Organization{}, err
	}

	if organizationType, err = requiredText(organizationType, "organization_type", 80); err != nil {
		return domain.Organization{}, err
	}

	if parentID != nil {
		if err := requireUUID(*parentID, "parent_organization_id"); err != nil {
			return domain.Organization{}, err
		}

		parent, err := s.repo.GetOrganization(ctx, *parentID)
		if err != nil {
			return domain.Organization{}, err
		}

		if parent.Status != domain.OrganizationActive {
			return domain.Organization{}, fmt.Errorf(
				"%w: parent organization is not active",
				domain.ErrConflict,
			)
		}
	}

	return s.repo.CreateOrganization(ctx, name, organizationType, parentID)
}

func (s *Service) GetOrganization(
	ctx context.Context,
	id string,
) (domain.Organization, error) {
	if err := requireUUID(id, "organization_id"); err != nil {
		return domain.Organization{}, err
	}

	return s.repo.GetOrganization(ctx, id)
}

func (s *Service) ListOrganizations(
	ctx context.Context,
	filter domain.OrganizationFilter,
) ([]domain.Organization, error) {
	if filter.ParentID != nil {
		if err := requireUUID(*filter.ParentID, "parent_organization_id"); err != nil {
			return nil, err
		}

		if filter.RootOnly {
			return nil, fmt.Errorf(
				"%w: root_only and parent_organization_id cannot be combined",
				domain.ErrInvalid,
			)
		}
	}

	if filter.Status != nil && !validOrganizationStatus(*filter.Status) {
		return nil, fmt.Errorf("%w: invalid organization status", domain.ErrInvalid)
	}

	return s.repo.ListOrganizations(ctx, filter)
}

func (s *Service) ChangeOrganizationStatus(
	ctx context.Context,
	id string,
	next domain.OrganizationStatus,
) (domain.Organization, error) {
	if err := requireUUID(id, "organization_id"); err != nil {
		return domain.Organization{}, err
	}

	if !validOrganizationStatus(next) {
		return domain.Organization{}, fmt.Errorf("%w: invalid organization status", domain.ErrInvalid)
	}

	current, err := s.repo.GetOrganization(ctx, id)
	if err != nil {
		return domain.Organization{}, err
	}

	if current.Status == next {
		return current, nil
	}

	return s.repo.UpdateOrganizationStatus(ctx, id, next)
}

// Organization access grants

func (s *Service) RequestOrganizationAccess(
	ctx context.Context,
	organizationID string,
	grantedByOrganizationID *string,
) (domain.OrganizationAccessGrant, error) {
	if err := requireUUID(organizationID, "organization_id"); err != nil {
		return domain.OrganizationAccessGrant{}, err
	}

	organization, err := s.repo.GetOrganization(ctx, organizationID)
	if err != nil {
		return domain.OrganizationAccessGrant{}, err
	}

	if organization.Status != domain.OrganizationActive {
		return domain.OrganizationAccessGrant{}, fmt.Errorf(
			"%w: organization is not active",
			domain.ErrConflict,
		)
	}

	if grantedByOrganizationID != nil {
		if err := requireUUID(*grantedByOrganizationID, "granted_by_organization_id"); err != nil {
			return domain.OrganizationAccessGrant{}, err
		}

		grantor, err := s.repo.GetOrganization(ctx, *grantedByOrganizationID)
		if err != nil {
			return domain.OrganizationAccessGrant{}, err
		}

		if grantor.Status != domain.OrganizationActive {
			return domain.OrganizationAccessGrant{}, fmt.Errorf(
				"%w: granting organization is not active",
				domain.ErrConflict,
			)
		}

		valid, err := s.repo.IsOrganizationWithinHierarchy(
			ctx,
			*grantedByOrganizationID,
			organizationID,
		)
		if err != nil {
			return domain.OrganizationAccessGrant{}, err
		}

		if !valid || *grantedByOrganizationID == organizationID {
			return domain.OrganizationAccessGrant{}, fmt.Errorf(
				"%w: only an ancestor organization can grant access to a suborganization",
				domain.ErrForbidden,
			)
		}
	}

	return s.repo.CreateAccessGrant(ctx, organizationID, grantedByOrganizationID)
}

func (s *Service) ChangeOrganizationAccess(
	ctx context.Context,
	id string,
	next domain.AccessGrantStatus,
) (domain.OrganizationAccessGrant, error) {
	if err := requireUUID(id, "access_grant_id"); err != nil {
		return domain.OrganizationAccessGrant{}, err
	}

	current, err := s.repo.GetAccessGrant(ctx, id)
	if err != nil {
		return domain.OrganizationAccessGrant{}, err
	}

	if !allowedAccessGrantTransition(current.Status, next) {
		return domain.OrganizationAccessGrant{}, fmt.Errorf(
			"%w: access grant transition %s -> %s is not allowed",
			domain.ErrConflict,
			current.Status,
			next,
		)
	}

	return s.repo.TransitionAccessGrant(ctx, id, current.Status, next)
}

func allowedAccessGrantTransition(
	from, to domain.AccessGrantStatus,
) bool {
	switch from {
	case domain.AccessGrantPending:
		return to == domain.AccessGrantActive || to == domain.AccessGrantRevoked

	case domain.AccessGrantActive:
		return to == domain.AccessGrantSuspended || to == domain.AccessGrantRevoked

	case domain.AccessGrantSuspended:
		return to == domain.AccessGrantActive || to == domain.AccessGrantRevoked

	default:
		return false
	}
}

// Organization memberships

func (s *Service) InviteOrganizationMember(
	ctx context.Context,
	organizationID, userID, roleCode string,
	invitedByUserID *string,
) (domain.OrganizationMembership, error) {
	if err := requireUUID(organizationID, "organization_id"); err != nil {
		return domain.OrganizationMembership{}, err
	}

	if err := requireUUID(userID, "user_id"); err != nil {
		return domain.OrganizationMembership{}, err
	}

	roleCode, err := requiredText(roleCode, "role_code", 80)
	if err != nil {
		return domain.OrganizationMembership{}, err
	}

	organization, err := s.repo.GetOrganization(ctx, organizationID)
	if err != nil {
		return domain.OrganizationMembership{}, err
	}

	if organization.Status != domain.OrganizationActive {
		return domain.OrganizationMembership{}, fmt.Errorf(
			"%w: organization is not active",
			domain.ErrConflict,
		)
	}

	if invitedByUserID != nil {
		if err := requireUUID(*invitedByUserID, "invited_by_user_id"); err != nil {
			return domain.OrganizationMembership{}, err
		}
	}

	return s.repo.CreateMembership(
		ctx,
		organizationID,
		userID,
		roleCode,
		invitedByUserID,
	)
}

func (s *Service) GetMembership(
	ctx context.Context,
	id string,
) (domain.OrganizationMembership, error) {
	if err := requireUUID(id, "membership_id"); err != nil {
		return domain.OrganizationMembership{}, err
	}

	return s.repo.GetMembership(ctx, id)
}

func (s *Service) ListOrganizationMemberships(
	ctx context.Context,
	organizationID string,
) ([]domain.OrganizationMembership, error) {
	if err := requireUUID(organizationID, "organization_id"); err != nil {
		return nil, err
	}

	return s.repo.ListMemberships(ctx, organizationID)
}

func (s *Service) ChangeMembershipStatus(
	ctx context.Context,
	id string,
	next domain.MembershipStatus,
) (domain.OrganizationMembership, error) {
	if err := requireUUID(id, "membership_id"); err != nil {
		return domain.OrganizationMembership{}, err
	}

	current, err := s.repo.GetMembership(ctx, id)
	if err != nil {
		return domain.OrganizationMembership{}, err
	}

	if !allowedMembershipTransition(current.Status, next) {
		return domain.OrganizationMembership{}, fmt.Errorf(
			"%w: membership transition %s -> %s is not allowed",
			domain.ErrConflict,
			current.Status,
			next,
		)
	}

	return s.repo.TransitionMembership(ctx, id, current.Status, next)
}

func allowedMembershipTransition(
	from, to domain.MembershipStatus,
) bool {
	switch from {
	case domain.MembershipInvited:
		return to == domain.MembershipActive ||
			to == domain.MembershipSuspended ||
			to == domain.MembershipRevoked

	case domain.MembershipActive:
		return to == domain.MembershipSuspended ||
			to == domain.MembershipRevoked

	case domain.MembershipSuspended:
		return to == domain.MembershipActive ||
			to == domain.MembershipRevoked

	default:
		return false
	}
}

// Physical locations

func (s *Service) CreateLocation(
	ctx context.Context,
	item domain.Location,
) (domain.Location, error) {
	var err error

	if !validLocationType(item.LocationType) {
		return domain.Location{}, fmt.Errorf(
			"%w: unsupported location_type",
			domain.ErrInvalid,
		)
	}

	if item.Name, err = requiredText(item.Name, "name", 200); err != nil {
		return domain.Location{}, err
	}

	if item.Code != nil {
		value, err := requiredText(*item.Code, "code", 80)
		if err != nil {
			return domain.Location{}, err
		}
		item.Code = &value
	}

	if item.AddressText != nil {
		value := strings.TrimSpace(*item.AddressText)

		if len(value) > 1000 {
			return domain.Location{}, fmt.Errorf(
				"%w: address_text exceeds 1000 characters",
				domain.ErrInvalid,
			)
		}

		item.AddressText = &value
	}

	if item.ParentLocationID != nil {
		if err := requireUUID(*item.ParentLocationID, "parent_location_id"); err != nil {
			return domain.Location{}, err
		}

		parent, err := s.repo.GetLocation(ctx, *item.ParentLocationID)
		if err != nil {
			return domain.Location{}, err
		}

		if parent.Status != domain.LocationActive {
			return domain.Location{}, fmt.Errorf(
				"%w: parent location is not active",
				domain.ErrConflict,
			)
		}
	}

	if item.Center != nil {
		if item.Center.Latitude < -90 ||
			item.Center.Latitude > 90 ||
			item.Center.Longitude < -180 ||
			item.Center.Longitude > 180 {
			return domain.Location{}, fmt.Errorf(
				"%w: coordinate is outside valid latitude/longitude range",
				domain.ErrInvalid,
			)
		}
	}

	return s.repo.CreateLocation(ctx, item)
}

func (s *Service) GetLocation(
	ctx context.Context,
	id string,
) (domain.Location, error) {
	if err := requireUUID(id, "location_id"); err != nil {
		return domain.Location{}, err
	}

	return s.repo.GetLocation(ctx, id)
}

func (s *Service) ListLocations(
	ctx context.Context,
	filter domain.LocationFilter,
) ([]domain.Location, error) {
	if filter.ParentID != nil {
		if err := requireUUID(*filter.ParentID, "parent_location_id"); err != nil {
			return nil, err
		}

		if filter.RootOnly {
			return nil, fmt.Errorf(
				"%w: root_only and parent_location_id cannot be combined",
				domain.ErrInvalid,
			)
		}
	}

	if filter.Type != nil && !validLocationType(*filter.Type) {
		return nil, fmt.Errorf("%w: unsupported location_type", domain.ErrInvalid)
	}

	if filter.Status != nil {
		switch *filter.Status {
		case domain.LocationActive,
			domain.LocationInactive,
			domain.LocationArchived:
		default:
			return nil, fmt.Errorf("%w: invalid location status", domain.ErrInvalid)
		}
	}

	return s.repo.ListLocations(ctx, filter)
}

func (s *Service) ChangeLocationStatus(
	ctx context.Context,
	id string,
	next domain.LocationStatus,
) (domain.Location, error) {
	if err := requireUUID(id, "location_id"); err != nil {
		return domain.Location{}, err
	}

	switch next {
	case domain.LocationActive,
		domain.LocationInactive,
		domain.LocationArchived:
	default:
		return domain.Location{}, fmt.Errorf("%w: invalid location status", domain.ErrInvalid)
	}

	current, err := s.repo.GetLocation(ctx, id)
	if err != nil {
		return domain.Location{}, err
	}

	if current.Status == domain.LocationArchived && next != domain.LocationArchived {
		return domain.Location{}, fmt.Errorf(
			"%w: archived locations cannot be reactivated in V1",
			domain.ErrConflict,
		)
	}

	if current.Status == next {
		return current, nil
	}

	return s.repo.UpdateLocationStatus(ctx, id, next)
}

// Building integrations

func (s *Service) CreateIntegration(
	ctx context.Context,
	buildingLocationID, organizationID string,
) (domain.Integration, error) {
	if err := requireUUID(buildingLocationID, "building_location_id"); err != nil {
		return domain.Integration{}, err
	}

	if err := requireUUID(organizationID, "organization_id"); err != nil {
		return domain.Integration{}, err
	}

	building, err := s.repo.GetLocation(ctx, buildingLocationID)
	if err != nil {
		return domain.Integration{}, err
	}

	if building.LocationType != domain.LocationBuilding {
		return domain.Integration{}, fmt.Errorf(
			"%w: integration must be attached to a BUILDING location",
			domain.ErrInvalid,
		)
	}

	if building.Status != domain.LocationActive {
		return domain.Integration{}, fmt.Errorf(
			"%w: building location is not active",
			domain.ErrConflict,
		)
	}

	organization, err := s.repo.GetOrganization(ctx, organizationID)
	if err != nil {
		return domain.Integration{}, err
	}

	if organization.Status != domain.OrganizationActive {
		return domain.Integration{}, fmt.Errorf(
			"%w: organization is not active",
			domain.ErrConflict,
		)
	}

	return s.repo.CreateIntegration(ctx, buildingLocationID, organizationID)
}

func (s *Service) GetIntegration(
	ctx context.Context,
	id string,
) (domain.Integration, error) {
	if err := requireUUID(id, "integration_id"); err != nil {
		return domain.Integration{}, err
	}

	return s.repo.GetIntegration(ctx, id)
}

func (s *Service) GetCurrentIntegrationByBuilding(
	ctx context.Context,
	buildingLocationID string,
) (domain.Integration, error) {
	if err := requireUUID(buildingLocationID, "building_location_id"); err != nil {
		return domain.Integration{}, err
	}

	return s.repo.GetCurrentIntegrationByBuilding(ctx, buildingLocationID)
}

func (s *Service) ChangeIntegrationStatus(
	ctx context.Context,
	id string,
	next domain.IntegrationStatus,
) (domain.Integration, error) {
	if err := requireUUID(id, "integration_id"); err != nil {
		return domain.Integration{}, err
	}

	current, err := s.repo.GetIntegration(ctx, id)
	if err != nil {
		return domain.Integration{}, err
	}

	if !allowedIntegrationTransition(current.Status, next) {
		return domain.Integration{}, fmt.Errorf(
			"%w: integration transition %s -> %s is not allowed",
			domain.ErrConflict,
			current.Status,
			next,
		)
	}

	return s.repo.TransitionIntegration(ctx, id, current.Status, next)
}

func allowedIntegrationTransition(
	from, to domain.IntegrationStatus,
) bool {
	switch from {
	case domain.IntegrationPending:
		return to == domain.IntegrationActive ||
			to == domain.IntegrationTerminated

	case domain.IntegrationActive:
		return to == domain.IntegrationSuspended ||
			to == domain.IntegrationTerminated

	case domain.IntegrationSuspended:
		return to == domain.IntegrationActive ||
			to == domain.IntegrationTerminated

	default:
		return false
	}
}

// Location participation

func (s *Service) RequestParticipation(
	ctx context.Context,
	integrationID, locationID, organizationID string,
) (domain.Participation, error) {
	if err := requireUUID(integrationID, "integration_id"); err != nil {
		return domain.Participation{}, err
	}

	if err := requireUUID(locationID, "location_id"); err != nil {
		return domain.Participation{}, err
	}

	if err := requireUUID(organizationID, "organization_id"); err != nil {
		return domain.Participation{}, err
	}

	location, err := s.repo.GetLocation(ctx, locationID)
	if err != nil {
		return domain.Participation{}, err
	}

	if location.Status != domain.LocationActive {
		return domain.Participation{}, fmt.Errorf(
			"%w: location is not active",
			domain.ErrConflict,
		)
	}

	organization, err := s.repo.GetOrganization(ctx, organizationID)
	if err != nil {
		return domain.Participation{}, err
	}

	if organization.Status != domain.OrganizationActive {
		return domain.Participation{}, fmt.Errorf(
			"%w: organization is not active",
			domain.ErrConflict,
		)
	}

	valid, err := s.repo.IsParticipationWithinScope(
		ctx,
		integrationID,
		locationID,
		organizationID,
	)
	if err != nil {
		return domain.Participation{}, err
	}

	if !valid {
		return domain.Participation{}, fmt.Errorf(
			"%w: location must be inside the integrated building and organization must be the integration organization or its descendant",
			domain.ErrForbidden,
		)
	}

	return s.repo.CreateParticipation(
		ctx,
		integrationID,
		locationID,
		organizationID,
	)
}

func (s *Service) GetParticipation(
	ctx context.Context,
	id string,
) (domain.Participation, error) {
	if err := requireUUID(id, "participation_id"); err != nil {
		return domain.Participation{}, err
	}

	return s.repo.GetParticipation(ctx, id)
}

func (s *Service) ListParticipations(
	ctx context.Context,
	integrationID string,
) ([]domain.Participation, error) {
	if err := requireUUID(integrationID, "integration_id"); err != nil {
		return nil, err
	}

	return s.repo.ListParticipations(ctx, integrationID)
}

func (s *Service) ChangeParticipationStatus(
	ctx context.Context,
	id string,
	next domain.ParticipationStatus,
) (domain.Participation, error) {
	if err := requireUUID(id, "participation_id"); err != nil {
		return domain.Participation{}, err
	}

	current, err := s.repo.GetParticipation(ctx, id)
	if err != nil {
		return domain.Participation{}, err
	}

	if !allowedParticipationTransition(current.Status, next) {
		return domain.Participation{}, fmt.Errorf(
			"%w: participation transition %s -> %s is not allowed",
			domain.ErrConflict,
			current.Status,
			next,
		)
	}

	return s.repo.TransitionParticipation(ctx, id, current.Status, next)
}

func allowedParticipationTransition(
	from, to domain.ParticipationStatus,
) bool {
	switch from {
	case domain.ParticipationRequested:
		return to == domain.ParticipationActive ||
			to == domain.ParticipationDeclined ||
			to == domain.ParticipationEnded

	case domain.ParticipationActive:
		return to == domain.ParticipationSuspended ||
			to == domain.ParticipationEnded

	case domain.ParticipationSuspended:
		return to == domain.ParticipationActive ||
			to == domain.ParticipationEnded

	default:
		return false
	}
}

// Location assignments

func (s *Service) AssignMemberToLocation(
	ctx context.Context,
	actorMembershipID string,
	item domain.LocationAssignment,
) (domain.LocationAssignment, error) {
	if err := requireUUID(actorMembershipID, "actor_membership_id"); err != nil {
		return domain.LocationAssignment{}, err
	}

	if err := requireUUID(item.OrganizationMembershipID, "organization_membership_id"); err != nil {
		return domain.LocationAssignment{}, err
	}

	if err := requireUUID(item.LocationID, "location_id"); err != nil {
		return domain.LocationAssignment{}, err
	}

	roleCode, err := requiredText(item.RoleCode, "role_code", 80)
	if err != nil {
		return domain.LocationAssignment{}, err
	}

	item.RoleCode = roleCode

	if item.ScopeMode != domain.ScopeSelfOnly &&
		item.ScopeMode != domain.ScopeSelfAndDescendants {
		return domain.LocationAssignment{}, fmt.Errorf(
			"%w: invalid scope_mode",
			domain.ErrInvalid,
		)
	}

	active, err := s.repo.IsMembershipActive(ctx, item.OrganizationMembershipID)
	if err != nil {
		return domain.LocationAssignment{}, err
	}

	if !active {
		return domain.LocationAssignment{}, fmt.Errorf(
			"%w: target organization membership is not active",
			domain.ErrConflict,
		)
	}

	if s.assignmentAuthorizer == nil {
		return domain.LocationAssignment{}, fmt.Errorf(
			"%w: assignment authorization policy is not configured",
			domain.ErrForbidden,
		)
	}

	if err := s.assignmentAuthorizer.CanAssignLocationRole(
		ctx,
		actorMembershipID,
		item.OrganizationMembershipID,
		item.LocationID,
		item.ScopeMode,
	); err != nil {
		return domain.LocationAssignment{}, err
	}

	if item.StartsAt.IsZero() {
		item.StartsAt = time.Now().UTC()
	}

	item.AssignedByMembershipID = &actorMembershipID

	return s.repo.CreateAssignment(ctx, item)
}

func (s *Service) ListLocationAssignments(
	ctx context.Context,
	locationID string,
) ([]domain.LocationAssignment, error) {
	if err := requireUUID(locationID, "location_id"); err != nil {
		return nil, err
	}

	return s.repo.ListAssignments(ctx, locationID)
}
