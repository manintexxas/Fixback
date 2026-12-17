package postgres

import (
	"bytes"
	"context"
	"crypto/sha256"
	"errors"
	"fmt"
	"sync"
	"testing"
	"time"

	appauth "FB/internal/application/auth"
	domainrecovery "FB/internal/domain/accountrecovery"
	domainotp "FB/internal/domain/otp"
	domainregistration "FB/internal/domain/registration"

	"github.com/jackc/pgx/v5/pgxpool"
)

const (
	authPersistenceTestLeaseDuration = time.Minute
	authPersistenceTestOTPValidity   = 10 * time.Minute
	authPersistenceTestGrantValidity = 10 * time.Minute
)

// TestAuthPersistenceIntegration runs the complete Batch 2C
// PostgreSQL persistence integration suite.
//
// The suite uses real PostgreSQL repositories, database constraints,
// triggers, transactions, and indexes.
//
// No SMTP server or HTTP server is required. SMTP acceptance is
// represented by the worker repository's CompleteDelivery operation.
func TestAuthPersistenceIntegration(t *testing.T) {
	t.Run("OTP/initial_delivery_verification_and_payload_cleanup", func(t *testing.T) {
		f := newAuthPersistenceIntegrationFixture(t)

		email := newAuthPersistenceIntegrationEmail(t)

		challengeID, digest := f.createInitialOTP(
			t,
			domainotp.PurposeRegistration,
			email,
			"",
		)

		job := f.claimDelivery(t, challengeID)

		if job.Kind != domainotp.DeliveryInitial {
			t.Fatalf("delivery kind = %q, want INITIAL", job.Kind)
		}

		if job.Generation != 1 {
			t.Fatalf("delivery generation = %d, want 1", job.Generation)
		}

		if !bytes.Equal(job.CodeDigest, digest) {
			t.Fatal("claimed delivery digest does not match staged digest")
		}

		f.completeDelivery(
			t,
			job,
			authPersistenceTestOTPValidity,
		)

		challenge, err := f.otpChallenges.FindByID(
			f.ctx,
			challengeID,
		)
		if err != nil {
			t.Fatalf("find delivered OTP challenge: %v", err)
		}

		if challenge.Status != domainotp.StatusPending {
			t.Fatalf(
				"challenge status = %q, want PENDING",
				challenge.Status,
			)
		}

		if !bytes.Equal(challenge.CodeDigest, digest) {
			t.Fatal("active challenge digest does not match delivered digest")
		}

		if challenge.LastSentAt.IsZero() || challenge.ExpiresAt.IsZero() {
			t.Fatal("successful delivery did not activate OTP timestamps")
		}

		if challenge.LatestDeliveryStatus != domainotp.DeliverySent {
			t.Fatalf(
				"latest delivery status = %q, want SENT",
				challenge.LatestDeliveryStatus,
			)
		}

		// Migration 000016 must erase the staged OTP payload
		// after a delivery becomes SENT.
		var payloadCleared bool

		err = f.pool.QueryRow(
			f.ctx,
			`
SELECT
	status = 'SENT'
	AND code_digest IS NULL
	AND encryption_key_id IS NULL
	AND code_nonce IS NULL
	AND code_ciphertext IS NULL
FROM public.auth_email_otp_deliveries
WHERE id = $1::uuid
`,
			job.ID,
		).Scan(&payloadCleared)

		if err != nil {
			t.Fatalf("inspect terminal delivery payload: %v", err)
		}

		if !payloadCleared {
			t.Fatal("SENT delivery still contains staged OTP payload")
		}

		verifiedAt := f.databaseNow(t)

		if err := f.otpChallenges.MarkVerified(
			f.ctx,
			challengeID,
			1,
			digest,
			verifiedAt,
		); err != nil {
			t.Fatalf("mark OTP challenge verified: %v", err)
		}

		challenge, err = f.otpChallenges.FindByID(
			f.ctx,
			challengeID,
		)
		if err != nil {
			t.Fatalf("reload verified OTP challenge: %v", err)
		}

		if challenge.Status != domainotp.StatusVerified {
			t.Fatalf(
				"challenge status = %q, want VERIFIED",
				challenge.Status,
			)
		}

		if len(challenge.CodeDigest) != 0 {
			t.Fatal("verified challenge still contains OTP digest")
		}

		if challenge.VerifiedAt == nil {
			t.Fatal("verified_at was not persisted")
		}
	})

	t.Run("OTP/failed_attempt_lock_and_expiration", func(t *testing.T) {
		f := newAuthPersistenceIntegrationFixture(t)

		email := newAuthPersistenceIntegrationEmail(t)

		challengeID, digest := f.createInitialOTP(
			t,
			domainotp.PurposeRegistration,
			email,
			"",
		)

		job := f.claimDelivery(t, challengeID)
		f.completeDelivery(t, job, time.Minute)

		locked, err := f.otpChallenges.RecordFailedAttempt(
			f.ctx,
			challengeID,
			1,
			digest,
			2,
			time.Minute,
			time.Minute,
			
			f.databaseNow(t),
		)
		if err != nil {
			t.Fatalf("record first failed OTP attempt: %v", err)
		}

		if locked {
			t.Fatal("challenge locked before maximum attempts")
		}

		locked, err = f.otpChallenges.RecordFailedAttempt(
			f.ctx,
			challengeID,
			1,
			digest,
			2,
			time.Minute,
			time.Minute,
			
			f.databaseNow(t),
		)
		if err != nil {
			t.Fatalf("record second failed OTP attempt: %v", err)
		}

		if !locked {
			t.Fatal("challenge was not locked at maximum attempts")
		}

		challenge, err := f.otpChallenges.FindByID(
			f.ctx,
			challengeID,
		)
		if err != nil {
			t.Fatalf("find locked OTP challenge: %v", err)
		}

		if challenge.Status != domainotp.StatusLocked {
			t.Fatalf(
				"challenge status = %q, want LOCKED",
				challenge.Status,
			)
		}

		if challenge.AttemptCount != 2 {
			t.Fatalf(
				"attempt count = %d, want 2",
				challenge.AttemptCount,
			)
		}

		if len(challenge.CodeDigest) != 0 {
			t.Fatal("locked challenge still contains OTP digest")
		}

		// Verify explicit expiration after the actual database clock
		// passes the delivered OTP expiry.
		expiringID, expiringDigest := f.createInitialOTP(
			t,
			domainotp.PurposeRegistration,
			newAuthPersistenceIntegrationEmail(t),
			"",
		)

		expiringJob := f.claimDelivery(t, expiringID)
		f.completeDelivery(t, expiringJob, 50*time.Millisecond)

		time.Sleep(80 * time.Millisecond)

		if err := f.otpChallenges.MarkExpired(
			f.ctx,
			expiringID,
			1,
			f.databaseNow(t),
		); err != nil {
			t.Fatalf("mark OTP challenge expired: %v", err)
		}

		expired, err := f.otpChallenges.FindByID(
			f.ctx,
			expiringID,
		)
		if err != nil {
			t.Fatalf("find expired OTP challenge: %v", err)
		}

		if expired.Status != domainotp.StatusExpired {
			t.Fatalf(
				"challenge status = %q, want EXPIRED",
				expired.Status,
			)
		}

		if len(expiringDigest) != 32 {
			t.Fatal("test fixture generated an invalid OTP digest")
		}

		if len(expired.CodeDigest) != 0 {
			t.Fatal("expired challenge still contains OTP digest")
		}
	})

	t.Run("OTP/resend_generation_rotation", func(t *testing.T) {
		f := newAuthPersistenceIntegrationFixture(t)

		challengeID, originalDigest := f.createInitialOTP(
			t,
			domainotp.PurposeRegistration,
			newAuthPersistenceIntegrationEmail(t),
			"",
		)

		initialJob := f.claimDelivery(t, challengeID)
		f.completeDelivery(t, initialJob, authPersistenceTestOTPValidity)

		// Ensure the resend cooldown boundary has elapsed.
		time.Sleep(5 * time.Millisecond)

		requestedAt := f.databaseNow(t)

		newDigest := authPersistenceTestDigest(
			"otp-resend:" + challengeID,
		)

		delivery := domainotp.Delivery{
			ID:          newAuthPersistenceTestUUID(t),
			ChallengeID: challengeID,
			Kind:        domainotp.DeliveryResend,
			Status:      domainotp.DeliveryQueued,
			Generation:  2,

			ExpectedStatus:     domainotp.StatusPending,
			ExpectedGeneration: 1,
			ExpectedCodeDigest: append([]byte(nil), originalDigest...),

			CodeDigest: append([]byte(nil), newDigest...),

			EncryptedCode: authPersistenceTestEncryptedCode(),

			AvailableAt: requestedAt,
			CreatedAt:   requestedAt,
			UpdatedAt:   requestedAt,
		}

		err := f.otpChallenges.QueueResend(
			f.ctx,
			appauth.OTPResendCommand{
				ChallengeID:        challengeID,
				ExpectedStatus:     domainotp.StatusPending,
				ExpectedGeneration: 1,
				ExpectedDigest:     append([]byte(nil), originalDigest...),

				Delivery: delivery,

				RequestedAt:    requestedAt,
				ResendCooldown: time.Millisecond,
				MaxResends:     2,
				MaxAttempts:    5,
				ResendWindow: time.Minute,
			},
		)
		if err != nil {
			t.Fatalf("queue OTP resend: %v", err)
		}

		resendJob := f.claimDelivery(t, challengeID)

		if resendJob.Kind != domainotp.DeliveryResend {
			t.Fatalf("delivery kind = %q, want RESEND", resendJob.Kind)
		}

		if resendJob.Generation != 2 {
			t.Fatalf("delivery generation = %d, want 2", resendJob.Generation)
		}

		f.completeDelivery(t, resendJob, authPersistenceTestOTPValidity)

		challenge, err := f.otpChallenges.FindByID(
			f.ctx,
			challengeID,
		)
		if err != nil {
			t.Fatalf("find resent OTP challenge: %v", err)
		}

		if challenge.Status != domainotp.StatusPending {
			t.Fatalf(
				"challenge status = %q, want PENDING",
				challenge.Status,
			)
		}

		if challenge.CodeGeneration != 2 {
			t.Fatalf(
				"code generation = %d, want 2",
				challenge.CodeGeneration,
			)
		}

		if challenge.ResendCount != 1 {
			t.Fatalf(
				"resend count = %d, want 1",
				challenge.ResendCount,
			)
		}

		if !bytes.Equal(challenge.CodeDigest, newDigest) {
			t.Fatal("resend did not activate the new OTP digest")
		}

		if err := f.otpChallenges.MarkVerified(
			f.ctx,
			challengeID,
			2,
			newDigest,
			f.databaseNow(t),
		); err != nil {
			t.Fatalf("verify resent OTP: %v", err)
		}
	})

	t.Run("OTP/delivery_retry_failure_and_requeue", func(t *testing.T) {
		f := newAuthPersistenceIntegrationFixture(t)

		challengeID, _ := f.createInitialOTP(
			t,
			domainotp.PurposeRegistration,
			newAuthPersistenceIntegrationEmail(t),
			"",
		)

		firstJob := f.claimDelivery(t, challengeID)

		retryAt := f.databaseNow(t).Add(20 * time.Millisecond)

		if err := f.otpDeliveries.RetryDelivery(
			f.ctx,
			domainotp.DeliveryRetry{
				DeliveryID:  firstJob.ID,
				LeaseToken:  firstJob.LeaseToken,
				AvailableAt: retryAt,
				ReasonCode:  "SMTP_TEMPORARY",
			},
		); err != nil {
			t.Fatalf("schedule temporary delivery retry: %v", err)
		}

		time.Sleep(30 * time.Millisecond)

		retriedJob := f.claimDelivery(t, challengeID)

		if retriedJob.AttemptCount < 2 {
			t.Fatalf(
				"delivery attempt count = %d, want at least 2",
				retriedJob.AttemptCount,
			)
		}

		failedAt := f.databaseNow(t)

		if err := f.otpDeliveries.FailDelivery(
			f.ctx,
			domainotp.DeliveryFailure{
				DeliveryID: retriedJob.ID,
				LeaseToken: retriedJob.LeaseToken,
				FailedAt:   failedAt,
				ReasonCode: "SMTP_PERMANENT",
			},
		); err != nil {
			t.Fatalf("mark OTP delivery failed: %v", err)
		}

		var failedPayloadRetained bool

		err := f.pool.QueryRow(
			f.ctx,
			`
SELECT
	status = 'FAILED'
	AND code_digest IS NOT NULL
	AND encryption_key_id IS NOT NULL
	AND code_nonce IS NOT NULL
	AND code_ciphertext IS NOT NULL
FROM public.auth_email_otp_deliveries
WHERE id = $1::uuid
`,
			retriedJob.ID,
		).Scan(&failedPayloadRetained)

		if err != nil {
			t.Fatalf("inspect FAILED delivery payload: %v", err)
		}

		if !failedPayloadRetained {
			t.Fatal("FAILED delivery did not retain retry payload")
		}

		// Delivery retry cooldown is not a user resend-rate-limit error.
		// The repository must report its dedicated domain error while the
		// staged OTP remains available for a later delivery retry.
		if err := f.otpChallenges.RequeueFailedDelivery(
			f.ctx,
			challengeID,
			retriedJob.Generation,
			time.Hour,
			f.databaseNow(t),
		); !errors.Is(err, domainotp.ErrDeliveryRetryCooldown) {
			t.Fatalf("delivery retry cooldown error = %v, want ErrDeliveryRetryCooldown", err)
		}

		time.Sleep(5 * time.Millisecond)

		if err := f.otpChallenges.RequeueFailedDelivery(
			f.ctx,
			challengeID,
			retriedJob.Generation,
			time.Millisecond,
			f.databaseNow(t),
		); err != nil {
			t.Fatalf("requeue failed OTP delivery: %v", err)
		}

		requeuedJob := f.claimDelivery(t, challengeID)

		if err := f.otpDeliveries.CompleteDelivery(
			f.ctx,
			domainotp.DeliveryCompletion{
				DeliveryID: requeuedJob.ID,
				LeaseToken: requeuedJob.LeaseToken,
				SentAt:     f.databaseNow(t),
				ExpiresAt:  f.databaseNow(t).Add(authPersistenceTestOTPValidity),
			},
		); err != nil {
			t.Fatalf("complete requeued OTP delivery: %v", err)
		}

		challenge, err := f.otpChallenges.FindByID(
			f.ctx,
			challengeID,
		)
		if err != nil {
			t.Fatalf("find requeued OTP challenge: %v", err)
		}

		if challenge.Status != domainotp.StatusPending {
			t.Fatalf(
				"challenge status = %q, want PENDING",
				challenge.Status,
			)
		}
	})

	t.Run("OTP/initial_outbox_creation_is_atomic", func(t *testing.T) {
		f := newAuthPersistenceIntegrationFixture(t)

		firstChallenge, firstDelivery, _ := f.buildInitialOTP(
			t,
			domainotp.PurposeRegistration,
			newAuthPersistenceIntegrationEmail(t),
			"",
		)

		if err := f.otpChallenges.CreateWithInitialDelivery(
			f.ctx,
			firstChallenge,
			firstDelivery,
			nil,
		); err != nil {
			t.Fatalf("create first challenge and delivery: %v", err)
		}

		secondChallenge, secondDelivery, _ := f.buildInitialOTP(
			t,
			domainotp.PurposeRegistration,
			newAuthPersistenceIntegrationEmail(t),
			"",
		)

		// Reuse the first delivery primary key to deliberately cause
		// the outbox insertion to fail after the challenge insert.
		//
		// The repository transaction must roll back the challenge.
		secondDelivery.ID = firstDelivery.ID

		err := f.otpChallenges.CreateWithInitialDelivery(
			f.ctx,
			secondChallenge,
			secondDelivery,
			nil,
		)
		if err == nil {
			t.Fatal("expected duplicate delivery ID to fail")
		}

		_, findErr := f.otpChallenges.FindByID(
			f.ctx,
			secondChallenge.ID,
		)

		if !errors.Is(findErr, domainotp.ErrChallengeNotFound) {
			t.Fatalf(
				"failed transaction left a challenge behind; FindByID error = %v",
				findErr,
			)
		}

		firstJob := f.claimDelivery(t, firstChallenge.ID)
		f.completeDelivery(t, firstJob, authPersistenceTestOTPValidity)
	})

	t.Run("Registration/grant_idempotency_account_creation_and_rollback", func(t *testing.T) {
		f := newAuthPersistenceIntegrationFixture(t)

		email := newAuthPersistenceIntegrationEmail(t)
		username := newAuthPersistenceTestUsername(t)

		grant, grantCommand, verifiedAt := f.createRegistrationGrant(
			t,
			email,
			authPersistenceTestGrantValidity,
		)

		// The same consumed challenge and same digest must return
		// the same active grant rather than create another grant.
		replayedGrant, err := f.registrationGrants.CreateFromVerifiedChallenge(
			f.ctx,
			grantCommand,
		)
		if err != nil {
			t.Fatalf("idempotent Registration Grant retry: %v", err)
		}

		if replayedGrant.ID != grant.ID {
			t.Fatalf(
				"idempotent retry returned grant %s, want %s",
				replayedGrant.ID,
				grant.ID,
			)
		}

		// A different digest must not recover the original grant.
		differentDigestCommand := grantCommand
		differentDigestCommand.Digest = authPersistenceTestDigest(
			"different-registration-grant-digest",
		)

		_, err = f.registrationGrants.CreateFromVerifiedChallenge(
			f.ctx,
			differentDigestCommand,
		)

		if !errors.Is(err, domainregistration.ErrGrantConflict) {
			t.Fatalf(
				"digest mismatch error = %v, want ErrGrantConflict",
				err,
			)
		}

		user, err := f.registrations.CreateWithGrant(
			f.ctx,
			appauth.CreateRegisteredAccountCommand{
				Username:        username,
				Email:           email,
				PasswordHash:    "test-only-password-hash",
				EmailVerifiedAt: verifiedAt,
				Grant: appauth.RegistrationGrantAuthorization{
					GrantID:   grant.ID,
					Email:     grant.Email,
					Digest:    append([]byte(nil), grant.Digest...),
					ExpiresAt: grant.ExpiresAt,
				},
			},
		)
		if err != nil {
			t.Fatalf("create registered user: %v", err)
		}

		f.userIDs = append(f.userIDs, user.ID)

		if user.Username != username {
			t.Fatalf("created username = %q, want %q", user.Username, username)
		}

		if user.PasswordHash != "" {
			t.Fatal("registration repository returned password hash")
		}

		var (
			grantStatus    string
			consumedUserID string
			digestNull     bool
		)

		err = f.pool.QueryRow(
			f.ctx,
			`
SELECT
	status,
	COALESCE(consumed_user_id::text, ''),
	grant_digest IS NULL
FROM public.auth_registration_grants
WHERE id = $1::uuid
`,
			grant.ID,
		).Scan(
			&grantStatus,
			&consumedUserID,
			&digestNull,
		)
		if err != nil {
			t.Fatalf("inspect consumed Registration Grant: %v", err)
		}

		if grantStatus != string(domainregistration.GrantStatusConsumed) {
			t.Fatalf(
				"Registration Grant status = %q, want CONSUMED",
				grantStatus,
			)
		}

		if consumedUserID != user.ID {
			t.Fatalf(
				"consumed user ID = %q, want %q",
				consumedUserID,
				user.ID,
			)
		}

		if !digestNull {
			t.Fatal("consumed Registration Grant digest was not erased")
		}

		// A consumed grant cannot create another account.
		_, err = f.registrations.CreateWithGrant(
			f.ctx,
			appauth.CreateRegisteredAccountCommand{
				Username:        newAuthPersistenceTestUsername(t),
				Email:           email,
				PasswordHash:    "another-test-password-hash",
				EmailVerifiedAt: verifiedAt,
				Grant: appauth.RegistrationGrantAuthorization{
					GrantID:   grant.ID,
					Email:     grant.Email,
					Digest:    append([]byte(nil), grant.Digest...),
					ExpiresAt: grant.ExpiresAt,
				},
			},
		)

		if !errors.Is(err, domainregistration.ErrGrantConsumed) {
			t.Fatalf(
				"reusing consumed Registration Grant error = %v, want ErrGrantConsumed",
				err,
			)
		}

		// Verify transaction rollback when account creation conflicts
		// with an existing active username.
		secondEmail := newAuthPersistenceIntegrationEmail(t)

		secondGrant, _, secondVerifiedAt := f.createRegistrationGrant(
			t,
			secondEmail,
			authPersistenceTestGrantValidity,
		)

		_, err = f.registrations.CreateWithGrant(
			f.ctx,
			appauth.CreateRegisteredAccountCommand{
				Username:        username,
				Email:           secondEmail,
				PasswordHash:    "duplicate-username-test-hash",
				EmailVerifiedAt: secondVerifiedAt,
				Grant: appauth.RegistrationGrantAuthorization{
					GrantID:   secondGrant.ID,
					Email:     secondGrant.Email,
					Digest:    append([]byte(nil), secondGrant.Digest...),
					ExpiresAt: secondGrant.ExpiresAt,
				},
			},
		)

		if !errors.Is(err, domainregistration.ErrUsernameAlreadyTaken) {
			t.Fatalf(
				"duplicate username error = %v, want ErrUsernameAlreadyTaken",
				err,
			)
		}

		secondStatus, secondDigestNull := f.registrationGrantState(
			t,
			secondGrant.ID,
		)

		if secondStatus != string(domainregistration.GrantStatusActive) ||
			secondDigestNull {
			t.Fatal("failed account creation did not roll back grant consumption")
		}

		if err := f.registrationGrants.Revoke(
			f.ctx,
			secondGrant.ID,
			f.databaseNow(t),
		); err != nil {
			t.Fatalf("revoke unused Registration Grant: %v", err)
		}
	})

	t.Run("Registration/grant_expiration_and_revocation", func(t *testing.T) {
		f := newAuthPersistenceIntegrationFixture(t)

		expiringGrant, _, _ := f.createRegistrationGrant(
			t,
			newAuthPersistenceIntegrationEmail(t),
			80*time.Millisecond,
		)

		time.Sleep(120 * time.Millisecond)

		if err := f.registrationGrants.Expire(
			f.ctx,
			expiringGrant.ID,
			f.databaseNow(t),
		); err != nil {
			t.Fatalf("expire Registration Grant: %v", err)
		}

		status, digestNull := f.registrationGrantState(
			t,
			expiringGrant.ID,
		)

		if status != string(domainregistration.GrantStatusExpired) {
			t.Fatalf("grant status = %q, want EXPIRED", status)
		}

		if !digestNull {
			t.Fatal("expired Registration Grant digest was not erased")
		}

		activeGrant, _, _ := f.createRegistrationGrant(
			t,
			newAuthPersistenceIntegrationEmail(t),
			authPersistenceTestGrantValidity,
		)

		if err := f.registrationGrants.Revoke(
			f.ctx,
			activeGrant.ID,
			f.databaseNow(t),
		); err != nil {
			t.Fatalf("revoke active Registration Grant: %v", err)
		}

		status, digestNull = f.registrationGrantState(
			t,
			activeGrant.ID,
		)

		if status != string(domainregistration.GrantStatusRevoked) {
			t.Fatalf("grant status = %q, want REVOKED", status)
		}

		if !digestNull {
			t.Fatal("revoked Registration Grant digest was not erased")
		}

		err := f.registrationGrants.Revoke(
			f.ctx,
			activeGrant.ID,
			f.databaseNow(t),
		)

		if !errors.Is(err, domainregistration.ErrGrantRevoked) {
			t.Fatalf(
				"revoke terminal Registration Grant error = %v, want ErrGrantRevoked",
				err,
			)
		}
	})

	t.Run("Registration/concurrent_grant_issue_is_idempotent", func(t *testing.T) {
		f := newAuthPersistenceIntegrationFixture(t)

		email := newAuthPersistenceIntegrationEmail(t)

		challengeID, _, _ := f.createAndVerifyOTP(
			t,
			domainotp.PurposeRegistration,
			email,
			"",
			authPersistenceTestOTPValidity,
		)

		issuedAt := f.databaseNow(t)
		grantID := newAuthPersistenceTestUUID(t)

		command := appauth.CreateRegistrationGrantCommand{
			ID:          grantID,
			ChallengeID: challengeID,
			Digest:      authPersistenceTestDigest("concurrent-registration:" + grantID),
			IssuedAt:    issuedAt,
			ExpiresAt:   issuedAt.Add(authPersistenceTestGrantValidity),
		}

		type result struct {
			grant domainregistration.Grant
			err   error
		}

		start := make(chan struct{})
		results := make(chan result, 2)

		var workers sync.WaitGroup

		for i := 0; i < 2; i++ {
			workers.Add(1)

			go func() {
				defer workers.Done()
				<-start

				grant, err := f.registrationGrants.CreateFromVerifiedChallenge(
					f.ctx,
					command,
				)

				results <- result{
					grant: grant,
					err:   err,
				}
			}()
		}

		close(start)
		workers.Wait()
		close(results)

		var grantIDs []string

		for item := range results {
			if item.err != nil {
				t.Fatalf("concurrent grant issuance: %v", item.err)
			}

			grantIDs = append(grantIDs, item.grant.ID)
		}

		if len(grantIDs) != 2 {
			t.Fatalf("received %d results, want 2", len(grantIDs))
		}

		if grantIDs[0] != grantIDs[1] {
			t.Fatalf(
				"concurrent calls returned different grants: %q and %q",
				grantIDs[0],
				grantIDs[1],
			)
		}

		var grantCount int

		err := f.pool.QueryRow(
			f.ctx,
			`
SELECT COUNT(*)
FROM public.auth_registration_grants
WHERE challenge_id = $1::uuid
`,
			challengeID,
		).Scan(&grantCount)

		if err != nil {
			t.Fatalf("count grants for concurrent challenge: %v", err)
		}

		if grantCount != 1 {
			t.Fatalf("grant count = %d, want 1", grantCount)
		}
	})

	t.Run("AccountRecovery/grant_binding_replacement_and_credential_trigger", func(t *testing.T) {
		f := newAuthPersistenceIntegrationFixture(t)

		userID, email, _ := f.createRegisteredUser(t)

		firstGrant, firstCommand := f.createRecoveryGrant(
			t,
			userID,
			email,
			authPersistenceTestGrantValidity,
		)

		replayedGrant, err := f.recoveryGrants.CreateFromVerifiedChallenge(
			f.ctx,
			firstCommand,
		)
		if err != nil {
			t.Fatalf("idempotent recovery grant retry: %v", err)
		}

		if replayedGrant.ID != firstGrant.ID {
			t.Fatalf(
				"recovery retry returned grant %s, want %s",
				replayedGrant.ID,
				firstGrant.ID,
			)
		}

		differentCommand := firstCommand
		differentCommand.Digest = authPersistenceTestDigest(
			"different-recovery-grant-digest",
		)

		_, err = f.recoveryGrants.CreateFromVerifiedChallenge(
			f.ctx,
			differentCommand,
		)

		if !errors.Is(err, domainrecovery.ErrGrantConflict) {
			t.Fatalf(
				"recovery digest mismatch error = %v, want ErrGrantConflict",
				err,
			)
		}

		secondGrant, _ := f.createRecoveryGrant(
			t,
			userID,
			email,
			authPersistenceTestGrantValidity,
		)

		firstStatus, firstDigestNull := f.recoveryGrantState(
			t,
			firstGrant.ID,
		)

		if firstStatus != string(domainrecovery.GrantStatusRevoked) {
			t.Fatalf(
				"previous recovery grant status = %q, want REVOKED",
				firstStatus,
			)
		}

		if !firstDigestNull {
			t.Fatal("replaced recovery grant digest was not erased")
		}

		secondStatus, secondDigestNull := f.recoveryGrantState(
			t,
			secondGrant.ID,
		)

		if secondStatus != string(domainrecovery.GrantStatusActive) ||
			secondDigestNull {
			t.Fatal("replacement recovery grant is not ACTIVE")
		}

		// Migration 000014 requires an active Recovery Grant
		// for any actual username/password update.
		//
		// The trigger must consume exactly one active grant
		// belonging to the updated account.
		_, err = f.pool.Exec(
			f.ctx,
			`
UPDATE public.users
SET password_hash = $2
WHERE id = $1::uuid
`,
			userID,
			"updated-test-password-hash",
		)
		if err != nil {
			t.Fatalf("update account password through recovery trigger: %v", err)
		}

		var (
			consumedStatus string
			consumedUserID string
			digestNull     bool
		)

		err = f.pool.QueryRow(
			f.ctx,
			`
SELECT
	status,
	COALESCE(consumed_user_id::text, ''),
	grant_digest IS NULL
FROM public.auth_account_recovery_grants
WHERE id = $1::uuid
`,
			secondGrant.ID,
		).Scan(
			&consumedStatus,
			&consumedUserID,
			&digestNull,
		)
		if err != nil {
			t.Fatalf("inspect credential-consumed recovery grant: %v", err)
		}

		if consumedStatus != string(domainrecovery.GrantStatusConsumed) {
			t.Fatalf(
				"recovery grant status = %q, want CONSUMED",
				consumedStatus,
			)
		}

		if consumedUserID != userID {
			t.Fatalf(
				"consumed user ID = %q, want %q",
				consumedUserID,
				userID,
			)
		}

		if !digestNull {
			t.Fatal("consumed recovery grant digest was not erased")
		}

		// A second credential update must fail without another grant.
		_, err = f.pool.Exec(
			f.ctx,
			`
UPDATE public.users
SET password_hash = $2
WHERE id = $1::uuid
`,
			userID,
			"third-test-password-hash",
		)

		if err == nil {
			t.Fatal("credential update succeeded without an active Recovery Grant")
		}
	})

	t.Run("AccountRecovery/grant_expiration_and_revocation", func(t *testing.T) {
		f := newAuthPersistenceIntegrationFixture(t)

		userID, email, _ := f.createRegisteredUser(t)

		activeGrant, _ := f.createRecoveryGrant(
			t,
			userID,
			email,
			authPersistenceTestGrantValidity,
		)

		if err := f.recoveryGrants.Revoke(
			f.ctx,
			activeGrant.ID,
			f.databaseNow(t),
		); err != nil {
			t.Fatalf("revoke active recovery grant: %v", err)
		}

		status, digestNull := f.recoveryGrantState(
			t,
			activeGrant.ID,
		)

		if status != string(domainrecovery.GrantStatusRevoked) {
			t.Fatalf("recovery grant status = %q, want REVOKED", status)
		}

		if !digestNull {
			t.Fatal("revoked recovery grant digest was not erased")
		}

		err := f.recoveryGrants.Revoke(
			f.ctx,
			activeGrant.ID,
			f.databaseNow(t),
		)

		if !errors.Is(err, domainrecovery.ErrGrantRevoked) {
			t.Fatalf(
				"revoke terminal recovery grant error = %v, want ErrGrantRevoked",
				err,
			)
		}

		expiringGrant, _ := f.createRecoveryGrant(
			t,
			userID,
			email,
			80*time.Millisecond,
		)

		time.Sleep(120 * time.Millisecond)

		if err := f.recoveryGrants.Expire(
			f.ctx,
			expiringGrant.ID,
			f.databaseNow(t),
		); err != nil {
			t.Fatalf("expire recovery grant: %v", err)
		}

		status, digestNull = f.recoveryGrantState(
			t,
			expiringGrant.ID,
		)

		if status != string(domainrecovery.GrantStatusExpired) {
			t.Fatalf("recovery grant status = %q, want EXPIRED", status)
		}

		if !digestNull {
			t.Fatal("expired recovery grant digest was not erased")
		}

		err = f.recoveryGrants.Revoke(
			f.ctx,
			expiringGrant.ID,
			f.databaseNow(t),
		)

		if !errors.Is(err, domainrecovery.ErrGrantExpired) {
			t.Fatalf(
				"revoke expired recovery grant error = %v, want ErrGrantExpired",
				err,
			)
		}
	})

	t.Run("AccountRecovery/recovery_email_binding", func(t *testing.T) {
		f := newAuthPersistenceIntegrationFixture(t)

		userID, _, _ := f.createRegisteredUser(t)

		// The helper above only builds the fixture. Attempt persistence
		// explicitly so the test can inspect the database error mapping.
		challenge, delivery, _ := f.buildInitialOTP(
			t,
			domainotp.PurposeAccountRecovery,
			newAuthPersistenceIntegrationEmail(t),
			userID,
		)

		err := f.otpChallenges.CreateWithInitialDelivery(
			f.ctx,
			challenge,
			delivery,
			nil,
		)

		if !errors.Is(err, domainotp.ErrRecoveryBindingInvalid) {
			t.Fatalf(
				"mismatched recovery email error = %v, want ErrRecoveryBindingInvalid",
				err,
			)
		}
	})

	t.Run("Concurrency/only_one_worker_claims_delivery", func(t *testing.T) {
		f := newAuthPersistenceIntegrationFixture(t)

		challengeID, _ := f.createInitialOTP(
			t,
			domainotp.PurposeRegistration,
			newAuthPersistenceIntegrationEmail(t),
			"",
		)

		now := f.databaseNow(t)

		type claimResult struct {
			job     domainotp.DeliveryJob
			claimed bool
			err     error
		}

		start := make(chan struct{})
		results := make(chan claimResult, 2)

		var workers sync.WaitGroup

		for i := 0; i < 2; i++ {
			workers.Add(1)

			go func() {
				defer workers.Done()
				<-start

				job, claimed, err := f.otpDeliveries.ClaimNextDelivery(
					f.ctx,
					now,
					authPersistenceTestLeaseDuration,
				)

				results <- claimResult{
					job:     job,
					claimed: claimed,
					err:     err,
				}
			}()
		}

		close(start)
		workers.Wait()
		close(results)

		claimedCount := 0
		var claimedJob domainotp.DeliveryJob

		for result := range results {
			if result.err != nil {
				t.Fatalf("concurrent worker claim: %v", result.err)
			}

			if result.claimed {
				claimedCount++
				claimedJob = result.job
			}
		}

		if claimedCount != 1 {
			t.Fatalf(
				"number of workers claiming the same delivery = %d, want 1",
				claimedCount,
			)
		}

		if claimedJob.ChallengeID != challengeID {
			t.Fatalf(
				"claimed challenge = %q, want %q",
				claimedJob.ChallengeID,
				challengeID,
			)
		}

		if err := f.otpDeliveries.CompleteDelivery(
			f.ctx,
			domainotp.DeliveryCompletion{
				DeliveryID: claimedJob.ID,
				LeaseToken: claimedJob.LeaseToken,
				SentAt:     f.databaseNow(t),
				ExpiresAt:  f.databaseNow(t).Add(authPersistenceTestOTPValidity),
			},
		); err != nil {
			t.Fatalf("complete exclusively claimed delivery: %v", err)
		}
	})
}

