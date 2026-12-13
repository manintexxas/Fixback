package login_flow

import (
	"context"
	"testing"
	"time"
)

func runAuditorScenarios(t *testing.T, env *testEnvironment) {
	t.Run("stored username preserves the intended display casing", func(t *testing.T) {
		if env.account.Username != env.cfg.username {
			t.Fatalf("username casing was not preserved: configured=%q stored=%q", env.cfg.username, env.account.Username)
		}
	})

	t.Run("database constraints preserve username requirements", func(t *testing.T) {
		ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
		defer cancel()
		if err := env.db.assertUsernameReuseAndCasing(ctx); err != nil {
			t.Fatal(err)
		}
	})

	t.Run("session and audit storage invariants hold", func(t *testing.T) {
		ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
		defer cancel()
		if err := env.db.assertStorageInvariants(ctx, env.account, env.cfg.password, env.cfg.refreshPepper, env.startedAt, env.recordedFamilies(), env.recordedSecrets(), env.recordedRefreshTokens()); err != nil {
			t.Fatal(err)
		}
	})
}
