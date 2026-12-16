# FIXBACK: Forgot Account & Account Recovery E2E

**Status implementasi:** backend, HTTP API, SMTP adapter, outbox worker, dan Flutter API fetching telah ditambahkan ke `main`. Automated E2E/integration tests dan GitHub Actions workflow juga telah ditambahkan. Fitur baru dinyatakan **E2E PASS** hanya setelah hasil workflow pada commit terbaru berstatus sukses dan smoke test SMTP provider berjalan.

**Batas UI:** desain Forgot Account dan Recovery sudah tersedia. Implementasi Flutter hanya menghubungkan komponen existing ke API dan memetakan response ke state/notifikasi existing. Tidak ada redesign layar, modal, layout, warna, typography, atau animasi.

---

## 1. Tujuan

Menyelesaikan alur pemulihan akun dari Flutter sampai database dan login kembali:

1. User memasukkan email.
2. Backend mencari akun yang aktif dan email-nya terverifikasi.
3. Backend membuat OTP challenge dan delivery outbox.
4. Worker mengambil pekerjaan outbox dan mengirim OTP melalui SMTP.
5. User memasukkan OTP.
6. Backend memverifikasi OTP dan menerbitkan recovery grant.
7. Flutter memuat username saat ini memakai grant.
8. User menyimpan perubahan username dan/atau password.
9. Backend mengubah kredensial secara atomik, mengonsumsi grant, dan mencabut refresh session jika password berubah.
10. User dapat login dengan kredensial yang baru.

Validasi OTP, grant, username, password, dan perubahan database merupakan tanggung jawab backend. Flutter hanya mengirim request dan menampilkan hasilnya.

## 2. Baseline dan penggunaan migration

Audit awal dilakukan pada `main`, commit `c9ad48de6fc1b54ea7562dfa3added943cb4158b`.

Fondasi persistence sudah tersedia dalam migration `000011` sampai `000016`:

- OTP challenge untuk registration dan account recovery.
- OTP delivery outbox.
- Registration grant dan account recovery grant.
- HMAC OTP digest dan encrypted delivery payload.
- Lease worker, retry metadata, dan pembersihan payload pada state terminal.

Gap yang ditutup adalah orchestration recovery yang belum tersambung ke HTTP, bootstrap service recovery, SMTP/worker runtime, dan Flutter Forgot Account yang masih menggunakan debug fixture.

**Tidak ada migration baru.** Implementasi menggunakan schema dari migration `000011` sampai `000016`. Migration `000001` juga menunjukkan database project membutuhkan PostgreSQL 18+ dan PostGIS. Workflow CI menggunakan `postgis/postgis:18-3.7` agar schema dapat dibuat dalam database sementara.

## 3. Arsitektur dan alasan keputusan

### 3.1 HTTP handler tidak mengirim email secara langsung

Endpoint hanya membuat atau melanjutkan OTP challenge dan memasukkan delivery ke outbox PostgreSQL. Worker terpisah mengklaim pekerjaan dengan lease, mendekripsi OTP, dan mengirim melalui SMTP.

Ini memisahkan latensi SMTP dari request pengguna dan memungkinkan retry setelah kegagalan worker.

### 3.2 OTP hanya aktif setelah SMTP menerima email

Saat challenge dibuat, statusnya `DELIVERY_PENDING`. OTP belum dianggap aktif dan countdown expiry belum dimulai. Setelah SMTP menerima pesan dan worker menyelesaikan delivery, repository mengaktifkan digest dan expiry.

Delivery menggunakan pola at-least-once. Jika SMTP sudah menerima email tetapi worker mati sebelum mencatat completion, pesan dapat terkirim ulang setelah lease berakhir. Exactly-once tidak dijamin oleh SMTP.

### 3.3 Lease divalidasi tepat sebelum SMTP

Worker tidak hanya mengandalkan saat claim. Ia memeriksa kembali lease dan state challenge sebelum mengirim. Ini mencegah worker lama mengirim OTP setelah challenge dikunci atau delivery dibatalkan.

Untuk resend challenge yang kedaluwarsa, repository mengubah challenge `EXPIRED` menjadi `DELIVERY_PENDING`. Pemeriksaan lease mengizinkan pasangan status tersebut hanya untuk delivery `RESEND` dengan expected status `EXPIRED`. Tanpa pengecualian terikat ini, resend atas OTP kedaluwarsa akan selalu dianggap lease tidak aktif.