// -----------------------------------------------------------------------------
// Integration fixture
// -----------------------------------------------------------------------------

type authPersistenceIntegrationFixture struct {
	pool *pgxpool.Pool
	ctx  context.Context

	otpChallenges *OTPChallengeRepository
	otpDeliveries *OTPDeliveryRepository

	registrationGrants *RegistrationGrantRepository
	registrations      *RegistrationRepository

	recoveryGrants *AccountRecoveryGrantRepository

	challengeIDs []string
	userIDs      []string
}

func newAuthPersistenceIntegrationFixture(
	t *testing.T,
) *authPersistenceIntegrationFixture {
	t.Helper()

	pool := openAuthPersistenceTestPool(t)
	ctx := authPersistenceTestContext(t)

	fixture := &authPersistenceIntegrationFixture{
		pool: pool,
		ctx:  ctx,

		otpChallenges: NewOTPChallengeRepository(pool),
		otpDeliveries: NewOTPDeliveryRepository(pool),

		registrationGrants: NewRegistrationGrantRepository(pool),
		registrations:      NewRegistrationRepository(pool),

		recoveryGrants: NewAccountRecoveryGrantRepository(pool),
	}

	registerAuthPersistenceCleanup(t, fixture.cleanup)

	return fixture
}

func (f *authPersistenceIntegrationFixture) cleanup(
	ctx context.Context,
) error {
	var firstErr error

	exec := func(query string, args ...any) {
		if _, err := f.pool.Exec(ctx, query, args...); err != nil && firstErr == nil {
			firstErr = err
		}
	}

	// Grants reference their source challenges and, in some states,
	// their consumed user. Remove grant rows before source records.
	for _, challengeID := range f.challengeIDs {
		exec(
			`
DELETE FROM public.auth_account_recovery_grants
WHERE challenge_id = $1::uuid
`,
			challengeID,
		)

		exec(
			`
DELETE FROM public.auth_registration_grants
WHERE challenge_id = $1::uuid
`,
			challengeID,
		)

		exec(
			`
DELETE FROM public.auth_email_otp_deliveries
WHERE challenge_id = $1::uuid
`,
			challengeID,
		)

		exec(
			`
DELETE FROM public.auth_email_otp_challenges
WHERE id = $1::uuid
`,
			challengeID,
		)
	}

	for _, userID := range f.userIDs {
		exec(
			`
DELETE FROM public.refresh_sessions
WHERE user_id = $1::uuid
`,
			userID,
		)

		exec(
			`
DELETE FROM public.auth_account_recovery_grants
WHERE user_id = $1::uuid
`,
			userID,
		)

		exec(
			`
DELETE FROM public.auth_registration_grants
WHERE consumed_user_id = $1::uuid
`,
			userID,
		)

		exec(
			`
DELETE FROM public.users
WHERE id = $1::uuid
`,
			userID,
		)
	}

	return firstErr
}

