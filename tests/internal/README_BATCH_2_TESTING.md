# FIXBACK - Batch 2 Login Core Testing

Dokumen ini menjelaskan cakupan pengujian Batch 2 untuk fondasi autentikasi login username/password pada backend FIXBACK.

**Scope:** Login Core  
**Bahasa:** Go  
**Lokasi test:** `tests/internal/`  
**Batch sebelumnya:** Batch 1 API Foundation tetap dipertahankan sebagai regression test.

---

## 1. Tujuan Pengujian

Batch 2 menguji komponen inti login sebelum HTTP login handler, JWT, refresh session, logout, dan rate limiter diimplementasikan pada batch berikutnya.

Fokus pengujian:

1. Memastikan `LoginService` menerima dependency yang valid.
2. Memastikan autentikasi berhasil hanya ketika username valid, akun ditemukan, password cocok, dan akun aktif.
3. Menyamakan hasil publik untuk username/password yang tidak valid agar informasi keberadaan atau status akun tidak bocor.
4. Memastikan dummy password verification dijalankan untuk username tidak valid atau tidak ditemukan.
5. Memastikan error internal tidak berubah menjadi detail yang dikirim sebagai error autentikasi publik.
6. Memastikan username divalidasi menggunakan profile dari sanitizer milik proyek.
7. Memastikan password di-hash dan diverifikasi menggunakan Argon2id.
8. Memastikan log tidak memuat username mentah, password, password hash, atau detail koneksi database.
9. Memastikan metrik login mencatat counter dan durasi serta aman digunakan secara concurrent.

## 2. Struktur File Pengujian

File test Batch 2 ditempatkan secara terpusat di `tests/internal/`, bukan disebar ke setiap package production.

```text
tests/
└── internal/
    ├── batch_1_api.go
    ├── batch_1_api_test.go
    ├── batch_2_api.go
    └── batch_2_api_test.go
```

Tanggung jawab file Batch 2:

| File | Tanggung jawab |
|---|---|
| `batch_2_api.go` | Mock repository, password manager, username policy, metrics spy, dan harness untuk `LoginService`. |
| `batch_2_api_test.go` | Skenario pengujian login, sanitizer, Argon2id, logging, repository boundary, dan observability. |

Harness menguji `LoginService` melalui dependency mock. Pengujian ini tidak membuat HTTP endpoint login karena handler belum termasuk cakupan Batch 2.

## 3. Komponen Production yang Diuji

| Komponen | File production | Tanggung jawab yang diperiksa |
|---|---|---|
| Login use case | `internal/application/auth/login.go` | Alur autentikasi, hasil generik, dummy verification, log, dan metrik. |
| Identity domain | `internal/domain/identity/user.go` | Model user, status akun, dan error user tidak ditemukan. |
| PostgreSQL auth repository | `internal/infrastructure/persistence/postgres/auth_repository.go` | Penanganan repository/pool kosong dan kontrak query login. |
| Username validator | `internal/platform/sanitizer/username.go` | Validasi username menggunakan `ProfileUsername`. |
| Sanitizer profile | `internal/platform/sanitizer/profiles.go` | Konfigurasi karakter dan batas profile username. |
| Sanitizer engine adapter | `internal/platform/sanitizer/sanitizer.go` | Integrasi validator dengan engine sanitizer milik proyek. |
| Password manager | `internal/platform/security/password/argon2id.go` | PHC encoding, hashing, verification, parsing parameter, dan batas resource. |
| Auth metrics | `internal/platform/observability/auth.go` | Counter hasil login, alasan penolakan, histogram durasi, snapshot, dan concurrency. |
| Logger | `internal/platform/logger/logger.go` | Implementasi structured logger yang digunakan aplikasi. |

## 4. Daftar Skenario Test Batch 2

### 4.1 Login Service dan dependency