### 3.4 Tidak ada penerbitan grant berdasarkan email saja

Recovery grant hanya diterbitkan setelah OTP yang dikirim dalam request tersebut diverifikasi.

Jika proses berhenti setelah challenge menjadi `VERIFIED` tetapi sebelum recovery grant berhasil disampaikan, user harus memulai request recovery baru. Challenge `VERIFIED` sebelumnya dipindahkan menjadi `SUPERSEDED` dalam transaksi yang sama dengan pembuatan challenge baru.

Keputusan ini sengaja menghindari mekanisme “retry grant” yang dapat mengubah pengetahuan tentang alamat email menjadi kemampuan mengambil kembali grant. Setelah grant dikonsumsi, verifikasi ulang tanpa challenge OTP aktif juga ditolak.

### 3.5 Perubahan username/password satu transaksi

Grant pada migration `000014` dikonsumsi oleh trigger database saat kredensial berubah. Maka seluruh field yang berubah harus disubmit dalam satu request Save. Flutter existing memang mengirim semua perubahan yang valid melalui satu callback.

Apabila password berubah, semua refresh session aktif dicabut dengan alasan `SECURITY` dalam transaksi yang sama. Access JWT yang sudah terbit tetap dapat berlaku sampai TTL-nya habis sesuai desain token yang ada.

## 4. HTTP API

Semua endpoint menggunakan prefix `/v1/auth/recovery`.

| Method | Endpoint | Request body | Response utama |
|---|---|---|---|
| POST | `/start` | `{ "email": "..." }` | `account_found` dan state challenge |
| POST | `/resend` | `{ "email": "..." }` | State challenge/delivery dan timestamp cooldown |
| POST | `/verify` | `{ "email": "...", "code": "123456" }` | `recovery_grant`, `expires_at`, `server_now` |
| POST | `/current-username` | `{ "recovery_grant": "..." }` | Username saat ini |
| POST | `/credentials` | Grant serta kredensial yang berubah | `{ "updated": true }` |

Contoh update username dan password:

```json
{
  "recovery_grant": "<recovery-grant>",
  "new_username": "username_baru",
  "new_password": "NewRecovery123!"
}
```

Paling sedikit satu dari `new_username` dan `new_password` harus dikirim. Jangan pecah satu sesi Save menjadi dua request update. Recovery grant hanya berlaku satu kali untuk operasi perubahan kredensial.

### Mapping ke UI yang sudah ada

- Email tidak ditemukan: `account_found: false`, memakai modal “Account Not Found” existing.
- OTP salah: `invalid_otp`, memakai state invalid OTP existing.
- OTP/grant kedaluwarsa: state expired existing.
- Batas attempt/resend: HTTP 429 dan `retry_after_seconds`.
- Timeout/kegagalan server: floating notification existing.
- Cooldown awal memakai timestamp server jika tersedia, dengan konfigurasi cooldown sebagai fallback ketika delivery pertama belum selesai.
- Username dan password dikirim dari layer 3 melalui callback coordinator yang sudah ada.

## 5. File dibuat dan diubah

### Backend, application, dan HTTP