// -----------------------------------------------------------------------------
// OTP fixture operations
// -----------------------------------------------------------------------------

func (f *authPersistenceIntegrationFixture) databaseNow(
	t *testing.T,
) time.Time {
	t.Helper()

	var now time.Time

	if err := f.pool.QueryRow(
		f.ctx,
		`SELECT clock_timestamp()`,
	).Scan(&now); err != nil {
		t.Fatalf("read PostgreSQL clock: %v", err)
	}

	return now.UTC()
}

func (f *authPersistenceIntegrationFixture) buildInitialOTP(
	t *testing.T,
	purpose domainotp.Purpose,
	email string,
	userID string,
) (
	domainotp.Challenge,
	domainotp.Delivery,
	[]byte,
) {
	t.Helper()

	now := f.databaseNow(t)

	challengeID := newAuthPersistenceTestUUID(t)
	deliveryID := newAuthPersistenceTestUUID(t)

	f.challengeIDs = append(f.challengeIDs, challengeID)

	digest := authPersistenceTestDigest(
		"otp-initial:" + challengeID,
	)

	challenge := domainotp.Challenge{
		ID:             challengeID,
		Purpose:        purpose,
		Email:          email,
		UserID:         userID,
		Status:         domainotp.StatusDeliveryPending,
		AttemptCount:   0,
		ResendCount:    0,
		CodeGeneration: 1,
		CreatedAt:      now,
		UpdatedAt:      now,
	}

	delivery := domainotp.Delivery{
		ID:          deliveryID,
		ChallengeID: challengeID,

		Kind:       domainotp.DeliveryInitial,
		Status:     domainotp.DeliveryQueued,
		Generation: 1,

		ExpectedStatus:     domainotp.StatusDeliveryPending,
		ExpectedGeneration: 1,

		CodeDigest: append([]byte(nil), digest...),

		EncryptedCode: authPersistenceTestEncryptedCode(),

		AvailableAt: now,
		CreatedAt:   now,
		UpdatedAt:   now,
	}

	return challenge, delivery, digest
}

