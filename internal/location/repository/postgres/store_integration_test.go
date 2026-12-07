package postgres

import (
	"context"
	"errors"
	"os"
	"path/filepath"
	"testing"
	"time"

	"FB/internal/location/domain"

	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/joho/godotenv"
)

// TestStore_PostgreSQLIntegration verifies repository queries against the real
// Location Domain schema. It is opt-in because it writes temporary test rows.
func TestStore_PostgreSQLIntegration(t *testing.T) {
	if os.Getenv("FIXBACK_RUN_DB_TESTS") != "1" {
		t.Skip("set FIXBACK_RUN_DB_TESTS=1 to run PostgreSQL integration tests")
	}

	loadProjectEnv(t)

	dsn := os.Getenv("FIXBACK_TEST_DATABASE_URL")
	if dsn == "" {
		dsn = os.Getenv("DATABASE_URL")
	}
	if dsn == "" {
		t.Fatal("FIXBACK_TEST_DATABASE_URL or DATABASE_URL is required")
	}

	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()

	pool, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatalf("create PostgreSQL pool: %v", err)
	}
	t.Cleanup(pool.Close)

	if err := pool.Ping(ctx); err != nil {
		t.Fatalf("ping PostgreSQL: %v", err)
	}

	var postgis bool
	if err := pool.QueryRow(ctx, `
		SELECT EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'postgis')
	`).Scan(&postgis); err != nil {
		t.Fatalf("check PostGIS: %v", err)
	}
	if !postgis {
		t.Fatal("PostGIS is not enabled in this database")
	}

	var tableCount int
	if err := pool.QueryRow(ctx, `
		SELECT COUNT(*)
		FROM information_schema.tables
		WHERE table_schema = 'public'
		  AND table_name = ANY($1::text[])
	`, []string{
		"organizations", "organization_access_grants", "organization_memberships",
		"locations", "location_integrations", "location_participations",
		"location_assignments", "location_access_points", "location_codes",
		"location_geofences", "location_presence_grants",
	}).Scan(&tableCount); err != nil {
		t.Fatalf("check Location Domain tables: %v", err)
	}
	if tableCount != 11 {
		t.Fatalf("expected 11 Location Domain tables, found %d", tableCount)
	}

	store := New(pool)

	var suffix string
	if err := pool.QueryRow(ctx, `SELECT REPLACE(gen_random_uuid()::text, '-', '')`).Scan(&suffix); err != nil {
		t.Fatalf("generate fixture suffix: %v", err)
	}

	var (
		rootOrgID, childOrgID, unrelatedOrgID string
		siteID, buildingID, floorID, unitID   string
		integrationID, grantID                string
		membershipID, participationID         string
	)

	t.Cleanup(func() {
		cleanupCtx, cleanupCancel := context.WithTimeout(context.Background(), 10*time.Second)
		defer cleanupCancel()

		cleanup := []struct {
			query string
			id    string
		}{
			{`DELETE FROM location_assignments WHERE organization_membership_id = $1::uuid`, membershipID},
			{`DELETE FROM location_participations WHERE id = $1::uuid`, participationID},
			{`DELETE FROM location_integrations WHERE id = $1::uuid`, integrationID},
			{`DELETE FROM organization_memberships WHERE id = $1::uuid`, membershipID},
			{`DELETE FROM organization_access_grants WHERE id = $1::uuid`, grantID},
			{`DELETE FROM locations WHERE id = $1::uuid`, unitID},
			{`DELETE FROM locations WHERE id = $1::uuid`, floorID},
			{`DELETE FROM locations WHERE id = $1::uuid`, buildingID},
			{`DELETE FROM locations WHERE id = $1::uuid`, siteID},
			{`DELETE FROM organizations WHERE id = $1::uuid`, childOrgID},
			{`DELETE FROM organizations WHERE id = $1::uuid`, unrelatedOrgID},
			{`DELETE FROM organizations WHERE id = $1::uuid`, rootOrgID},
		}

		for _, item := range cleanup {
			if item.id == "" {
				continue
			}
			if _, err := pool.Exec(cleanupCtx, item.query, item.id); err != nil {
				t.Errorf("cleanup fixture %s: %v", item.id, err)
			}
		}
	})

	// Organization hierarchy: root -> child, plus an unrelated organization.
	root, err := store.CreateOrganization(ctx, "IT Root "+suffix, "PROPERTY_OPERATOR", nil)
	if err != nil {
		t.Fatalf("create root organization: %v", err)
	}
	rootOrgID = root.ID

	child, err := store.CreateOrganization(ctx, "IT Child "+suffix, "TENANT_OPERATOR", &root.ID)
	if err != nil {
		t.Fatalf("create child organization: %v", err)
	}
	childOrgID = child.ID

	unrelated, err := store.CreateOrganization(ctx, "IT Unrelated "+suffix, "TENANT_OPERATOR", nil)
	if err != nil {
		t.Fatalf("create unrelated organization: %v", err)
	}
	unrelatedOrgID = unrelated.ID

	within, err := store.IsOrganizationWithinHierarchy(ctx, root.ID, child.ID)
	if err != nil || !within {
		t.Fatalf("child hierarchy check: within=%v err=%v", within, err)
	}
	within, err = store.IsOrganizationWithinHierarchy(ctx, root.ID, unrelated.ID)
	if err != nil || within {
		t.Fatalf("unrelated hierarchy check: within=%v err=%v", within, err)
	}

	children, err := store.ListOrganizations(ctx, domain.OrganizationFilter{ParentID: &root.ID})
	if err != nil || len(children) != 1 || children[0].ID != child.ID {
		t.Fatalf("list child organizations: items=%+v err=%v", children, err)
	}

	// Organization access and membership.
	grant, err := store.CreateAccessGrant(ctx, child.ID, &root.ID)
	if err != nil {
		t.Fatalf("create access grant: %v", err)
	}
	grantID = grant.ID

	grant, err = store.TransitionAccessGrant(ctx, grant.ID, domain.AccessGrantPending, domain.AccessGrantActive)
	if err != nil || grant.Status != domain.AccessGrantActive || grant.GrantedAt == nil {
		t.Fatalf("activate access grant: grant=%+v err=%v", grant, err)
	}

	var userID, inviterID string
	if err := pool.QueryRow(ctx, `SELECT gen_random_uuid()::text`).Scan(&userID); err != nil {
		t.Fatalf("generate user ID: %v", err)
	}
	if err := pool.QueryRow(ctx, `SELECT gen_random_uuid()::text`).Scan(&inviterID); err != nil {
		t.Fatalf("generate inviter ID: %v", err)
	}

	membership, err := store.CreateMembership(ctx, child.ID, userID, "LOCATION_MANAGER", &inviterID)
	if err != nil {
		t.Fatalf("create membership: %v", err)
	}
	membershipID = membership.ID

	membership, err = store.TransitionMembership(ctx, membership.ID, domain.MembershipInvited, domain.MembershipActive)
	if err != nil || membership.Status != domain.MembershipActive || membership.JoinedAt == nil {
		t.Fatalf("activate membership: membership=%+v err=%v", membership, err)
	}

	active, err := store.IsMembershipActive(ctx, membership.ID)
	if err != nil || !active {
		t.Fatalf("active membership check: active=%v err=%v", active, err)
	}

	members, err := store.ListMemberships(ctx, child.ID)
	if err != nil || len(members) != 1 || members[0].ID != membership.ID {
		t.Fatalf("list memberships: items=%+v err=%v", members, err)
	}

	// Physical hierarchy: site -> building -> floor -> unit.
	site, err := store.CreateLocation(ctx, domain.Location{
		LocationType: domain.LocationSite,
		Name:         "IT Site " + suffix,
	})
	if err != nil {
		t.Fatalf("create site: %v", err)
	}
	siteID = site.ID

	building, err := store.CreateLocation(ctx, domain.Location{
		ParentLocationID: &site.ID,
		LocationType:     domain.LocationBuilding,
		Name:             "IT Building " + suffix,
		Center:           &domain.Coordinate{Latitude: -6.2001, Longitude: 106.8160},
	})
	if err != nil {
		t.Fatalf("create building: %v", err)
	}
	buildingID = building.ID

	if building.Center == nil {
		t.Fatal("building center coordinate was not returned by PostGIS")
	}

	floor, err := store.CreateLocation(ctx, domain.Location{
		ParentLocationID: &building.ID,
		LocationType:     domain.LocationFloor,
		Name:             "IT Floor " + suffix,
	})
	if err != nil {
		t.Fatalf("create floor: %v", err)
	}
	floorID = floor.ID

	unit, err := store.CreateLocation(ctx, domain.Location{
		ParentLocationID: &floor.ID,
		LocationType:     domain.LocationUnit,
		Name:             "IT Unit " + suffix,
	})
	if err != nil {
		t.Fatalf("create unit: %v", err)
	}
	unitID = unit.ID

	fetchedUnit, err := store.GetLocation(ctx, unit.ID)
	if err != nil || fetchedUnit.ParentLocationID == nil || *fetchedUnit.ParentLocationID != floor.ID {
		t.Fatalf("get unit / verify parent: unit=%+v err=%v", fetchedUnit, err)
	}

	units, err := store.ListLocations(ctx, domain.LocationFilter{ParentID: &floor.ID})
	if err != nil || len(units) != 1 || units[0].ID != unit.ID {
		t.Fatalf("list floor children: items=%+v err=%v", units, err)
	}

	// Activate the building integration.
	integration, err := store.CreateIntegration(ctx, building.ID, root.ID)
	if err != nil {
		t.Fatalf("create building integration: %v", err)
	}
	integrationID = integration.ID

	integration, err = store.TransitionIntegration(ctx, integration.ID, domain.IntegrationPending, domain.IntegrationActive)
	if err != nil || integration.Status != domain.IntegrationActive || integration.ActivatedAt == nil {
		t.Fatalf("activate building integration: integration=%+v err=%v", integration, err)
	}

	current, err := store.GetCurrentIntegrationByBuilding(ctx, building.ID)
	if err != nil || current.ID != integration.ID {
		t.Fatalf("get current integration: integration=%+v err=%v", current, err)
	}

	// Only descendant organizations and locations are within this integration.
	within, err = store.IsParticipationWithinScope(ctx, integration.ID, unit.ID, child.ID)
	if err != nil || !within {
		t.Fatalf("valid participation scope: within=%v err=%v", within, err)
	}

	within, err = store.IsParticipationWithinScope(ctx, integration.ID, unit.ID, unrelated.ID)
	if err != nil || within {
		t.Fatalf("unrelated organization scope: within=%v err=%v", within, err)
	}

	participation, err := store.CreateParticipation(ctx, integration.ID, unit.ID, child.ID)
	if err != nil {
		t.Fatalf("create participation: %v", err)
	}
	participationID = participation.ID

	participation, err = store.TransitionParticipation(ctx, participation.ID, domain.ParticipationRequested, domain.ParticipationActive)
	if err != nil || participation.Status != domain.ParticipationActive || participation.DecidedAt == nil {
		t.Fatalf("activate participation: participation=%+v err=%v", participation, err)
	}

	participations, err := store.ListParticipations(ctx, integration.ID)
	if err != nil || len(participations) != 1 || participations[0].ID != participation.ID {
		t.Fatalf("list participations: items=%+v err=%v", participations, err)
	}

	// Database constraints must reject duplicate current integration and participation.
	if _, err := store.CreateIntegration(ctx, building.ID, root.ID); !errors.Is(err, domain.ErrConflict) {
		t.Fatalf("duplicate current integration: got %v, want ErrConflict", err)
	}
	if _, err := store.CreateParticipation(ctx, integration.ID, unit.ID, child.ID); !errors.Is(err, domain.ErrConflict) {
		t.Fatalf("duplicate current participation: got %v, want ErrConflict", err)
	}

	// Verify assignment persistence separately from its authorization policy.
	assignment, err := store.CreateAssignment(ctx, domain.LocationAssignment{
		OrganizationMembershipID: membership.ID,
		LocationID:               unit.ID,
		RoleCode:                 "LOCATION_MANAGER",
		ScopeMode:                domain.ScopeSelfAndDescendants,
		Status:                   domain.AssignmentActive,
		AssignedByMembershipID:   &membership.ID,
		StartsAt:                 time.Now().UTC(),
	})
	if err != nil {
		t.Fatalf("create location assignment: %v", err)
	}

	assignments, err := store.ListAssignments(ctx, unit.ID)
	if err != nil || len(assignments) != 1 || assignments[0].ID != assignment.ID {
		t.Fatalf("list location assignments: items=%+v err=%v", assignments, err)
	}
}

func loadProjectEnv(t *testing.T) {
	t.Helper()

	if os.Getenv("DATABASE_URL") != "" || os.Getenv("FIXBACK_TEST_DATABASE_URL") != "" {
		return
	}

	dir, err := os.Getwd()
	if err != nil {
		t.Fatalf("get working directory: %v", err)
	}

	for {
		if _, err := os.Stat(filepath.Join(dir, "go.mod")); err == nil {
			envPath := filepath.Join(dir, ".env")
			if _, err := os.Stat(envPath); err == nil {
				if err := godotenv.Load(envPath); err != nil {
					t.Fatalf("load .env: %v", err)
				}
			}
			return
		}

		parent := filepath.Dir(dir)
		if parent == dir {
			return
		}
		dir = parent
	}
}