| File | Status | Implementasi | Mengapa |
|---|---|---|---|
| `internal/application/auth/account_recovery.go` | Baru | Orchestration start, resend, verify, grant, load username, update kredensial | Menempatkan aturan recovery di application layer, bukan handler. |
| `internal/infrastructure/persistence/postgres/recovery_account_repository.go` | Baru | Lookup akun aktif dan transaksi perubahan username/password | Menjaga operasi kredensial atomik dengan grant dan session revocation. |
| `internal/transport/http/handler/recovery.go` | Baru | Lima endpoint recovery, timeout, validasi request, mapping error | Menyediakan kontrak HTTP yang dikonsumsi UI existing. |
| `internal/application/auth/auth_challenge.go` | Diubah | Start ulang challenge VERIFIED, state cooldown, kontrak worker lease | Memungkinkan recovery restart dengan OTP baru tanpa grant bypass. |
| `internal/infrastructure/persistence/postgres/otp_challenge_repository.go` | Diubah | Supersede VERIFIED recovery challenge ketika challenge baru dibuat; batalkan delivery saat challenge terkunci | Menutup challenge lama secara atomik dan mencegah OTP terkirim setelah lock. |
| `internal/infrastructure/persistence/postgres/otp_delivery_repository.go` | Diubah | Validasi lease sebelum SMTP dan dukungan status EXPIRED → DELIVERY_PENDING untuk resend | Mencegah worker stale serta memperbaiki resend setelah OTP expired. |
| `internal/infrastructure/persistence/postgres/auth_persistence_integration_test.go` | Diubah | Regression test lockout/outbox, atomic credential update, dan expired resend lease | Membuktikan state persistence dan trigger database. |
| `internal/infrastructure/persistence/postgres/account_recovery_http_e2e_test.go` | Baru | E2E HTTP + PostgreSQL + worker + login setelah recovery | Menguji alur pengguna di atas repository nyata, bukan mock repository. |
| `internal/bootstrap/auth.go` | Diubah | Merakit OTP, grant, recovery service, handler, dan dependency login | Menyambungkan implementasi ke runtime API. |
| `cmd/api/main.go` | Diubah | Memuat konfigurasi recovery dan mendaftarkan route | Mengaktifkan endpoint recovery. |

### SMTP, worker, dan konfigurasi

| File | Status | Implementasi | Mengapa |
|---|---|---|---|
| `internal/infrastructure/email/smtp/sender.go` | Baru | SMTP sender, STARTTLS/implicit TLS, validasi recipient, klasifikasi error | Memisahkan transport email dari application logic. |
| `internal/infrastructure/email/smtp/sender_test.go` | Baru | SMTP protocol test lokal serta klasifikasi 4xx/5xx dan transport error | Memeriksa format email dan kebijakan retry transport. |
| `internal/application/auth/otp_delivery_worker.go` | Baru | Claim outbox, lease check, decrypt, send, retry, complete/fail | Mengirim OTP tanpa menahan HTTP request. |
| `internal/application/auth/otp_delivery_worker_test.go` | Baru | Tes sukses, retry temporary failure, permanent failure, lease hilang | Menguji state machine worker. |
| `internal/bootstrap/otp_worker.go` | Baru | Merakit repository, AES-GCM protector, SMTP sender, worker | Menjaga runtime composition di bootstrap. |
| `cmd/worker/main.go` | Diubah | Menjalankan worker terpisah dengan graceful shutdown | Memproses outbox saat aplikasi berjalan. |
| `internal/platform/config/auth.go` | Diubah | Memuat secret OTP, encryption, dan recovery grant | Memisahkan kunci antar-kegunaan. |
| `internal/platform/config/recovery.go` | Baru | TTL, limit OTP, lease, retry, dan SMTP config | Membuat kebijakan runtime dapat dikonfigurasi. |
| `.github/workflows/auth-recovery-e2e.yml` | Baru | CI Go/PostgreSQL, E2E integration, race detector, vet, Flutter analyze/test | Membuat hasil verifikasi dapat diperiksa pada commit GitHub. |

### Flutter

| File | Status | Implementasi | Mengapa |
|---|---|---|---|
| `mobile/user/lib/features/auth/data/recovery_models.dart` | Baru | Status hasil start, OTP verify, resend | Memisahkan kontrak API dari debug fixture. |
| `mobile/user/lib/features/auth/data/auth_repository.dart` | Diubah | Fetch start/resend/verify/current username/update credentials; constructor repository publik dan cooldown server | Menjadikan API sebagai sumber state recovery. |
| `mobile/user/lib/features/auth/application/auth_controller.dart` | Diubah | Meneruskan operasi recovery ke repository | Menjaga pemisahan presentation/application/data. |
| `mobile/user/lib/features/auth/presentation/coordinator/auth_coordinator.dart` | Diubah | Menyuntikkan callbacks API ke layer existing | UI tetap menggunakan komponen yang sudah dibuat. |
| `mobile/user/lib/features/auth/presentation/coordinator/auth_coordinator_forgot_account.dart` | Diubah | Menyimpan email, grant, cooldown, dan error notification | Menghubungkan respons server ke flow existing. |
| `mobile/user/lib/features/auth/presentation/flows/forgot_account/layer1/forgot_account_layer1_content.dart` | Diubah | Pemeriksaan email menggunakan API | Mengganti debug fixture pada mode aplikasi. |
| `mobile/user/lib/features/auth/presentation/flows/forgot_account/layer2/forgot_account_layer2_content.dart` | Diubah | Verify/resend memakai repository API dan cooldown dari coordinator | Menggunakan OTP backend, bukan kode fixture. |
| `mobile/user/lib/features/auth/presentation/debug/auth_debug_fixture.dart` | Diubah | Model hasil recovery diekspor dari data layer; fixture tetap untuk debug | Memisahkan tipe kontrak dari implementasi debug. |
| `mobile/user/test/auth_repository_recovery_test.dart` | Baru | Tes request, parsing response, cooldown timestamp, error dan credential endpoint | Memeriksa kontrak repository tanpa mengganti UI. |