func (f *authPersistenceIntegrationFixture) createInitialOTP(
	t *testing.T,
	purpose domainotp.Purpose,
	email string,
	userID string,
) (string, []byte) {
	t.Helper()

	challenge, delivery, digest := f.buildInitialOTP(
		t,
		purpose,
		email,
		userID,
	)

	if err := f.otpChallenges.CreateWithInitialDelivery(
		f.ctx,
		challenge,
		delivery,
			nil,
	); err != nil {
		t.Fatalf("create initial OTP challenge and delivery: %v", err)
	}

	return challenge.ID, digest
}

func (f *authPersistenceIntegrationFixture) claimDelivery(
	t *testing.T,
	expectedChallengeID string,
) domainotp.DeliveryJob {
	t.Helper()

	job, claimed, err := f.otpDeliveries.ClaimNextDelivery(
		f.ctx,
		f.databaseNow(t),
		authPersistenceTestLeaseDuration,
	)
	if err != nil {
		t.Fatalf("claim OTP delivery: %v", err)
	}

	if !claimed {
		t.Fatal("expected an available OTP delivery, but none was claimed")
	}

	if job.ChallengeID != expectedChallengeID {
		t.Fatalf(
			"claimed challenge %q, want %q",
			job.ChallengeID,
			expectedChallengeID,
		)
	}

	return job
}

