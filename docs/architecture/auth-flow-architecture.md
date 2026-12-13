# Authentication Flow Architecture

Status: Implemented in `refactor/auth-flow-isolation`
Scope: Flutter user application authentication presentation and debug fixtures.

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

## Universal debug fixture

`presentation/debug/auth_debug_fixture.dart` is the only UI debug fixture. It is guarded by `kDebugMode`, is deterministic, and keeps Registration and Recovery OTP counters separate.

### Login identifiers

| Identifier | Password | Result |
| --- | --- | --- |
| `success` or `success@fixback.test` | `Fixback123!` | Successful debug login |
| `invalid_password` | Any | Generic invalid credentials |
| `not_found` | Any | Generic invalid credentials |
| `rate_limit` | Any | Rate limited |
| `timeout` | Any | Request timeout |
| `server_error` | Any | Server error |

The same identifiers can be used with the `@fixback.test` suffix, except the exact values are always compared after lowercase normalization.

### Registration email scenarios

| Email / input | Result |
| --- | --- |
| `available@fixback.test` | Available |
| `already-used@fixback.test` or `email_used@fixback.test` | Email already used |
| `invalid-format` or `invalid_format@fixback.test` | Invalid format |
| `qa@invalid-domain.test` | Invalid domain |
| `rate_limit@fixback.test` | Rate limited |
| `registration_timeout@fixback.test` | Timeout |
| `registration_server_error@fixback.test` | Server error |

### OTP scenarios

| Code | Result |
| --- | --- |
| `123456` | Verified |
| `000000` | Expired |
| Any other six-digit code | Invalid; repeated failures trigger rate limiting |
| `otp_timeout@fixback.test` at the OTP layer | Timeout |
| `otp_server_error@fixback.test` at the OTP layer | Server error |
| `otp_rate_limit@fixback.test` at the OTP layer | Rate limited |

Resend succeeds twice per flow and then triggers a cooldown. Registration and Recovery use independent counters.

### Recovery scenarios

| Email | Result |
| --- | --- |
| `recovery@fixback.test` | Account found |
| `recovery_not_found@fixback.test` or `not-found@fixback.test` | Account not found |
| `recovery_rate_limit@fixback.test` | Rate limited |
| `recovery_timeout@fixback.test` | Timeout |
| `recovery_server_error@fixback.test` | Server error |

A successful Recovery OTP returns the development-only grant `debug-recovery-grant`. The current fixture username starts as `fixback_demo`.

### Layer 3 credential scenarios

- `taken_user`: username already taken.
- `blocked_user`: username rejected.
- `Rejected1!`: password update rejected.
- Other valid updates succeed in fixture memory only.

### Debug session boundary

A successful debug Login or Sign Up creates an in-memory `AuthSession` marked as a debug fixture. The marker is not serialized to secure storage. Debug logout clears the in-memory session without calling the production logout endpoint. Normal identifiers continue through the production `AuthRepository`.

## Cleanup policy

Old widget/page files are removed only after all consumers have been migrated. Production networking, database behavior, secure-storage schema, design tokens, and visual interaction contracts are not changed by this refactor.

## Verification status

The repository changes were prepared through the GitHub API. Local `dart format`, `flutter analyze`, and widget tests require a Flutter SDK and have not been executed in this environment. They must be run in CI or a Flutter-enabled development environment before merging.