**Tidak ada komponen visual Forgot Account/Recovery yang dibangun ulang.** Flutter tidak memutuskan apakah OTP atau grant valid.

## 6. Keamanan dan edge case yang ditangani

- OTP HMAC key, AES-GCM delivery key, JWT signing key, refresh token pepper, dan recovery grant HMAC key harus independen.
- OTP plaintext hanya berada di memori worker saat akan dikirim; database menyimpan HMAC digest dan encrypted delivery payload.
- Recovery grant terikat pada akun dan punya TTL.
- Challenge yang terkunci membatalkan delivery queued/processing di transaksi yang sama. Migration `000016` membersihkan payload pada state terminal.
- Worker memeriksa lease dan state challenge sebelum SMTP serta ketika completion.
- Resend dari challenge expired diizinkan melalui transisi yang eksplisit dan lease khusus.
- Grant tidak dapat diminta ulang hanya dengan email setelah OTP verified/consumed.
- Restart flow setelah challenge verified membuat challenge baru dan mensupersede challenge lama.
- Password di-hash dengan Argon2id existing.
- Password recovery mencabut refresh session aktif.
- Log tidak boleh memuat OTP, password, raw grant, atau payload email.

### Risiko/kebijakan yang masih perlu diputuskan

1. **Account enumeration:** `/start` mengembalikan `account_found` karena UI existing memiliki modal “Account Not Found”. Ini mengungkap apakah email terdaftar. Dipertahankan agar tidak mengubah desain; jika anti-enumeration wajib, kontrak UI harus diubah menjadi respons generik.
2. **Rate limit per IP:** limit attempt/resend per challenge ada, tetapi endpoint recovery belum mempunyai pembatasan source-IP khusus. Tambahkan pada gateway/WAF/Redis sebelum traffic publik.
3. **Username cooldown:** repository memperbarui `username_last_changed_at`, tetapi durasi cooldown belum ditetapkan dalam kontrak yang diaudit. Implementasi tidak mengarang durasi dan tidak menegakkan cooldown yang belum disepakati.
4. **Access JWT:** refresh session dicabut setelah password berubah. Access token yang sudah terbit masih dapat berlaku sampai TTL-nya habis menurut mekanisme stateless saat ini.
5. **SMTP at-least-once:** email dapat terkirim ulang bila SMTP sudah menerima pesan namun worker mati sebelum mencatat completion.
6. **SMTP provider:** test SMTP menggunakan local protocol server dan worker E2E menggunakan fake `OTPEmailSender`. TLS handshake serta kredensial provider produksi tetap perlu diuji melalui SMTP sandbox milik deployment.

## 7. Environment variable

API dan worker harus memakai database dan auth secrets yang konsisten. Worker memerlukan kunci enkripsi delivery agar dapat membaca payload dari outbox.

