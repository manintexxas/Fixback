# Authentication Flow Architecture

Status: Implemented on `main` (December 16, 2026)
Scope: Flutter authentication presentation, API coordination, and test-only debug fixtures.

The original document described a presentation-only refactor. The current implementation also connects Login, Sign Up, and Forgot Account to their production backend endpoints. Debug fixtures remain available for automated tests, but are not fallback providers in the running application flow.

## Architecture

The authentication feature is divided into three independent flows:

- `flows/login`: login form and login presentation.
- `flows/registration`: registration email, OTP, and account details layers.
- `flows/forgot_account`: account lookup, recovery OTP, and credential update layers.

The flow layers retain their own state and business transitions. They compose shared presentation primitives rather than sharing a single generic form.

## Shared presentation

`presentation/shared/widgets` owns presentation elements used by more than one flow:

- Auth fields, buttons, semantic field frames, and OTP input.
- Brand header, progress header, anchored dialogs, and floating notifications.
- Countdown, transition card, and ambient background.

`presentation/shared/validation/auth_validators.dart` centralizes common email syntax, username length, and password policy checks. Flow-specific constraints remain in their respective layers.

## Coordination and app entry

`presentation/coordinator/auth_coordinator.dart` coordinates transitions between Login, Registration, and Forgot Account.

`app/app_entry_point.dart` observes the existing `AuthController` session state and routes to either the Auth Coordinator or App Shell. `app/shell/app_shell.dart` is the authenticated workspace placeholder. `main.dart` remains the application bootstrap and continues to construct the production API client, repository, and controller.

Successful navigation contract:

| Flow | Successful destination |
| --- | --- |
| Login | App Entry Point observes signed-in state and shows App Shell |
| Sign Up | App Entry Point observes signed-in state and shows App Shell |
| Forgot Account | Clears recovery state and returns to Login |

## Production API coordination

The coordinator supplies real `AuthController` callbacks to the existing flow layers. Missing controller dependencies fail closed with an error; they do not trigger an OTP or account-creation fixture.

| Flow | API contract |
| --- | --- |
| Login | `POST /v1/auth/login`, including `remember_me` |
| Sign Up email | `POST /v1/auth/registration/start` |
| Sign Up OTP | `POST /v1/auth/registration/verify` |
| Sign Up resend | `POST /v1/auth/registration/resend` |
| Sign Up completion | `POST /v1/auth/registration/complete`, including the one-time registration grant |
| Forgot Account start | `POST /v1/auth/recovery/start` |
| Forgot Account OTP | `POST /v1/auth/recovery/verify` |
| Forgot Account resend | `POST /v1/auth/recovery/resend` |
| Forgot Account username | `POST /v1/auth/recovery/current-username` |
| Forgot Account credentials | `POST /v1/auth/recovery/credentials` |

Registration and recovery OTP challenges are delivered through the PostgreSQL delivery outbox and the separate OTP worker. Flutter distinguishes a queued/processing delivery from an SMTP-accepted delivery and never treats a debug code as an actual verification result.

### Remember Me

The existing Login checkbox is forwarded as `remember_me` to the API. Both choices use secure local refresh-session storage. The backend applies the configured absolute refresh-session expiry:

| Selection | Default refresh-session lifetime |
| --- | ---: |
| Off | 24 hours |
| On | 30 days |

Access-token expiry remains unchanged. Refresh-token rotation preserves the original absolute expiry. The Sign Up UI does not currently expose a Remember Me control, so newly registered accounts receive the standard 24-hour refresh-session lifetime.

## Test-only debug fixture

`presentation/debug/auth_debug_fixture.dart` remains available to automated fixture tests in `mobile/user/test`. Its deterministic credentials and OTP values are not used as fallback handlers by the application coordinator or the registration/recovery flow widgets. The Login, Sign Up, and Forgot Account application flows call their real controller/repository methods.

## Cleanup policy

Old widget/page files are removed only after all consumers have been migrated. Production networking, database behavior, secure-storage schema, design tokens, and visual interaction contracts are not changed by this refactor.

## Verification status

Before merging, run `dart format`, `flutter analyze`, and `flutter test` from `mobile/user`. Also verify the Login and Sign Up success transitions, Forgot Account return-to-Login transition, and light/dark layouts on a Flutter-enabled environment.