| No. | Test | Skenario | Hasil yang diharapkan |
|---:|---|---|---|
| 1 | `TestBatch2LoginServiceRejectsMissingDependencies` | Repository, password manager, atau username policy tidak tersedia. | Constructor menolak dependency yang wajib. |
| 2 | `TestBatch2LoginServiceRejectsDummyHashInitializationFailure` | Pembuatan dummy hash gagal saat service dibuat. | Constructor mengembalikan error dan tidak membuat service yang tidak siap. |
| 3 | `TestBatch2LoginSuccess` | Username valid, user ditemukan, password cocok, akun aktif. | User dikembalikan tanpa error; repository dan password verifier dipanggil sesuai alur; metrik mencatat `success`. |
| 4 | `TestBatch2LoginPasswordMismatchUsesGenericCredentialError` | Password tidak cocok. | Mengembalikan `ErrInvalidCredentials`; metrik mencatat `PASSWORD_MISMATCH`. |
| 5 | `TestBatch2LoginUnknownUsernameUsesDummyPasswordVerification` | Repository mengembalikan `ErrUserNotFound`. | Dummy hash diverifikasi dan hasil publik tetap `ErrInvalidCredentials`. |
| 6 | `TestBatch2LoginInvalidUsernameUsesDummyPasswordVerification` | Username ditolak oleh policy. | Repository tidak dipanggil; dummy hash diverifikasi; hasil publik `ErrInvalidCredentials`. |
| 7 | `TestBatch2LoginInactiveAccountUsesGenericCredentialError` | Password cocok tetapi status akun bukan `ACTIVE`. | Mengembalikan `ErrInvalidCredentials`, bukan menjelaskan status akun kepada pemanggil. |
| 8 | `TestBatch2LoginEmptyPasswordRejectedBeforeLookup` | Password kosong. | Login ditolak sebelum validasi username, query repository, atau verifikasi password. |
| 9 | `TestBatch2LoginUsernameValidatorFailureIsUnavailable` | Engine validator mengalami error. | Mengembalikan `ErrLoginUnavailable` dan tidak meneruskan proses login. |
| 10 | `TestBatch2LoginRepositoryFailureIsUnavailable` | Repository mengalami kegagalan selain user tidak ditemukan. | Mengembalikan `ErrLoginUnavailable`; detail database tidak diteruskan sebagai error publik. |
| 11 | `TestBatch2LoginInvalidStoredPasswordHashIsUnavailable` | Password hash pada record tidak dapat diverifikasi. | Mengembalikan `ErrLoginUnavailable`, bukan menganggapnya sebagai password salah biasa. |
| 12 | `TestBatch2LoginDummyVerificationFailureIsUnavailable` | Dummy hash gagal diverifikasi. | Mengembalikan `ErrLoginUnavailable`. |
| 13 | `TestBatch2LoginHonorsCanceledContext` | Context sudah dibatalkan sebelum repository menyelesaikan operasi. | Error repository dipetakan menjadi `ErrLoginUnavailable`; password tidak diverifikasi. |

### 4.2 Logging dan privasi

| No. | Test | Skenario | Hasil yang diharapkan |
|---:|---|---|---|
| 14 | `TestBatch2LoginLogsDoNotContainCredentialsOrPasswordHash` | Login sukses dengan nilai username, password, dan hash khusus untuk deteksi kebocoran. | Log tidak memuat ketiga nilai sensitif; log tetap memuat reason code dan user ID pada login sukses. |
| 15 | `TestBatch2LoginFailureLogDoesNotContainRepositoryError` | Repository mengembalikan error dengan informasi koneksi dan kredensial database. | Log tidak memuat username/password database, hostname, atau detail error repository tersebut. |
| 16 | `TestBatch2LoginErrorMessagesRemainGeneric` | Pemeriksaan pesan error autentikasi dan gangguan layanan. | Pesan error tidak mengungkap apakah akun tidak ditemukan, suspended, atau disabled. |

### 4.3 Username sanitizer