func (f *authPersistenceIntegrationFixture) completeDelivery(
	t *testing.T,
	job domainotp.DeliveryJob,
	ttl time.Duration,
) {
	t.Helper()

	sentAt := f.databaseNow(t)

	if err := f.otpDeliveries.CompleteDelivery(
		f.ctx,
		domainotp.DeliveryCompletion{
			DeliveryID: job.ID,
			LeaseToken: job.LeaseToken,
			SentAt:     sentAt,
			ExpiresAt:  sentAt.Add(ttl),
		},
	); err != nil {
		t.Fatalf("complete OTP delivery: %v", err)
	}
}

func (f *authPersistenceIntegrationFixture) createAndVerifyOTP(
	t *testing.T,
	purpose domainotp.Purpose,
	email string,
	userID string,
	ttl time.Duration,
) (string, []byte, time.Time) {
	t.Helper()

	challengeID, digest := f.createInitialOTP(
		t,
		purpose,
		email,
		userID,
	)

	job := f.claimDelivery(t, challengeID)
	f.completeDelivery(t, job, ttl)

	verifiedAt := f.databaseNow(t)

	if err := f.otpChallenges.MarkVerified(
		f.ctx,
		challengeID,
		1,
		digest,
		verifiedAt,
	); err != nil {
		t.Fatalf("verify OTP challenge: %v", err)
	}

	return challengeID, digest, verifiedAt
}

