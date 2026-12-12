# FIXBACK Backend — Batch 1 API Foundation Testing

**Status:** PASS  
**Test package:** `FB/tests/internal`  
**Test group:** `TestBatch1API`  
**Go version used by the project:** `go1.27.1`  
**Execution platform reported:** `windows/amd64`

Dokumen ini menjelaskan cakupan, susunan test harness, skenario, hasil aktual, batas pengujian, dan cara menjalankan kembali pengujian Batch 1.

## 1. Tujuan Batch 1

Batch 1 membangun fondasi HTTP backend FIXBACK dengan mengintegrasikan Gin ke server yang sudah ada tanpa menggandakan HTTP server atau connection pool PostgreSQL.

Cakupan yang diuji:

- Gin menjadi router HTTP untuk endpoint dasar.
- Health check dapat diakses tanpa memanggil database.
- Readiness check memeriksa ketersediaan database.
- Error database tidak dibocorkan melalui response readiness.
- Request yang tidak ditangani Gin dapat diteruskan ke legacy `net/http` handler.
- Development CORS menerima origin lokal dan menolak origin yang tidak diizinkan.
- CORS preflight ditangani dengan benar.
- Request native tanpa header `Origin` tetap dapat diproses.
- Panic pada legacy handler ditangkap oleh Gin Recovery dan menghasilkan HTTP 500.

Batch ini belum mencakup autentikasi, JWT, refresh token, session, rate limiting, atau endpoint login.

## 2. File yang terlibat

Production code:

```text
cmd/
└── api/
    ├── main.go
    ├── cors.go
    └── location.go

internal/
└── transport/
    └── http/
        ├── middleware/
        │   └── cors.go
        └── router/
            └── router.go
```

Test Batch 1:

```text
tests/
└── internal/
    ├── batch_1_api.go
    └── batch_1_api_test.go
```

Tanggung jawab file test:

- `batch_1_api.go`: menyediakan mock database pinger, mock legacy Location handler, `httptest.Server`, dan helper untuk mengirim HTTP request.
- `batch_1_api_test.go`: memuat seluruh skenario pengujian Batch 1 melalui HTTP request ke mock API.

Pengujian Batch 1 dikumpulkan berdasarkan batch, bukan disebar menjadi file test per production package.

## 3. Bentuk test harness

Test harness merakit komponen berikut:

```text
HTTP test client
      |
      v
httptest.Server
      |
      v
DevelopmentCORS middleware (production)
      |
      v
Gin router (production)
      |
      +---- /healthz
      |
      +---- /readyz ----> mock DBPinger
      |
      +---- NoRoute ----> mock legacy net/http mux
```

Komponen yang digunakan:

| Komponen | Implementasi dalam test | Tujuan |
|---|---|---|
| HTTP server | `httptest.NewServer` | Menjalankan handler melalui HTTP sungguhan dalam proses test |
| Main router | Production `router.New` | Menguji konfigurasi Gin yang dipakai aplikasi |
| CORS | Production `middleware.DevelopmentCORS` | Menguji middleware yang sama dengan API development |
| Database ping | `batch1MockDatabase` | Mensimulasikan database tersedia atau gagal tanpa PostgreSQL |
| Legacy Location | `http.ServeMux` mock | Menguji kontrak delegasi Gin ke handler `net/http` |

Mock database menggunakan `atomic.Int64` untuk menghitung pemanggilan `Ping`, sehingga test dapat memastikan `/healthz` tidak menyentuh database dan `/readyz` melakukan satu pemeriksaan.

## 4. Rincian skenario pengujian

Semua test di bawah merupakan test yang dieksekusi melalui HTTP request ke `httptest.Server`.

### 4.1 `TestBatch1APIHealth`

**Tujuan:** Memastikan health endpoint menyatakan proses API hidup tanpa ketergantungan pada database.

Request:

```http
GET /healthz
```

Ekspektasi:

- HTTP `200 OK`.
- Body memuat `{"status":"ok"}`.
- Jumlah pemanggilan database `Ping` tetap `0`.

Hasil aktual: **PASS**.

### 4.2 `TestBatch1APIReadinessSuccess`

**Tujuan:** Memastikan readiness endpoint menyatakan service siap ketika database dapat di-ping.

Setup:

- Mock database mengembalikan `nil` dari `Ping`.

Request:

```http
GET /readyz
```

Ekspektasi:

- HTTP `200 OK`.
- Body memuat `{"status":"ready"}`.
- Database `Ping` dipanggil tepat satu kali.