| No. | Test | Skenario | Hasil yang diharapkan |
|---:|---|---|---|
| 17 | `TestBatch2UsernameValidatorUsesUsernameProfile` | Username alfanumerik, username dengan simbol, whitespace, string kosong, dan nilai di atas panjang profile. | Hasil validasi mengikuti profile `ProfileUsername` yang aktif. |

Test tersebut memeriksa profile yang saat ini dikonfigurasi: panjang 1 sampai 64 karakter, huruf besar/kecil, angka, dan simbol diaktifkan, sedangkan whitespace tidak diaktifkan. Ini mendokumentasikan konfigurasi saat ini, bukan keputusan untuk memperluas atau mengubah aturan username.

### 4.4 PostgreSQL repository boundary

| No. | Test | Skenario | Hasil yang diharapkan |
|---:|---|---|---|
| 18 | `TestBatch2AuthRepositoryRejectsNilPool` | Repository nil atau repository dibuat dengan pool nil. | Method mengembalikan error secara aman tanpa panic. |

Query repository yang menjadi acuan pencarian username:

```sql
SELECT
    id::text,
    username,
    password_hash,
    status
FROM public.users
WHERE LOWER(username COLLATE "C") = LOWER($1::text COLLATE "C")
  AND deleted_at IS NULL;
```

Kondisi tersebut disesuaikan dengan unique partial index `users_username_active_ci_uidx` yang telah dibuat. Test nil pool **tidak** menjalankan query SQL dan tidak membuktikan pemakaian index di PostgreSQL.

### 4.5 Password hashing Argon2id

| No. | Test | Skenario | Hasil yang diharapkan |
|---:|---|---|---|
| 19 | `TestBatch2Argon2idHashAndVerify` | Hash password, verifikasi password benar/salah, dan hash ulang password yang sama. | Hash valid menggunakan format Argon2id PHC; password benar cocok, password salah tidak cocok, salt membuat hash baru berbeda. |
| 20 | `TestBatch2Argon2idRejectsInvalidHashInputs` | Hash kosong, algoritma/version salah, Base64 rusak, parameter berlebih/tidak valid, salt/key terlalu pendek, parameter duplikat, dan parameter tidak dikenal. | Input hash ditolak dengan `ErrInvalidHash`. |
| 21 | `TestBatch2Argon2idPasswordLimits` | Password kosong dan password melebihi batas input. | `Hash` mengembalikan error yang sesuai; `Verify` menolak input di luar batas tanpa menjalankan parsing hash. |

Konfigurasi Argon2id yang diuji pada implementasi saat ini:

- Memory: 19 MiB (`m=19456` KiB).
- Iterations: 2.
- Parallelism: 1.
- Salt: 16 byte.
- Derived key: 32 byte.
- Batas panjang password: 1024 byte.

Pengujian unit ini memeriksa perilaku implementasi. Kelayakan parameter pada mesin deployment tetap perlu diuji dengan benchmark dan pengujian beban.

### 4.6 Observability dan concurrency

| No. | Test | Skenario | Hasil yang diharapkan |
|---:|---|---|---|
| 22 | `TestBatch2AuthMetricsRecordsCountersAndDurations` | Mencatat hasil sukses, penolakan, dan error internal dengan beberapa reason code. | Counter hasil/reason, jumlah observasi, dan total durasi sesuai jumlah record. |
| 23 | `TestBatch2AuthMetricsInfinityBucketCountsEachObservationOnce` | Mencatat satu observasi latency. | Bucket `+Inf` bertambah tepat satu kali. |
| 24 | `TestBatch2AuthMetricsConcurrentRecording` | 16 goroutine masing-masing mencatat 100 login. | Snapshot counter menunjukkan 1.600 percobaan sukses tanpa kehilangan increment. |
| 25 | `TestBatch2LoginMetricsRemainSingleRecordPerAttempt` | Dua kali pemanggilan `Authenticate`. | Metrics spy menerima tepat satu record untuk setiap attempt. |

---

## 5. Cara Menjalankan Pengujian