// -----------------------------------------------------------------------------
// Registration fixtures
// -----------------------------------------------------------------------------

func (f *authPersistenceIntegrationFixture) createRegistrationGrant(
	t *testing.T,
	email string,
	ttl time.Duration,
) (
	domainregistration.Grant,
	appauth.CreateRegistrationGrantCommand,
	time.Time,
) {
	t.Helper()

	challengeID, _, verifiedAt := f.createAndVerifyOTP(
		t,
		domainotp.PurposeRegistration,
		email,
		"",
		authPersistenceTestOTPValidity,
	)

	issuedAt := f.databaseNow(t)
	grantID := newAuthPersistenceTestUUID(t)

	command := appauth.CreateRegistrationGrantCommand{
		ID:          grantID,
		ChallengeID: challengeID,
		Digest: authPersistenceTestDigest(
			"registration-grant:" + grantID,
		),
		IssuedAt:  issuedAt,
		ExpiresAt: issuedAt.Add(ttl),
	}

	grant, err := f.registrationGrants.CreateFromVerifiedChallenge(
		f.ctx,
		command,
	)
	if err != nil {
		t.Fatalf("create Registration Grant: %v", err)
	}

	return grant, command, verifiedAt
}

func (f *authPersistenceIntegrationFixture) createRegisteredUser(
	t *testing.T,
) (string, string, string) {
	t.Helper()

	email := newAuthPersistenceIntegrationEmail(t)
	username := newAuthPersistenceTestUsername(t)

	grant, _, verifiedAt := f.createRegistrationGrant(
		t,
		email,
		authPersistenceTestGrantValidity,
	)

	user, err := f.registrations.CreateWithGrant(
		f.ctx,
		appauth.CreateRegisteredAccountCommand{
			Username:        username,
			Email:           email,
			PasswordHash:    "test-only-password-hash",
			EmailVerifiedAt: verifiedAt,
			Grant: appauth.RegistrationGrantAuthorization{
				GrantID:   grant.ID,
				Email:     grant.Email,
				Digest:    append([]byte(nil), grant.Digest...),
				ExpiresAt: grant.ExpiresAt,
			},
		},
	)
	if err != nil {
		t.Fatalf("create registered account fixture: %v", err)
	}

	f.userIDs = append(f.userIDs, user.ID)

	return user.ID, email, username
}

func (f *authPersistenceIntegrationFixture) registrationGrantState(
	t *testing.T,
	grantID string,
) (string, bool) {
	t.Helper()

	var (
		status     string
		digestNull bool
	)

	err := f.pool.QueryRow(
		f.ctx,
		`
SELECT
	status,
	grant_digest IS NULL
FROM public.auth_registration_grants
WHERE id = $1::uuid
`,
		grantID,
	).Scan(
		&status,
		&digestNull,
	)
	if err != nil {
		t.Fatalf("read Registration Grant state: %v", err)
	}

	return status, digestNull
}

// -----------------------------------------------------------------------------
// Account recovery fixtures
// -----------------------------------------------------------------------------

func (f *authPersistenceIntegrationFixture) createRecoveryGrant(
	t *testing.T,
	userID string,
	email string,
	ttl time.Duration,
) (
	domainrecovery.Grant,
	appauth.CreateAccountRecoveryGrantCommand,
) {
	t.Helper()

	challengeID, _, _ := f.createAndVerifyOTP(
		t,
		domainotp.PurposeAccountRecovery,
		email,
		userID,
		authPersistenceTestOTPValidity,
	)

	issuedAt := f.databaseNow(t)
	grantID := newAuthPersistenceTestUUID(t)

	command := appauth.CreateAccountRecoveryGrantCommand{
		ID:          grantID,
		ChallengeID: challengeID,
		Digest: authPersistenceTestDigest(
			"account-recovery-grant:" + grantID,
		),
		IssuedAt:  issuedAt,
		ExpiresAt: issuedAt.Add(ttl),
	}

	grant, err := f.recoveryGrants.CreateFromVerifiedChallenge(
		f.ctx,
		command,
	)
	if err != nil {
		t.Fatalf("create Account Recovery Grant: %v", err)
	}

	return grant, command
}

func (f *authPersistenceIntegrationFixture) recoveryGrantState(
	t *testing.T,
	grantID string,
) (string, bool) {
	t.Helper()

	var (
		status     string
		digestNull bool
	)

	err := f.pool.QueryRow(
		f.ctx,
		`
SELECT
	status,
	grant_digest IS NULL
FROM public.auth_account_recovery_grants
WHERE id = $1::uuid
`,
		grantID,
	).Scan(
		&status,
		&digestNull,
	)
	if err != nil {
		t.Fatalf("read Account Recovery Grant state: %v", err)
	}

	return status, digestNull
}