| Variable | Default / ketentuan |
|---|---|
| `DATABASE_URL` | Connection string PostgreSQL FIXBACK untuk API/worker |
| `APP_ENV` | Environment FIXBACK |
| `AUTH_OTP_HMAC_KEY` | Base64, minimum 32 byte setelah decode |
| `AUTH_OTP_DELIVERY_ENCRYPTION_KEY` | Base64, tepat 32 byte setelah decode |
| `AUTH_OTP_DELIVERY_ENCRYPTION_KEY_ID` | Wajib, non-empty |
| `AUTH_ACCOUNT_RECOVERY_GRANT_HMAC_KEY` | Base64, minimum 32 byte setelah decode |
| `AUTH_OTP_CODE_TTL` | `5m` |
| `AUTH_OTP_MAX_ATTEMPTS` | `5` |
| `AUTH_OTP_RESEND_COOLDOWN` | `30s` |
| `AUTH_OTP_MAX_RESENDS` | `2` |
| `AUTH_OTP_DELIVERY_RETRY_COOLDOWN` | `30s` |
| `AUTH_OTP_VERIFICATION_LOCK_COOLDOWN` | `60s` |
| `AUTH_RECOVERY_GRANT_TTL` | `10m` |
| `AUTH_OTP_DELIVERY_LEASE` | `45s`, harus lebih lama dari SMTP timeout |
| `AUTH_OTP_DELIVERY_MAX_ATTEMPTS` | `5` |
| `AUTH_OTP_DELIVERY_POLL_INTERVAL` | `1s` |
| `AUTH_OTP_DELIVERY_RETRY_MAX` | `5m` |
| `SMTP_HOST` | Wajib |
| `SMTP_PORT` | `587` |
| `SMTP_USERNAME` | Opsional, sesuai provider |
| `SMTP_PASSWORD` | Wajib jika SMTP username diisi |
| `SMTP_FROM` | Wajib, alamat email valid |
| `SMTP_TLS_MODE` | `starttls` atau `implicit`; `none` hanya untuk development/test |
| `SMTP_TIMEOUT` | `10s` |

Generate setiap secret secara independen. Contoh PowerShell:

```powershell
[Convert]::ToBase64String([Security.Cryptography.RandomNumberGenerator]::GetBytes(32))
```

Jalankan berulang untuk setiap key. Jangan memakai output yang sama untuk beberapa secret.

## 8. Menjalankan API dan worker

1. Pastikan migration `000001` sampai `000016` telah diterapkan ke database target.
2. Atur `DATABASE_URL`, `APP_ENV`, auth secrets, dan konfigurasi SMTP.
3. Jalankan API:

```powershell
go run ./cmd/api
```

4. Jalankan worker pada proses/terminal berbeda:

```powershell
go run ./cmd/worker
```

5. Jalankan Flutter app dengan mode development project.

Tanpa worker, endpoint dapat memasukkan OTP ke outbox, tetapi email tidak akan dikirim.

## 9. Pengujian dan E2E

### 9.1 Go unit tests

```powershell
go test ./internal/application/auth -run TestOTPDeliveryWorker -count=1
go test ./internal/infrastructure/email/smtp -count=1
```

Menguji worker state machine dan SMTP protocol/error classification.

### 9.2 PostgreSQL integration dan HTTP E2E

Atur database lokal yang khusus untuk test. Helper integration test memeriksa suffix database `_test` dan host loopback; helper tidak membuat, memigrasi, truncate, atau reset database.

```powershell
$env:LOGIN_FLOW_TEST_DATABASE_URL = "postgres://<user>:<password>@127.0.0.1:5432/<database_test>?sslmode=disable"
```

Migration harus diaplikasikan secara berurutan sebelum test:

```powershell
Get-ChildItem migrations -Filter *.up.sql | Sort-Object Name | ForEach-Object {
    psql $env:LOGIN_FLOW_TEST_DATABASE_URL --set ON_ERROR_STOP=1 --file $_.FullName
    if ($LASTEXITCODE -ne 0) { throw "Migration failed: $($_.Name)" }
}
```

Lalu jalankan:

```powershell
go test ./internal/infrastructure/persistence/postgres -run 'TestAuthPersistenceIntegration|TestAccountRecoveryHTTPWorkerE2E' -count=1
```

HTTP E2E menggunakan:
- real Gin recovery handler dan HTTP requests;
- real recovery application services;
- real PostgreSQL OTP challenge/outbox/recovery grant repositories;
- real AES-GCM payload protector dan HMAC OTP/grant;
- real OTP delivery worker;
- real login service sesudah perubahan kredensial.

Hanya boundary email yang diganti fake sender agar test deterministic dan tidak memerlukan kredensial SMTP eksternal.

E2E juga mensimulasikan pemutusan proses setelah OTP diverifikasi tetapi sebelum grant diterbitkan. Request recovery baru harus membuat challenge baru, mensupersede challenge lama, dan mengharuskan OTP baru. Setelah update, E2E memeriksa login baru berhasil, kredensial lama ditolak, dan refresh session dicabut.

