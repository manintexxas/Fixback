# FIXBACK Authentication Frontend/Backend Integration

This document describes the user authentication flow wired through the Flutter app, HTTP API, PostgreSQL persistence, and OTP delivery worker.

## Sign In

Flutter sends:

`POST /v1/auth/login`

```json
{
  "username": "example_user",
  "password": "<user password>",
  "remember_me": false
}
```

The login checkbox is passed to the API as `remember_me`. Both choices use the same secure local session storage. The choice controls the server-side absolute refresh-session expiry:

| Remember Me | Default refresh-session lifetime |
| --- | ---: |
| Off | 24 hours |
| On | 30 days |

The access-token TTL is unchanged. Refresh-token rotation carries forward the original session expiry; it does not extend the session lifetime. Expired refresh sessions are rejected by the backend and marked `EXPIRED` in PostgreSQL.

Environment overrides:

- `AUTH_SESSION_TTL=24h`
- `AUTH_REMEMBER_ME_SESSION_TTL=720h`

## Sign Up

The registration flow uses the following endpoints:

| UI step | Request | Purpose |
| --- | --- | --- |
| Email | `POST /v1/auth/registration/start` | Check email availability, create/reuse an OTP challenge, and queue the first delivery |
| OTP verification | `POST /v1/auth/registration/verify` | Verify the six-digit code and issue a short-lived registration grant |
| Resend | `POST /v1/auth/registration/resend` | Request a resend or requeue a failed delivery |
| Create account | `POST /v1/auth/registration/complete` | Consume the grant, create the account, and create an authenticated session |

The complete request is:

```json
{
  "email": "new-user@example.com",
  "registration_grant": "<grant returned by verification>",
  "username": "new_user",
  "password": "<user password>",
  "remember_me": false
}
```

Sign Up currently uses the standard 24-hour refresh-session lifetime because the approved registration UI does not include a Remember Me control.

The registration grant is short-lived and has a dedicated HMAC key. It is not interchangeable with the account-recovery grant.

## Forgot Account

Forgot Account uses the existing recovery API:

- `POST /v1/auth/recovery/start`
- `POST /v1/auth/recovery/verify`
- `POST /v1/auth/recovery/resend`
- `POST /v1/auth/recovery/current-username`
- `POST /v1/auth/recovery/credentials`

The Flutter coordinator passes real controller callbacks to each layer. The application flow does not fall back to debug OTP fixtures when a backend callback is missing.

## OTP Delivery

The API does not send email synchronously. Starting or resending a challenge creates an encrypted delivery-outbox record. The OTP delivery worker claims the record and sends it through the configured SMTP adapter.

A queued or processing delivery is not proof that the email has reached the recipient's inbox. The UI distinguishes a delivery still in progress from a completed send state. The worker must be running and SMTP must be configured to validate actual email delivery.

## Required Registration Secret

The API requires a distinct environment variable:

`AUTH_REGISTRATION_GRANT_HMAC_KEY`

It must be standard Base64 encoding of at least 32 random bytes and must not reuse any other authentication secret.

Generate a fresh value in PowerShell without printing it into terminal history:

```powershell
$rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
$bytes = New-Object byte[] 32
$rng.GetBytes($bytes)
$value = [Convert]::ToBase64String($bytes)
Set-Clipboard $value
$rng.Dispose()
Write-Output "A new 32-byte Base64 secret has been copied to the clipboard."
```

Paste the copied value into the local root `.env` file:

```dotenv
AUTH_REGISTRATION_GRANT_HMAC_KEY=<paste copied value here>
AUTH_REGISTRATION_GRANT_TTL=10m
AUTH_SESSION_TTL=24h
AUTH_REMEMBER_ME_SESSION_TTL=720h
```

Do not commit `.env` and do not send the secret through chat.

## Database

Migration `000017_refresh_session_expiry` adds an absolute `expires_at` to refresh sessions. Existing sessions receive a bounded 24-hour expiry from migration time. Refresh rotation preserves that timestamp.