// -----------------------------------------------------------------------------
// Shared test values
// -----------------------------------------------------------------------------

func newAuthPersistenceIntegrationEmail(t *testing.T) string {
	t.Helper()

	return fmt.Sprintf(
		"it-%s@example.com",
		newAuthPersistenceTestUUID(t),
	)
}

func authPersistenceTestDigest(value string) []byte {
	digest := sha256.Sum256([]byte(value))

	return append([]byte(nil), digest[:]...)
}

func authPersistenceTestEncryptedCode() domainotp.EncryptedCode {
	return domainotp.EncryptedCode{
		KeyID:      "integration-test-key-v1",
		Nonce:      []byte("123456789012"),
		Ciphertext: []byte("0123456789012345678901"),
	}
}


func TestAuthPersistenceIntegrationOTPMaxAttemptsCancelDeliveries(t *testing.T) {
	for _, deliveryState := range []string{"QUEUED", "PROCESSING"} {
		t.Run(deliveryState, func(t *testing.T) {
			f := newAuthPersistenceIntegrationFixture(t)
			email := newAuthPersistenceIntegrationEmail(t)
			challengeID, _ := f.createInitialOTP(t, domainotp.PurposeRegistration, email, "")

			initialJob := f.claimDelivery(t, challengeID)
			f.completeDelivery(t, initialJob, authPersistenceTestOTPValidity)

			challenge, err := f.otpChallenges.FindByID(f.ctx, challengeID)
			if err != nil {
				t.Fatalf("load pending OTP challenge: %v", err)
			}
			if challenge.Status != domainotp.StatusPending || len(challenge.CodeDigest) != 32 {
				t.Fatalf("challenge is not pending with active digest: status=%q digest_len=%d", challenge.Status, len(challenge.CodeDigest))
			}

			now := f.databaseNow(t)
			delivery := domainotp.Delivery{
				ID: newAuthPersistenceTestUUID(t),
				ChallengeID: challengeID,
				Kind: domainotp.DeliveryResend,
				Status: domainotp.DeliveryQueued,
				Generation: challenge.CodeGeneration + 1,
				ExpectedStatus: domainotp.StatusPending,
				ExpectedGeneration: challenge.CodeGeneration,
				ExpectedCodeDigest: append([]byte(nil), challenge.CodeDigest...),
				CodeDigest: authPersistenceTestDigest("otp-resend:" + challengeID),
				EncryptedCode: authPersistenceTestEncryptedCode(),
				AvailableAt: now,
				CreatedAt: now,
				UpdatedAt: now,
			}
			command := appauth.OTPResendCommand{
				ChallengeID: challengeID,
				ExpectedStatus: domainotp.StatusPending,
				ExpectedGeneration: challenge.CodeGeneration,
				ExpectedDigest: append([]byte(nil), challenge.CodeDigest...),
				Delivery: delivery,
				RequestedAt: challenge.LastSentAt.Add(time.Minute),
				ResendCooldown: 30 * time.Second,
				MaxResends: 2,
				MaxAttempts: 5,
				ResendWindow: time.Minute,
			}
			if err := f.otpChallenges.QueueResend(f.ctx, command); err != nil {
				t.Fatalf("queue resend delivery: %v", err)
			}

			var claimedJob domainotp.DeliveryJob
			if deliveryState == "PROCESSING" {
				claimedJob = f.claimDelivery(t, challengeID)
			}

			lockedAt := f.databaseNow(t)
			locked, err := f.otpChallenges.RecordFailedAttempt(
				f.ctx, challengeID, challenge.CodeGeneration, challenge.CodeDigest, 1,
				time.Minute,
				 time.Minute, lockedAt,
			)
			if err != nil {
				t.Fatalf("record failed OTP attempt: %v", err)
			}
			if !locked {
				t.Fatal("RecordFailedAttempt() locked = false, want true")
			}

			var status string
			var payloadCleared bool
			var leaseCleared bool
			err = f.pool.QueryRow(
				f.ctx,
				"SELECT status, code_digest IS NULL AND encryption_key_id IS NULL AND code_nonce IS NULL AND code_ciphertext IS NULL, locked_until IS NULL AND lease_token IS NULL FROM public.auth_email_otp_deliveries WHERE id = $1::uuid",
				delivery.ID,
			).Scan(&status, &payloadCleared, &leaseCleared)
			if err != nil {
				t.Fatalf("read cancelled OTP delivery: %v", err)
			}
			if status != string(domainotp.DeliveryCancelled) {
				t.Fatalf("delivery status = %q, want CANCELLED", status)
			}
			if !payloadCleared {
				t.Fatal("CANCELLED delivery retained OTP payload")
			}
			if !leaseCleared {
				t.Fatal("CANCELLED delivery retained worker lease")
			}

			if deliveryState == "QUEUED" {
				_, claimed, claimErr := f.otpDeliveries.ClaimNextDelivery(
					f.ctx, f.databaseNow(t).Add(time.Second), authPersistenceTestLeaseDuration,
				)
				if claimErr != nil {
					t.Fatalf("claim after challenge lock: %v", claimErr)
				}
				if claimed {
					t.Fatal("cancelled queued delivery was claimed")
				}
			} else {
				err := f.otpDeliveries.CompleteDelivery(f.ctx, domainotp.DeliveryCompletion{
					DeliveryID: claimedJob.ID,
					LeaseToken: claimedJob.LeaseToken,
					SentAt: lockedAt,
					ExpiresAt: lockedAt.Add(authPersistenceTestOTPValidity),
				})
				if !errors.Is(err, domainotp.ErrDeliveryLeaseConflict) {
					t.Fatalf("stale worker completion error = %v, want ErrDeliveryLeaseConflict", err)
				}
			}
		})
	}
}

func TestAuthPersistenceIntegrationRecoveryCredentialUpdate(t *testing.T) {
	f := newAuthPersistenceIntegrationFixture(t)
	userID, email, oldUsername := f.createRegisteredUser(t)
	grant, _ := f.createRecoveryGrant(t, userID, email, authPersistenceTestGrantValidity)

	sessionID := newAuthPersistenceTestUUID(t)
	familyID := newAuthPersistenceTestUUID(t)
	_, err := f.pool.Exec(
		f.ctx,
		"INSERT INTO public.refresh_sessions (id, user_id, family_id, generation, token_hash) VALUES ($1::uuid, $2::uuid, $3::uuid, 0, $4)",
		sessionID, userID, familyID, authPersistenceTestDigest("recovery-session:"+sessionID),
	)
	if err != nil {
		t.Fatalf("create active refresh session fixture: %v", err)
	}

	newUsername := newAuthPersistenceTestUsername(t)
	newPasswordHash := "test-only-updated-password-hash"
	authorization := appauth.AccountRecoveryGrantAuthorization{
		GrantID: grant.ID,
		UserID: userID,
		Email: email,
		Digest: append([]byte(nil), grant.Digest...),
		ExpiresAt: grant.ExpiresAt,
	}
	updated, err := NewRecoveryAccountRepository(f.pool).ApplyCredentialChanges(
		f.ctx,
		appauth.RecoveryCredentialUpdate{
			Authorization: authorization,
			NewUsername: &newUsername,
			NewPasswordHash: &newPasswordHash,
		},
	)
	if err != nil {
		t.Fatalf("apply recovery credential changes: %v", err)
	}
	if updated.Username != newUsername || updated.Username == oldUsername {
		t.Fatalf("updated username = %q, old username = %q", updated.Username, oldUsername)
	}

	var usernameChangedNotifications, passwordChangedNotifications int
	if err := f.pool.QueryRow(f.ctx, `
SELECT COUNT(*)
FROM public.user_notifications
WHERE recipient_user_id = $1::uuid
  AND event_type = 'USERNAME_CHANGED'
`, userID).Scan(&usernameChangedNotifications); err != nil {
		t.Fatalf("count recovery username-change notifications: %v", err)
	}
	if err := f.pool.QueryRow(f.ctx, `
SELECT COUNT(*)
FROM public.user_notifications
WHERE recipient_user_id = $1::uuid
  AND event_type = 'PASSWORD_CHANGED'
`, userID).Scan(&passwordChangedNotifications); err != nil {
		t.Fatalf("count recovery password-change notifications: %v", err)
	}
	if usernameChangedNotifications != 1 || passwordChangedNotifications != 1 {
		t.Fatalf("recovery notifications username=%d password=%d, want 1 each",
			usernameChangedNotifications, passwordChangedNotifications)
	}

	var storedPasswordHash string
	if err := f.pool.QueryRow(f.ctx,
		"SELECT password_hash FROM public.users WHERE id = $1::uuid", userID,
	).Scan(&storedPasswordHash); err != nil {
		t.Fatalf("read updated password hash: %v", err)
	}
	if storedPasswordHash != newPasswordHash {
		t.Fatal("password hash was not updated")
	}

	grantStatus, grantDigestCleared := f.recoveryGrantState(t, grant.ID)
	if grantStatus != "CONSUMED" || !grantDigestCleared {
		t.Fatalf("recovery grant state = %q digest_cleared=%t, want CONSUMED and cleared", grantStatus, grantDigestCleared)
	}

	var sessionRevoked bool
	if err := f.pool.QueryRow(f.ctx,
		"SELECT revoked_at IS NOT NULL AND revocation_reason = 'SECURITY' FROM public.refresh_sessions WHERE id = $1::uuid",
		sessionID,
	).Scan(&sessionRevoked); err != nil {
		t.Fatalf("read refresh session revocation: %v", err)
	}
	if !sessionRevoked {
		t.Fatal("password recovery did not revoke the active refresh session")
	}
}