### 9.3 Flutter

```powershell
cd mobile/user
flutter pub get
flutter analyze
flutter test
```

Repository tests memeriksa request body, endpoint, account found/not found, grant result, OTP invalid, resend rate limit, cooldown dari server, load username, update kredensial, dan propagasi error layanan.

### 9.4 Relevant Go verification

```powershell
go test ./internal/application/auth ./internal/infrastructure/email/smtp ./internal/infrastructure/persistence/postgres -count=1
go test -race ./internal/application/auth ./internal/infrastructure/email/smtp ./internal/infrastructure/persistence/postgres -count=1
go vet ./...
```

The GitHub Actions workflow runs these authentication, SMTP, and PostgreSQL packages against PostgreSQL 18 + PostGIS. It also runs Flutter analyze and the complete Flutter test folder.

A broader `go test ./...` was attempted in CI. That broader run currently fails in unrelated location-code tests whose length/validation expectations do not match the installed `02-Sanitized` dependency behavior, and in `tests/e2e/login_flow` because its separate fixture environment variables are not configured in this recovery workflow. Those unrelated packages are not modified as part of Forgot Account, and the upstream `02-Sanitized` dependency is not changed. The recovery CI therefore gates the relevant authentication, SMTP, and PostgreSQL packages directly rather than representing the entire repository test suite as healthy.

**Final CI verification: PASS.** GitHub Actions run [#49628125771](https://github.com/manintexxas/Fixback/actions/runs/49628125771) completed successfully for code commit `11eba6ddead1e91c2c01ac91a0164f29047e1eed`.

Verified steps:
- PostgreSQL 18 + PostGIS started and migrations `000001` through `000016` were applied.
- OTP delivery worker and SMTP adapter tests passed.
- PostgreSQL persistence integration and `TestAccountRecoveryHTTPWorkerE2E` passed.
- Authentication, SMTP, and PostgreSQL package tests passed.
- Race detector for those packages passed.
- `go vet ./...` passed.
- Flutter analyzer passed with informational diagnostics non-fatal.
- Flutter test suite passed: **22 tests passed**.

The E2E test uses a deterministic fake at the email-sender boundary while exercising the real HTTP handler, application services, PostgreSQL repositories/triggers, OTP worker, recovery grant, credential changes, refresh-session revocation, and login with the new credentials. The SMTP sender itself is separately tested against a local SMTP protocol server.

A broader `go test ./...` was attempted and remains outside the passing recovery CI gate: unrelated location-code tests fail on their expected code length/validation versus the installed `02-Sanitized` behavior, and `tests/e2e/login_flow` needs its own dedicated environment fixtures. Those failures have not been modified or disguised as PASS. The recovery/authentication package suite and the end-to-end recovery flow are the verified scope.


A real SMTP provider sandbox smoke test is still required before production use. The local SMTP protocol test validates the sender's SMTP conversation, while the HTTP recovery E2E uses a deterministic fake at the email sender boundary.

## 10. Definition of Done

Fitur dapat ditandai E2E PASS jika seluruh kondisi ini terbukti:

- [ ] Flutter start recovery memanggil API dan menampilkan state existing.
- [ ] Worker mengirim OTP dari outbox melalui SMTP.
- [ ] OTP benar menghasilkan recovery grant; OTP salah/expired/locked ditolak.
- [ ] Challenge yang VERIFIED/CONSUMED tidak dapat mengeluarkan grant kedua hanya dari alamat email.
- [ ] Restart setelah challenge VERIFIED membuat OTP baru dan mensupersede challenge lama.
- [ ] Recovery grant dapat membaca username saat ini.
- [ ] Save username/password bekerja dalam satu transaksi dan grant dikonsumsi.
- [ ] Login dengan kredensial baru berhasil; kredensial lama ditolak.
- [ ] Refresh session aktif dicabut saat password berubah.
- [ ] Queued/processing delivery dibatalkan saat challenge dikunci.
- [ ] Resend challenge expired dapat diklaim dan dikirim worker.
- [ ] GitHub Actions backend dan Flutter jobs sukses.
- [ ] Smoke test SMTP sandbox deployment sukses.

