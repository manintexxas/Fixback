package usecase

import (
	"testing"

	"FB/internal/location/domain"
)

func TestAllowedIntegrationTransition(t *testing.T) {
	tests := []struct {
		name string
		from domain.IntegrationStatus
		to   domain.IntegrationStatus
		want bool
	}{
		{
			name: "pending activates",
			from: domain.IntegrationPending,
			to:   domain.IntegrationActive,
			want: true,
		},
		{
			name: "pending terminates",
			from: domain.IntegrationPending,
			to:   domain.IntegrationTerminated,
			want: true,
		},
		{
			name: "active suspends",
			from: domain.IntegrationActive,
			to:   domain.IntegrationSuspended,
			want: true,
		},
		{
			name: "suspended reactivates",
			from: domain.IntegrationSuspended,
			to:   domain.IntegrationActive,
			want: true,
		},
		{
			name: "active terminates",
			from: domain.IntegrationActive,
			to:   domain.IntegrationTerminated,
			want: true,
		},
		{
			name: "terminated cannot reactivate",
			from: domain.IntegrationTerminated,
			to:   domain.IntegrationActive,
			want: false,
		},
		{
			name: "active cannot return to pending",
			from: domain.IntegrationActive,
			to:   domain.IntegrationPending,
			want: false,
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got := allowedIntegrationTransition(tt.from, tt.to)
			if got != tt.want {
				t.Fatalf(
					"allowedIntegrationTransition(%q, %q) = %v, want %v",
					tt.from,
					tt.to,
					got,
					tt.want,
				)
			}
		})
	}
}

func TestAllowedParticipationTransition(t *testing.T) {
	tests := []struct {
		name string
		from domain.ParticipationStatus
		to   domain.ParticipationStatus
		want bool
	}{
		{
			name: "requested activates",
			from: domain.ParticipationRequested,
			to:   domain.ParticipationActive,
			want: true,
		},
		{
			name: "requested declines",
			from: domain.ParticipationRequested,
			to:   domain.ParticipationDeclined,
			want: true,
		},
		{
			name: "active suspends",
			from: domain.ParticipationActive,
			to:   domain.ParticipationSuspended,
			want: true,
		},
		{
			name: "suspended reactivates",
			from: domain.ParticipationSuspended,
			to:   domain.ParticipationActive,
			want: true,
		},
		{
			name: "declined cannot activate",
			from: domain.ParticipationDeclined,
			to:   domain.ParticipationActive,
			want: false,
		},
		{
			name: "ended is terminal",
			from: domain.ParticipationEnded,
			to:   domain.ParticipationActive,
			want: false,
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got := allowedParticipationTransition(tt.from, tt.to)
			if got != tt.want {
				t.Fatalf(
					"allowedParticipationTransition(%q, %q) = %v, want %v",
					tt.from,
					tt.to,
					got,
					tt.want,
				)
			}
		})
	}
}

func TestAllowedMembershipTransition(t *testing.T) {
	if !allowedMembershipTransition(
		domain.MembershipInvited,
		domain.MembershipActive,
	) {
		t.Fatal("invited membership should be activatable")
	}

	if allowedMembershipTransition(
		domain.MembershipRevoked,
		domain.MembershipActive,
	) {
		t.Fatal("revoked membership must be terminal")
	}
}

func TestRequireUUID(t *testing.T) {
	validID := "7e72e9fa-5cc1-4c34-93ca-0b28eb5e4ec1"

	if err := requireUUID(validID, "id"); err != nil {
		t.Fatalf("valid UUID rejected: %v", err)
	}

	if err := requireUUID("not-a-uuid", "id"); err == nil {
		t.Fatal("invalid UUID accepted")
	}
}
