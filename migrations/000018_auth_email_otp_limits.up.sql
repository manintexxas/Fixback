BEGIN;
CREATE TABLE public.auth_email_otp_limits (
    purpose VARCHAR(24) NOT NULL,
    email TEXT NOT NULL,
    resend_count INTEGER NOT NULL DEFAULT 0,
    resend_window_started_at TIMESTAMPTZ NULL,
    last_sent_at TIMESTAMPTZ NULL,
    verification_fail_count INTEGER NOT NULL DEFAULT 0,
    verification_window_started_at TIMESTAMPTZ NULL,
    verification_blocked_until TIMESTAMPTZ NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT auth_email_otp_limits_pk PRIMARY KEY (purpose, email),
    CONSTRAINT auth_email_otp_limits_purpose_chk CHECK (purpose IN ('REGISTRATION', 'ACCOUNT_RECOVERY')),
    CONSTRAINT auth_email_otp_limits_email_chk CHECK (
        email <> '' AND email = BTRIM(email) AND CHAR_LENGTH(email) <= 254
        AND email COLLATE "C" = LOWER(email COLLATE "C")
    ),
    CONSTRAINT auth_email_otp_limits_resend_count_chk CHECK (resend_count >= 0),
    CONSTRAINT auth_email_otp_limits_verification_fail_count_chk CHECK (verification_fail_count >= 0)
);
COMMENT ON TABLE public.auth_email_otp_limits IS
    'Identity-scoped OTP resend and verification limits. Independent of challenge lifecycle.';
COMMENT ON COLUMN public.auth_email_otp_limits.last_sent_at IS
    'Latest successfully delivered OTP timestamp, shared across challenges for the same purpose and email.';
COMMENT ON COLUMN public.auth_email_otp_limits.verification_blocked_until IS
    'OTP verification block deadline retained when a challenge is replaced.';
COMMIT;