// TestAuthPersistenceIntegrationExpiredResendLeaseActive ensures a resend
// for an expired challenge remains eligible for SMTP after QueueResend moves
// the challenge from EXPIRED to DELIVERY_PENDING.
func TestAuthPersistenceIntegrationExpiredResendLeaseActive(t *testing.T) {
	f := newAuthPersistenceIntegrationFixture(t)
	email := newAuthPersistenceIntegrationEmail(t)
	challengeID, _ := f.createInitialOTP(
		t,
		domainotp.PurposeRegistration,
		email,
		"",
	)

	initialJob := f.claimDelivery(t, challengeID)
	f.completeDelivery(t, initialJob, 50*time.Millisecond)
	time.Sleep(80 * time.Millisecond)

	if err := f.otpChallenges.MarkExpired(
		f.ctx,
		challengeID,
		1,
		f.databaseNow(t),
	); err != nil {
		t.Fatalf("mark OTP challenge expired: %v", err)
	}

	expired, err := f.otpChallenges.FindByID(f.ctx, challengeID)
	if err != nil {
		t.Fatalf("load expired challenge: %v", err)
	}
	if expired.Status != domainotp.StatusExpired || len(expired.CodeDigest) != 0 {
		t.Fatalf("expired challenge state = %q digest_len=%d", expired.Status, len(expired.CodeDigest))
	}

	now := f.databaseNow(t)
	newDigest := authPersistenceTestDigest("expired-resend:" + challengeID)
	delivery := domainotp.Delivery{
		ID:                 newAuthPersistenceTestUUID(t),
		ChallengeID:        challengeID,
		Kind:               domainotp.DeliveryResend,
		Status:             domainotp.DeliveryQueued,
		Generation:         expired.CodeGeneration + 1,
		ExpectedStatus:     domainotp.StatusExpired,
		ExpectedGeneration: expired.CodeGeneration,
		ExpectedCodeDigest: nil,
		CodeDigest:         newDigest,
		EncryptedCode:      authPersistenceTestEncryptedCode(),
		AvailableAt:        now,
		CreatedAt:          now,
		UpdatedAt:          now,
	}
	if err := f.otpChallenges.QueueResend(
		f.ctx,
		appauth.OTPResendCommand{
			ChallengeID:        challengeID,
			ExpectedStatus:     domainotp.StatusExpired,
			ExpectedGeneration: expired.CodeGeneration,
			ExpectedDigest:     nil,
			Delivery:           delivery,
			RequestedAt:        now,
			ResendCooldown:     time.Millisecond,
			MaxResends:         2,
			MaxAttempts:        5,
				ResendWindow: time.Minute,
		},
	); err != nil {
		t.Fatalf("queue resend for expired OTP: %v", err)
	}

	job := f.claimDelivery(t, challengeID)
	if job.ExpectedStatus != domainotp.StatusExpired {
		t.Fatalf("claimed delivery expected status = %q, want EXPIRED", job.ExpectedStatus)
	}
	active, err := f.otpDeliveries.IsDeliveryClaimActive(
		f.ctx,
		job.ID,
		job.LeaseToken,
	)
	if err != nil {
		t.Fatalf("validate claimed expired-resend lease: %v", err)
	}
	if !active {
		t.Fatal("expired challenge resend lease is inactive before SMTP")
	}

	f.completeDelivery(t, job, authPersistenceTestOTPValidity)
	updated, err := f.otpChallenges.FindByID(f.ctx, challengeID)
	if err != nil {
		t.Fatalf("reload resent challenge: %v", err)
	}
	if updated.Status != domainotp.StatusPending {
		t.Fatalf("resent challenge status = %q, want PENDING", updated.Status)
	}
	if updated.CodeGeneration != expired.CodeGeneration+1 {
		t.Fatalf("resent generation = %d, want %d", updated.CodeGeneration, expired.CodeGeneration+1)
	}
	if !bytes.Equal(updated.CodeDigest, newDigest) {
		t.Fatal("expired resend did not activate the queued OTP digest")
	}
}

func TestAuthPersistenceIntegrationUsernameChangeCooldown(t *testing.T) {
	f := newAuthPersistenceIntegrationFixture(t)
	userID, email, _ := f.createRegisteredUser(t)

	changedAt := f.databaseNow(t).Add(-13 * 24 * time.Hour)
	if _, err := f.pool.Exec(
		f.ctx,
		`UPDATE public.users SET username_last_changed_at = $2 WHERE id = $1::uuid`,
		userID,
		changedAt,
	); err != nil {
		t.Fatalf("seed previous username change timestamp: %v", err)
	}

	grant, _ := f.createRecoveryGrant(
		t,
		userID,
		email,
		authPersistenceTestGrantValidity,
	)
	newUsername := newAuthPersistenceTestUsername(t)
	_, err := NewRecoveryAccountRepository(f.pool).ApplyCredentialChanges(
		f.ctx,
		appauth.RecoveryCredentialUpdate{
			Authorization: appauth.AccountRecoveryGrantAuthorization{
				GrantID:   grant.ID,
				UserID:    userID,
				Email:     email,
				Digest:    append([]byte(nil), grant.Digest...),
				ExpiresAt: grant.ExpiresAt,
			},
			NewUsername: &newUsername,
		},
	)

	var cooldown *domainrecovery.UsernameCooldownError
	if !errors.As(err, &cooldown) {
		t.Fatalf("username update error = %v, want UsernameCooldownError", err)
	}
	if cooldown.NextAvailableAt.IsZero() || cooldown.ServerNow.IsZero() {
		t.Fatalf("cooldown metadata is incomplete: %#v", cooldown)
	}
	if !cooldown.NextAvailableAt.After(cooldown.ServerNow) {
		t.Fatalf("next available time %s must be after database time %s",
			cooldown.NextAvailableAt, cooldown.ServerNow)
	}

	grantStatus, digestCleared := f.recoveryGrantState(t, grant.ID)
	if grantStatus != "ACTIVE" || digestCleared {
		t.Fatalf("recovery grant changed despite rejected cooldown: status=%q digest_cleared=%t",
			grantStatus, digestCleared)
	}
}