Hasil aktual: **PASS**.

### 4.3 `TestBatch1APIReadinessFailure`

**Tujuan:** Memastikan kegagalan database menghasilkan status unavailable tanpa membocorkan detail internal database kepada client.

Setup:

- Mock database mengembalikan error yang sengaja memuat kata `password`.

Request:

```http
GET /readyz
```

Ekspektasi:

- HTTP `503 Service Unavailable`.
- Body memuat `{"status":"unavailable"}`.
- Detail error database tidak muncul pada response.

Hasil aktual: **PASS**.

### 4.4 `TestBatch1APILegacyLocationDelegation`

**Tujuan:** Memastikan Gin meneruskan route yang tidak didaftarkan di Gin ke legacy `net/http.ServeMux`.

Request:

```http
GET /__test/location-probe
```

Mock legacy handler mengembalikan:

- HTTP `202 Accepted`.
- JSON `{"source":"legacy-location","status":"ok"}`.

Ekspektasi: status dan body dari legacy handler diterima client tanpa diganti oleh fallback Gin.

Hasil aktual: **PASS**.

**Batas pengujian:** route ini adalah probe mock untuk menguji adapter. Test ini belum menjalankan business logic atau repository Location yang sebenarnya.

### 4.5 `TestBatch1APIUnknownRoute`

**Tujuan:** Memastikan route yang tidak dikenal menghasilkan not found.

Request:

```http
GET /unknown-route
```

Ekspektasi:

- HTTP `404 Not Found`.

Hasil aktual: **PASS**.

### 4.6 `TestBatch1APIDevelopmentCORSAllowed`

**Tujuan:** Memastikan origin development lokal diizinkan.

Request:

```http
GET /healthz
Origin: http://localhost:5173
```

Ekspektasi:

- HTTP `200 OK`.
- `Access-Control-Allow-Origin` bernilai `http://localhost:5173`.

Hasil aktual: **PASS**.

### 4.7 `TestBatch1APIDevelopmentCORSRejectsUntrustedOrigin`

**Tujuan:** Memastikan origin yang tidak termasuk kebijakan development ditolak.

Request:

```http
GET /healthz
Origin: https://untrusted.example
```

Ekspektasi:

- HTTP `403 Forbidden`.

Hasil aktual: **PASS**.

### 4.8 `TestBatch1APIDevelopmentCORSPreflight`

**Tujuan:** Memastikan browser preflight untuk request lintas origin ditangani.

Request:

```http
OPTIONS /healthz
Origin: http://localhost:5173
Access-Control-Request-Method: POST
```

Ekspektasi:

- HTTP `204 No Content`.
- `Access-Control-Allow-Origin` berisi origin lokal.
- `Access-Control-Allow-Methods` mencakup `POST`.

Hasil aktual: **PASS**.

### 4.9 `TestBatch1APINativeRequestWithoutOrigin`

**Tujuan:** Memastikan request native/mobile yang tidak mengirim header `Origin` tidak ditolak oleh development CORS.

Request:

```http
GET /healthz
```

Tanpa header `Origin`.

Ekspektasi:

- HTTP `200 OK`.

Hasil aktual: **PASS**.

### 4.10 `TestBatch1APIRecovery`

**Tujuan:** Memastikan panic pada legacy handler tidak menjatuhkan HTTP server dan dipulihkan oleh Gin Recovery.

Request:

```http
GET /__test/panic
```

Mock legacy handler sengaja melakukan panic.

Ekspektasi:

- Gin Recovery menangkap panic.
- Client menerima HTTP `500 Internal Server Error`.
- Test tetap selesai dengan status PASS.

Hasil aktual: **PASS**.

**Catatan output:** Gin Recovery mencetak pesan panic dan stack trace ke output test. Pada skenario ini, pesan `batch 1 recovery test` memang sengaja dibuat oleh mock. Itu bukan kegagalan test. Penyesuaian output recovery untuk production logging dapat dikerjakan pada hardening berikutnya.

## 5. Ringkasan hasil aktual

Output pengujian yang dilaporkan:

```text
=== RUN   TestBatch1APIHealth
--- PASS: TestBatch1APIHealth
=== RUN   TestBatch1APIReadinessSuccess
--- PASS: TestBatch1APIReadinessSuccess
=== RUN   TestBatch1APIReadinessFailure
--- PASS: TestBatch1APIReadinessFailure
=== RUN   TestBatch1APILegacyLocationDelegation
--- PASS: TestBatch1APILegacyLocationDelegation
=== RUN   TestBatch1APIUnknownRoute
--- PASS: TestBatch1APIUnknownRoute
=== RUN   TestBatch1APIDevelopmentCORSAllowed
--- PASS: TestBatch1APIDevelopmentCORSAllowed
=== RUN   TestBatch1APIDevelopmentCORSRejectsUntrustedOrigin
--- PASS: TestBatch1APIDevelopmentCORSRejectsUntrustedOrigin
=== RUN   TestBatch1APIDevelopmentCORSPreflight
--- PASS: TestBatch1APIDevelopmentCORSPreflight
=== RUN   TestBatch1APINativeRequestWithoutOrigin
--- PASS: TestBatch1APINativeRequestWithoutOrigin
=== RUN   TestBatch1APIRecovery
--- PASS: TestBatch1APIRecovery

PASS
ok FB/tests/internal 0.698s
```

| Ringkasan | Hasil |
|---|---:|
| Total skenario | 10 |
| PASS | 10 |
| FAIL | 0 |
| Package execution time | 0.698s |
| Batch 1 API test suite | **PASS** |

Hasil di atas berasal dari perintah biasa:

```powershell
go test ./tests/internal -run "^TestBatch1API" -v
```

Dokumen ini tidak mengklaim race detector atau seluruh regression suite lulus karena output kedua perintah tersebut belum disertakan dalam hasil pengujian yang dilaporkan.

## 6. Cara menjalankan ulang

Jalankan dari root module `FB`.

Format file test:

```powershell
gofmt -w `
  .\tests\internal\batch_1_api.go `
  .\tests\internal\batch_1_api_test.go
```

Jalankan seluruh skenario Batch 1:

```powershell
go test ./tests/internal -run "^TestBatch1API" -v
```

Jalankan Batch 1 dengan race detector:

```powershell
go test -race ./tests/internal -run "^TestBatch1API" -v
```

Jalankan seluruh test package dalam repository:

```powershell
go test ./...
```

Jalankan seluruh test dengan race detector:

```powershell
go test -race ./...
```

## 7. Batas cakupan dan hal yang belum diuji

Batch 1 menguji komposisi router dan middleware melalui mock HTTP server. Beberapa hal berikut belum dibuktikan oleh test ini:

1. **Database PostgreSQL nyata:** readiness memakai fake `DBPinger`; test tidak membuka koneksi ke `fixback_app`.
2. **API entry point `cmd/api` penuh:** test merakit production Gin router, production CORS middleware, fake database, dan mock legacy handler. Test belum menjalankan `run()` atau `main()` dan belum memeriksa konfigurasi `.env`, listener TCP production, atau shutdown lifecycle.
3. **Business logic Location:** hanya delegasi ke legacy handler mock yang diuji. Repository, geospatial policy, QR/unique-code, dan presence grant tidak diuji ulang oleh Batch 1.
4. **Production CORS:** yang diuji adalah development CORS. Domain allowlist dan kebijakan production belum termasuk scope.
5. **Authentication:** login, JWT, refresh token, logout, dan rate limiting belum diimplementasikan dalam Batch 1.
6. **Load/stress test:** belum dilakukan. Test ini memverifikasi fungsionalitas, bukan kapasitas throughput atau batas concurrency.
7. **Race detector:** belum ada hasil yang dilaporkan untuk perintah `go test -race`.

Batasan ini disengaja agar Batch 1 tetap fokus pada fondasi API.

## 8. Prinsip test per batch

Pola pengujian FIXBACK:

- Setiap batch memiliki file harness/mock dan file test sendiri di `tests/internal/`.
- Harness menggunakan production router, middleware, atau handler yang relevan; perilaku production tidak diganti dengan mock duplikat.
- Dependency eksternal boleh dimock untuk skenario terisolasi.
- Skenario yang membutuhkan PostgreSQL nyata masuk ke `tests/integration/` atau test integrasi batch yang secara eksplisit membutuhkan database.
- Test batch lama dipertahankan sebagai regression test ketika batch baru ditambahkan.
- Batch berikutnya belum dianggap selesai sebelum test batch tersebut lulus.

## 9. Status akhir

**Batch 1 — API Foundation: PASS.**

Sepuluh skenario API Batch 1 yang dilaporkan telah lulus. Batch 1 mempertahankan adapter untuk legacy Location, mengintegrasikan Gin, memverifikasi development CORS, serta menguji health dan readiness behavior melalui mock API.

Batch 2 (Login Core) merupakan scope terpisah dan tidak termasuk dalam pengujian ini.
