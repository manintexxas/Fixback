package login_flow

import "testing"

// TestLoginFlow is the single acceptance-test entry point for the login flow.
// The individual perspectives remain helpers so the suite has one execution contract.
func TestLoginFlow(t *testing.T) {
	env := newTestEnvironment(t)

	t.Run("User", func(t *testing.T) {
		runUserScenarios(t, env)
	})

	t.Run("Concurrency", func(t *testing.T) {
		runConcurrencyScenarios(t, env)
	})

	if env.cfg.stressRequests > 0 {
		t.Run("Stress", func(t *testing.T) {
			runStressScenario(t, env)
		})
	}

	t.Run("Attacker", func(t *testing.T) {
		runAttackerScenarios(t, env)
	})

	t.Run("Auditor", func(t *testing.T) {
		runAuditorScenarios(t, env)
	})
}