Jalankan command dari root repository `C:\Users\LENOVO\Documents\FB`.

### 5.1 Format file test

```powershell
gofmt -w tests\internal\batch_2_api.go tests\internal\batch_2_api_test.go
```

`gofmt` merapikan format source code. Perintah ini bukan pengganti `go test` dan tidak menjalankan skenario test.

### 5.2 Menjalankan seluruh test Batch 2

```powershell
go test ./tests/internal -run "^TestBatch2" -v
```

### 5.3 Menjalankan regression test Batch 1 dan Batch 2

```powershell
go test ./tests/internal -v
```

### 5.4 Memeriksa race condition pada test Batch 1 dan Batch 2

```powershell
go test -race ./tests/internal -run "^TestBatch[12]"
```

### 5.5 Menjalankan test seluruh package repository

```powershell
go test ./...
```

---

## 6. Batas Cakupan dan Hal yang Belum Dibuktikan

Pengujian unit Batch 2 tidak sama dengan pengujian integrasi penuh. Hal berikut belum dibuktikan oleh skenario di atas:

1. **Query PostgreSQL nyata:** belum ada test yang membuka koneksi database, membuat fixture user, menjalankan `FindByUsername`, dan membuktikan query plan menggunakan `users_username_active_ci_uidx`.
2. **HTTP login endpoint:** belum diuji karena handler dan route login belum termasuk Batch 2.
3. **JWT dan refresh session:** belum diuji karena merupakan cakupan batch sesi berikutnya.
4. **Rate limiting:** belum diuji karena mekanisme rate limiter ditempatkan pada batch berikutnya.
5. **Load/performance test:** belum mengukur throughput, p95/p99, CPU, memory, atau kapasitas login bersamaan pada server sebenarnya.
6. **Parameter Argon2id deployment:** belum dikalibrasi pada mesin production/staging.
7. **Race detector:** hanya dapat dinyatakan lulus setelah command `go test -race` dijalankan dan outputnya diperiksa.
8. **Full regression:** hanya dapat dinyatakan lulus setelah `go test ./...` dijalankan dan outputnya diperiksa.

### Catatan verifikasi saat README dibuat

Bukti command yang tersedia pada saat dokumen ini dibuat adalah:

```text
gofmt -w tests\internal\batch_2_api.go tests\internal\batch_2_api_test.go
```

Pengguna menyatakan proses formatting tersebut berhasil. Output `go test`, `go test -race`, dan `go test ./...` belum tercantum dalam percakapan ini. Karena itu dokumen ini menjelaskan cakupan test dan menyediakan command verifikasi, tetapi tidak mengklaim hasil test runtime yang belum ditunjukkan.

---

## 7. Kriteria Penyelesaian Batch 2 Testing

Batch 2 Testing dapat dinyatakan selesai setelah:

- [ ] `gofmt` berhasil pada kedua file test.
- [ ] `go test ./tests/internal -run "^TestBatch2" -v` lulus.
- [ ] `go test ./tests/internal -v` lulus, termasuk regression Batch 1.
- [ ] `go test -race ./tests/internal -run "^TestBatch[12]"` lulus.
- [ ] `go test ./...` lulus.
- [ ] Tidak ada log yang berisi username mentah, password, password hash, token, atau detail koneksi sensitif.
- [ ] Batas pengujian unit versus integrasi PostgreSQL dicatat dengan jelas.

---

## 8. Kesimpulan

Batch 2 berfokus pada validasi alur login username/password, bukan sesi HTTP. Pengujian disusun untuk memeriksa keberhasilan dan kegagalan autentikasi, penggunaan sanitizer username, Argon2id, generikasi error publik, keamanan log, dan pencatatan metrik.

Batch 1 tetap menjadi regression test untuk API foundation. Setelah Batch 2 lulus pada seluruh command verifikasi, pekerjaan dapat beralih ke batch sesi autentikasi tanpa menghapus atau mengganti test dari batch sebelumnya.
