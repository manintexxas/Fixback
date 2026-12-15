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


## Local Windows smoke test

Run all commands from the repository root. The API and OTP worker must run in separate terminals.

### Apply the new session-expiry migration

If migrations `000001` through `000016` have already been applied to the local database, apply only migration `000017`. This migration is not idempotent and must not be applied twice.

```powershell
$line = Get-Content .env | Where-Object { $_ -match '^DATABASE_URL=' } | Select-Object -Last 1
if (-not $line) { throw 'DATABASE_URL was not found in .env' }
$databaseUrl = ($line -replace '^DATABASE_URL=', '').Trim().Trim('"').Trim("'")
psql $databaseUrl --set ON_ERROR_STOP=1 --file .\migrations\000017_refresh_session_expiry.up.sql
if ($LASTEXITCODE -ne 0) { throw 'Migration 000017 failed.' }
```

For a brand-new local database, apply all up migrations in filename order instead:

```powershell
$line = Get-Content .env | Where-Object { $_ -match '^DATABASE_URL=' } | Select-Object -Last 1
if (-not $line) { throw 'DATABASE_URL was not found in .env' }
$databaseUrl = ($line -replace '^DATABASE_URL=', '').Trim().Trim('"').Trim("'")
Get-ChildItem .\migrations\*.up.sql | Sort-Object Name | ForEach-Object {
    Write-Host "Applying $($_.Name)"
    psql $databaseUrl --set ON_ERROR_STOP=1 --file $_.FullName
    if ($LASTEXITCODE -ne 0) { throw "Migration failed: $($_.Name)" }
}
```

### Start API and OTP worker

Terminal 1:

```powershell
go run ./cmd/api
```

Terminal 2:

```powershell
go run ./cmd/worker
```

Both processes load the root `.env`. The worker must remain running while the OTP challenge is delivered.

### Expected signup request sequence

When testing through the app, the backend should receive these requests in order:

1. `POST /v1/auth/registration/start` after a syntactically valid email is submitted.
2. The worker processes the queued OTP delivery. The app can then verify the six-digit code with `POST /v1/auth/registration/verify`.
3. `POST /v1/auth/registration/complete` after username/password validation and submission.

A successful `start` response means the challenge and outbox delivery were queued, not that SMTP has delivered the email. A worker delivery status of `SENT` means the SMTP server accepted the message. Check the mailbox's spam folder and the provider's delivery logs as well.

### Remember Me verification

Sign in once with Remember Me OFF and once with it ON. Both sessions are securely persisted by Flutter. The server should store refresh-session lifetimes of 24 hours and 30 days respectively by default. The access token continues to expire after 15 minutes in both cases.
