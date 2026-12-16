# Panduan QA Manual FIXBACK Mobile User

**Cakupan:** `mobile/user` saja  
**Repositori:** `https://github.com/manintexxas/Fixback`  
**Branch acuan:** `main`  
**Commit yang teramati saat penyusunan:** `db496a6` (`fix: fix unstable flow`)  
**Status dokumen:** Acuan awal QA, belum merupakan hasil pengujian  
**Jenis pengujian:** Pengujian manual, pemeriksaan tampilan, kemudahan penggunaan, responsivitas, dan fixture debug yang tersedia

> **Penting:** Commit di atas adalah revisi yang terlihat ketika panduan ini disiapkan, bukan jaminan bahwa itulah commit terbaru saat pengujian dilakukan. Sebelum mulai, tarik pembaruan dari `main`, lalu catat hash aktual melalui `git rev-parse --short HEAD`. Panduan ini tidak menyatakan bahwa aplikasi sudah lulus seluruh pengujian.

---

## 1. Cakupan dan batas pengujian

### Termasuk dalam pengujian

- Halaman dan interaksi Masuk.
- Pendaftaran Layer 1, Layer 2 (OTP), dan Layer 3.
- Pemulihan Akun Layer 1, Layer 2 (OTP), dan Layer 3.
- Perpindahan dari proses autentikasi ke halaman utama aplikasi.
- Kerangka aplikasi dan tab Beranda, Aktivitas, Peta, Pesan, serta Profil.
- Tampilan, responsivitas, konsistensi visual, kemudahan penggunaan, tingkat kebingungan, kenyamanan, aksesibilitas dasar, dan kejelasan umpan balik.
- Fixture debug yang memang tersedia pada kode autentikasi aplikasi.

### Tidak termasuk dalam pengujian

- Backend Go, API, PostgreSQL, panel admin, dan worker.
- Pengujian beban, tekanan, penetrasi, atau audit keamanan backend.
- Fungsi yang memang belum dibuat.
- Pembuktian bahwa autentikasi produksi berjalan hanya berdasarkan keberhasilan fixture debug.
- Mengubah kode sumber, membuat commit, atau mengirim perubahan ke repositori.

### Cara memperlakukan fitur yang belum selesai

Tombol atau layar yang terlihat tetap boleh diperiksa dari sisi tampilan, umpan balik, navigasi, dan kestabilan. Jangan melaporkan fitur yang memang belum selesai sebagai bug hanya karena fungsi akhirnya belum tersedia. Laporkan sebagai bug apabila perilaku yang saat ini sudah dirancang ternyata tidak sesuai, misalnya aplikasi tertutup, berpindah ke layar yang salah, atau memberikan pesan yang menyesatkan.

---

## 2. Persiapan: clone, instalasi, dan menjalankan aplikasi

### 2.1 Perangkat yang diperlukan

Pasang:

1. Git: <https://git-scm.com/downloads/win>
2. Flutter versi stabil: <https://docs.flutter.dev/install>
3. Google Chrome: <https://www.google.com/chrome/>

Buka terminal baru, lalu periksa instalasi:

```bash
git --version
flutter --version
dart --version
flutter doctor
```

Versi Dart/Flutter yang dibutuhkan harus mengikuti `pubspec.yaml` pada aplikasi saat ini. Jangan memasang versi SDK secara sembarang. Jika `flutter doctor` melaporkan perangkat Android belum tersedia, hal itu tidak menghalangi pengujian yang hanya menggunakan Chrome.

### 2.2 Clone seluruh repositori

**Jangan clone folder `mobile/user` saja.** Aplikasi menggunakan paket `design-system` yang berada di repositori yang sama. Karena itu, clone seluruh repositori.

Contoh untuk Windows:

```bash
cd %USERPROFILE%\Documents
git clone https://github.com/manintexxas/Fixback.git
cd Fixback
git checkout main
git pull origin main
git rev-parse --short HEAD
```

Catat hash commit yang muncul. Hash ini wajib disertakan dalam laporan hasil pengujian.

### 2.3 Masuk ke folder aplikasi dan pasang dependensi

```bash
cd mobile/user
flutter pub get
```

Tunggu hingga proses selesai. Jika muncul kegagalan, simpan pesan kesalahannya dan laporkan sebagai kendala persiapan.

### 2.4 Jalankan pemeriksaan statis dan pengujian yang tersedia

```bash
flutter analyze
flutter test
```

Catat perintah, hasil, dan pesan kegagalan jika ada. Jangan melewati pengujian yang gagal tanpa mencatatnya.

### 2.5 Jalankan aplikasi di Chrome

```bash
flutter devices
flutter run -d chrome
```

Jika Chrome tidak muncul pada daftar perangkat, bereskan konfigurasi Flutter/Chrome terlebih dahulu.

### 2.6 Ukuran layar yang disarankan

| Kondisi | Ukuran |
|---|---:|
| Desktop utama | 1366 × 768 |
| Desktop alternatif | 1280 × 720 |
| Layar sempit / seluler | 360 × 800 |
| Tablet (opsional) | 768 × 1024 |

Gunakan pembesaran peramban 100% sebagai acuan. Uji pembesaran 125% dan 150% secara terpisah. Catat sistem operasi, versi Chrome, ukuran layar, tingkat pembesaran, dan hash commit.

Emulasi ukuran layar Chrome berguna untuk memeriksa tata letak, tetapi tidak menggantikan pengujian langsung di Android/iOS untuk papan ketik bawaan, siklus hidup aplikasi, izin, penyimpanan aman, dan navigasi khusus perangkat.

---

## 3. Status hasil, tingkat keparahan, dan prioritas

### 3.1 Status setiap kasus uji

| Status | Arti |
|---|---|
| **LULUS** | Perilaku aktual sesuai dengan hasil yang diharapkan. |
| **GAGAL** | Perilaku aktual berbeda dari hasil yang diharapkan. |
| **TERHALANG** | Pengujian tidak dapat dilanjutkan karena masalah perangkat, dependensi, atau prasyarat. |
| **TIDAK BERLAKU** | Kasus uji memang tidak relevan untuk versi aplikasi atau platform yang diuji. |
| **BELUM DIUJI** | Kasus uji belum dicoba. |

### 3.2 Tingkat keparahan bug

| Tingkat | Arti |
|---|---|
| **Kritis** | Aplikasi tidak dapat digunakan, terjadi kehilangan data besar, atau terdapat paparan keamanan/privasi yang serius. |
| **Tinggi** | Alur utama pengguna rusak dan tidak tersedia cara lain yang wajar untuk menyelesaikannya. |
| **Sedang** | Fitur terganggu, tetapi masih ada cara lain untuk melanjutkan. |
| **Rendah** | Masalah kecil pada tampilan, teks, atau kenyamanan. |

### 3.3 Prioritas perbaikan

| Prioritas | Arti |
|---|---|
| **P0** | Harus diperbaiki sebelum rilis terkait atau sebelum pengujian dinyatakan selesai. |
| **P1** | Penting dan perlu dijadwalkan segera. |
| **P2** | Dapat dijadwalkan setelah masalah yang dampaknya lebih besar. |

Tingkat keparahan mengukur dampak bug, sedangkan prioritas mengukur urgensi perbaikannya. Keduanya berkaitan, tetapi tidak sama.

---

## 4. Fixture debug yang tersedia

Daftar berikut berasal dari berkas:

`mobile/user/lib/features/auth/presentation/debug/auth_debug_fixture.dart`

**Fixture adalah data uji simulasi.** Nilai berikut hanya digunakan dalam mode debug, bukan akun sungguhan. Fixture ini tidak membuktikan bahwa backend produksi sudah terhubung atau berfungsi. Jangan gunakan nilai ini sebagai kredensial produksi.

### 4.1 Fixture Masuk

| Nama pengguna | Kata sandi | Hasil simulasi |
|---|---|---|
| `success` | `Fixback123!` | Berhasil masuk |
| `success@fixback.test` | `Fixback123!` | Berhasil masuk |
| `invalid_password` | Nilai apa pun | Kredensial tidak valid, dengan pesan umum |
| `invalid_password@fixback.test` | Nilai apa pun | Kredensial tidak valid, dengan pesan umum |
| `not_found` | Nilai apa pun | Kredensial tidak valid, dengan pesan umum |
| `not_found@fixback.test` | Nilai apa pun | Kredensial tidak valid, dengan pesan umum |
| `rate_limit` | Nilai apa pun | Terlalu banyak percobaan |
| `rate_limit@fixback.test` | Nilai apa pun | Terlalu banyak percobaan |
| `timeout` | Nilai apa pun | Permintaan kehabisan waktu |
| `timeout@fixback.test` | Nilai apa pun | Permintaan kehabisan waktu |
| `server_error` | Nilai apa pun | Simulasi kesalahan server |
| `server_error@fixback.test` | Nilai apa pun | Simulasi kesalahan server |

Gunakan kata sandi yang persis sama untuk dua fixture yang berhasil. Nama pengguna fixture lainnya memang dirancang untuk memicu hasil sesuai skenarionya.

### 4.2 Fixture pemeriksaan email pendaftaran

| Email | Hasil simulasi |
|---|---|
| `available@fixback.test` | Tersedia; dapat melanjutkan proses |
| `already-used@fixback.test` | Sudah digunakan |
| `email_used@fixback.test` | Sudah digunakan |
| `invalid-format` | Format tidak valid |
| `invalid_format@fixback.test` | Format tidak valid |
| `qa@invalid-domain.test` | Domain tidak valid |
| `rate_limit@fixback.test` | Percobaan dibatasi |
| `email_rate_limit@fixback.test` | Percobaan dibatasi |
| `registration_timeout@fixback.test` | Waktu habis |
| `registration_server_error@fixback.test` | Simulasi kesalahan server |

### 4.3 Fixture OTP

| Kode | Hasil simulasi |
|---|---|
| `123456` | Terverifikasi |
| `000000` | Kedaluwarsa |
| `111111` | Tidak valid |

Kode tersebut merupakan nilai debug dengan hasil yang sudah ditentukan, bukan OTP email/SMS sungguhan.

### 4.4 Fixture Pemulihan Akun

| Email | Hasil simulasi |
|---|---|
| `recovery@fixback.test` | Akun ditemukan; alur pemulihan dapat dilanjutkan |
| `recovery_not_found@fixback.test` | Akun tidak ditemukan |
| `not-found@fixback.test` | Akun tidak ditemukan |
| `recovery_rate_limit@fixback.test` | Percobaan dibatasi |
| `recovery_timeout@fixback.test` | Waktu habis |
| `recovery_server_error@fixback.test` | Simulasi kesalahan server |

### 4.5 Fixture pembaruan kredensial

| Input | Hasil simulasi |
|---|---|
| Nama pengguna awal | `fixback_demo` |
| Nama pengguna baru `taken_user` | Nama pengguna sudah digunakan |
| Nama pengguna baru `blocked_user` | Nama pengguna tidak valid |
| Kata sandi baru `Rejected1!` | Kata sandi tidak valid |
| Recovery grant | `debug-recovery-grant`, nilai internal fixture; seharusnya tidak perlu dimasukkan manual oleh penguji |

### 4.6 Waktu dan batas yang ditetapkan fixture

| Pengaturan | Nilai |
|---|---:|
| Jeda awal OTP | 30 detik |
| Jeda kirim ulang OTP | 30 detik |
| Durasi pembatasan percobaan umum | 60 detik |
| Tampilan rate limit OTP Registration/Forgot Account | `TRY AGAIN IN mm:ss`, tanpa modal |
| Cooldown resend OTP normal | 30 detik |
| Maksimum kirim ulang OTP | 2 kali |
| Maksimum percobaan verifikasi OTP | 5 kali |
| Maksimum pemeriksaan email | 5 kali |
| Jeda simulasi Masuk | 450 ms |
| Jeda simulasi Pendaftaran | 450 ms |
| Jeda simulasi verifikasi OTP | 450 ms |
| Jeda simulasi kirim ulang OTP | 400 ms |
| Jeda simulasi pemeriksaan email | 420 ms |

**Catatan penting:** fixture Masuk mengembalikan pengecualian `429` dengan `retryAfterSeconds: 30`, sedangkan alur fixture lain menggunakan durasi pembatasan 60 detik. Periksa hitung mundur yang benar-benar tampil di antarmuka dan catat hasilnya. Jangan menganggap semua skenario pembatasan harus menampilkan durasi yang sama.

Penghitung percobaan menyimpan status selama aplikasi berjalan. Pendaftaran dan pemulihan akun memiliki penghitung terpisah. Jika sebuah skenario terpengaruh percobaan sebelumnya, mulai ulang aplikasi atau gunakan mekanisme reset yang tersedia di implementasi debug. Jangan menyatakan reset telah dilakukan jika tindakan tersebut belum benar-benar dilakukan.

---

## 5. Data uji untuk fitur lain

### 5.1 Fitur yang sudah memiliki fixture dan yang belum

Berkas fixture yang diperiksa menyediakan skenario untuk autentikasi, pendaftaran, OTP, dan pemulihan akun. Berkas tersebut **tidak membuktikan tersedianya fixture data** untuk feed Beranda, pembuatan unggahan, suka, komentar, berbagi, pencarian peta, pesan, penyuntingan profil, atau riwayat aktivitas.

- Gunakan fixture autentikasi hanya untuk alur yang memang dicakupnya.
- Gunakan input manual untuk memeriksa tampilan layar yang belum selesai.
- Jangan mengarang akun, unggahan, penanda peta, percakapan, atau riwayat aktivitas lalu menyebutnya sebagai data uji bawaan aplikasi.
- Jika fitur mendatang membutuhkan data yang dapat diulang, pengembang perlu menambahkan fixture debug atau kumpulan data awal khusus, beserta petunjuk aktivasi dan reset-nya.

### 5.2 Usulan fixture untuk pengembangan berikutnya

Daftar di bawah merupakan **usulan spesifikasi data QA**, bukan klaim bahwa fixture tersebut sudah ada di kode.

| ID fixture usulan | Data uji | Hal yang akan diperiksa | Status |
|---|---|---|---|
| `FEED-EMPTY` | Tidak ada unggahan | Tampilan kosong dan panduan penggunaan pertama | Usulan; belum diverifikasi |
| `FEED-SMALL` | 3 unggahan singkat | Jarak antarunggahan, tata letak kartu, dan gulir | Usulan; belum diverifikasi |
| `FEED-LONG` | Teks panjang dan beberapa paragraf | Perluasan/pemotongan teks dan tampilan detail | Usulan; belum diverifikasi |
| `FEED-MIXED` | Unggahan dengan dan tanpa gambar | Tata letak gambar dan tampilan pengganti | Usulan; belum diverifikasi |
| `FEED-ERROR` | Permintaan feed gagal | Pesan kesalahan dan coba lagi | Usulan; belum diverifikasi |
| `FEED-LOADING` | Respons feed tertunda | Indikator pemuatan dan kestabilan tata letak | Usulan; belum diverifikasi |
| `PROFILE-EMPTY` | Profil dengan informasi minimum | Tampilan profil kosong | Usulan; belum diverifikasi |
| `PROFILE-COMPLETE` | Nama pengguna dan bio panjang | Pelipatan teks, elemen meluap, tata letak profil | Usulan; belum diverifikasi |
| `MAP-EMPTY` | Tidak ada hasil peta | Tampilan peta kosong | Usulan; belum diverifikasi |
| `MAP-MULTI` | Beberapa hasil peta | Penanda, pemilihan, kesesuaian daftar dan peta | Usulan; belum diverifikasi |
| `MAP-ERROR` | Data peta tidak tersedia | Kondisi kesalahan dan pemulihan | Usulan; belum diverifikasi |
| `ACTIVITY-EMPTY` | Tidak ada aktivitas | Tampilan aktivitas kosong | Usulan; belum diverifikasi |
| `ACTIVITY-MIXED` | Beberapa jenis aktivitas | Urutan, label, dan penanda waktu | Usulan; belum diverifikasi |
| `MESSAGE-EMPTY` | Tidak ada percakapan | Tampilan pesan kosong | Usulan; belum diverifikasi |
| `MESSAGE-MIXED` | Beberapa percakapan dan nama panjang | Tata letak daftar dan penanda pesan belum dibaca | Usulan; belum diverifikasi |

Jangan menguji fungsi dari fixture usulan sebelum fitur dan implementasi fixture-nya tersedia. Tandai kasus uji terkait sebagai **TERHALANG** atau **TIDAK BERLAKU** sesuai alasannya. Tampilan placeholder yang sudah ada tetap boleh diperiksa.

### 5.3 Input manual untuk pemeriksaan tata letak

Nilai berikut dapat diketik ke kolom input jika layar terkait tersedia. Nilai tersebut bukan data awal backend.

| ID | Input | Hal yang diperiksa |
|---|---|---|
| `TXT-01` | `Ari` | Teks pendek |
| `TXT-02` | `fixback_qa_user_2026` | Nama pengguna panjang |
| `TXT-03` | `This is a longer sample sentence to check wrapping and readability in the interface.` | Teks beberapa baris dan keterbacaan |
| `TXT-04` | Paragraf sepanjang 500 karakter | Perilaku teks panjang |
| `TXT-05` | `qa+mobile@example.test` | Format email |
| `TXT-06` | Input kosong atau hanya spasi | Validasi input kosong/spasi |
| `TXT-07` | `USER@EXAMPLE.TEST` | Perilaku normalisasi huruf besar/kecil |
| `TXT-08` | `123456` | Input OTP enam angka |

Jangan gunakan data pribadi, kata sandi sungguhan, atau alamat email milik orang nyata dalam tangkapan layar maupun laporan.

---

## 6. Matriks kasus uji fungsional

Isi kolom hasil dengan **LULUS**, **GAGAL**, **TERHALANG**, **TIDAK BERLAKU**, atau **BELUM DIUJI**. Setiap kegagalan harus memiliki bukti dan, bila perlu, ID laporan bug.

### 6.1 Masuk

| ID | Langkah uji | Hasil yang diharapkan | Prioritas | Hasil |
|---|---|---|---|---|
| `LG-01` | Buka aplikasi | Layar Masuk tampil dengan benar | P0 | |
| `LG-02` | Masuk dengan `success` / `Fixback123!` | Berhasil masuk dan membuka aplikasi | P0 | |
| `LG-03` | Kosongkan nama pengguna | Peringatan kolom wajib diisi muncul | P0 | |
| `LG-04` | Kosongkan kata sandi | Peringatan kolom wajib diisi muncul | P0 | |
| `LG-05` | Kosongkan kedua kolom | Peringatan yang sesuai muncul untuk kedua kolom | P0 | |
| `LG-06` | Gunakan `invalid_password` | Pesan umum kredensial tidak valid muncul | P0 | |
| `LG-07` | Gunakan `not_found` | Pesan publik sama dengan kasus kredensial tidak valid | P0 | |
| `LG-08` | Ubah visibilitas kata sandi | Kata sandi tampil/sembunyi sesuai pilihan | P1 | |
| `LG-09` | Ubah nama pengguna setelah validasi gagal | Nama pengguna tetap dapat diedit | P1 | |
| `LG-10` | Ubah kata sandi setelah validasi gagal | Kata sandi tetap dapat diedit | P1 | |
| `LG-11` | Gunakan `rate_limit` | Pengiriman diblokir dan pesan/hitung mundur tampil | P0 | |
| `LG-12` | Gunakan `timeout` | Pesan waktu habis tampil dan aplikasi tetap dapat digunakan | P1 | |
| `LG-13` | Gunakan `server_error` | Pesan kegagalan tampil tanpa membuat aplikasi crash | P1 | |
| `LG-14` | Tekan tombol masuk dengan Google | Perilaku belum tersedia/placeholder saat ini jelas; tidak crash | P1 | |
| `LG-15` | Tekan tombol masuk dengan Apple | Perilaku belum tersedia/placeholder saat ini jelas; tidak crash | P1 | |
| `LG-16` | Tekan tautan Pemulihan Akun | Membuka alur Pemulihan Akun | P0 | |
| `LG-17` | Tekan tombol Daftar | Membuka Pendaftaran Layer 1 | P0 | |
| `LG-18` | Tekan tombol masuk berulang kali | Tidak terjadi pengiriman atau navigasi ganda | P1 | |

### 6.2 Pendaftaran Layer 1

| ID | Langkah uji | Hasil yang diharapkan | Prioritas | Hasil |
|---|---|---|---|---|
| `RG1-01` | Buka Daftar | Layer 1 tampil | P0 | |
| `RG1-02` | Kirim email kosong | Peringatan kolom wajib diisi muncul | P0 | |
| `RG1-03` | Masukkan `invalid-format` | Pesan format tidak valid muncul | P0 | |
| `RG1-04` | Masukkan `qa@invalid-domain.test` | Pesan domain tidak valid muncul | P1 | |
| `RG1-05` | Masukkan `available@fixback.test` | Email diterima dan proses dapat dilanjutkan | P0 | |
| `RG1-06` | Masukkan `email_used@fixback.test` | Pesan email sudah digunakan muncul | P0 | |
| `RG1-07` | Pilih tindakan pemulihan dari konflik email | Pemulihan terbuka dengan konteks email terkait jika memang dirancang demikian | P0 | |
| `RG1-08` | Masukkan `email_rate_limit@fixback.test` | Pesan pembatasan percobaan muncul | P0 | |
| `RG1-09` | Masukkan `registration_timeout@fixback.test` | Pesan waktu habis muncul | P1 | |
| `RG1-10` | Masukkan `registration_server_error@fixback.test` | Pesan kesalahan tampil tanpa crash | P1 | |
| `RG1-11` | Gunakan email huruf kapital | Penanganan input konsisten dengan aturan normalisasi yang disepakati | P1 | |
| `RG1-12` | Tekan Lanjutkan berulang kali | Tidak terjadi pengiriman atau navigasi ganda | P1 | |

### 6.3 Pendaftaran Layer 2 (OTP)

Gunakan `available@fixback.test` untuk masuk ke alur ini.

| ID | Langkah uji | Hasil yang diharapkan | Prioritas | Hasil |
|---|---|---|---|---|
| `RG2-01` | Masuk ke Layer 2 | Konteks email yang benar ditampilkan | P0 | |
| `RG2-02` | Kirim OTP kosong | Verifikasi tidak berhasil | P0 | |
| `RG2-03` | Masukkan OTP yang belum lengkap | Verifikasi tidak berhasil | P0 | |
| `RG2-04` | Masukkan `111111` | Pesan OTP tidak valid muncul | P0 | |
| `RG2-05` | Masukkan `000000` | Pesan OTP kedaluwarsa muncul | P0 | |
| `RG2-06` | Masukkan `123456` | Proses berlanjut ke Layer 3 | P0 | |
| `RG2-07` | Tekan Kembali | Kembali ke Layer 1 tanpa crash | P1 | |
| `RG2-08` | Tunggu hingga jeda waktu selesai | Tombol kirim ulang aktif pada waktu yang benar | P1 | |
| `RG2-09` | Kirim ulang OTP | Penghitung jeda waktu dimulai kembali | P1 | |
| `RG2-10` | Lampaui batas kirim ulang | Pengiriman ulang berikutnya dibatasi | P0 | |
| `RG2-11` | Lampaui batas percobaan verifikasi yang salah | Pembatasan percobaan diterapkan | P0 | |
| `RG2-12` | Ketik berpindah antar kolom OTP | Fokus dan urutan angka benar | P1 | |
| `RG2-13` | Hapus satu angka OTP | Angka terhapus dengan benar dan fokus tetap dapat digunakan | P1 | |
| `RG2-14` | Tempel enam angka sekaligus | Semua angka masuk dalam urutan yang benar | P1 | |

### 6.4 Pendaftaran Layer 3

| ID | Langkah uji | Hasil yang diharapkan | Prioritas | Hasil |
|---|---|---|---|---|
| `RG3-01` | Masuk ke Layer 3 | Formulir detail akun tampil | P0 | |
| `RG3-02` | Kosongkan nama pengguna | Validasi muncul | P0 | |
| `RG3-03` | Kosongkan kata sandi | Validasi muncul | P0 | |
| `RG3-04` | Kosongkan konfirmasi kata sandi | Validasi muncul | P0 | |
| `RG3-05` | Masukkan konfirmasi yang berbeda | Petunjuk kecocokan kata sandi menunjukkan ketidakcocokan | P0 | |
| `RG3-06` | Masukkan konfirmasi yang sama | Status cocok ditampilkan dengan benar | P0 | |
| `RG3-07` | Ubah nama pengguna setelah mengisi kata sandi | Kata sandi tetap dapat diedit dan dipertahankan sesuai rancangan | P1 | |
| `RG3-08` | Ubah kata sandi setelah mengisi nama pengguna | Nama pengguna tetap dapat diedit dan dipertahankan sesuai rancangan | P1 | |
| `RG3-09` | Gunakan nama pengguna `taken_user` | Pesan nama pengguna sudah digunakan muncul saat dikirim | P0 | |
| `RG3-10` | Gunakan nama pengguna `blocked_user` | Pesan nama pengguna tidak valid muncul saat dikirim | P0 | |
| `RG3-11` | Gunakan kata sandi `Rejected1!` | Pesan kata sandi tidak valid muncul | P0 | |
| `RG3-12` | Tekan Ubah Email | Kembali ke Layer 1 | P0 | |
| `RG3-13` | Picu tindakan Buang Perubahan | Konfirmasi muncul sebelum perubahan dibuang | P0 | |
| `RG3-14` | Batalkan konfirmasi pembuangan | Input saat ini tetap tersimpan | P1 | |
| `RG3-15` | Konfirmasi pembuangan | Kembali ke layar asal yang dituju | P1 | |
| `RG3-16` | Kirim data valid | Simulasi pendaftaran selesai dan aplikasi terbuka | P0 | |
| `RG3-17` | Tekan tombol kirim berulang kali | Tidak terjadi pengiriman ganda | P1 | |

### 6.5 Pemulihan Akun Layer 1

| ID | Langkah uji | Hasil yang diharapkan | Prioritas | Hasil |
|---|---|---|---|---|
| `FA1-01` | Buka pemulihan dari halaman Masuk | Pemulihan Layer 1 tampil | P0 | |
| `FA1-02` | Kirim email kosong | Validasi muncul | P0 | |
| `FA1-03` | Masukkan email tidak valid | Validasi format muncul | P0 | |
| `FA1-04` | Masukkan `recovery@fixback.test` | Alur akun ditemukan berlanjut | P0 | |
| `FA1-05` | Masukkan `recovery_not_found@fixback.test` | Pesan akun tidak ditemukan muncul | P0 | |
| `FA1-06` | Masukkan `recovery_rate_limit@fixback.test` | Pesan pembatasan percobaan muncul | P0 | |
| `FA1-07` | Masukkan `recovery_timeout@fixback.test` | Pesan waktu habis muncul | P1 | |
| `FA1-08` | Masukkan `recovery_server_error@fixback.test` | Pesan kesalahan tampil tanpa crash | P1 | |
| `FA1-09` | Tekan Kembali | Kembali ke layar asal yang benar | P0 | |

### 6.6 Pemulihan Akun Layer 2 (OTP)

| ID | Langkah uji | Hasil yang diharapkan | Prioritas | Hasil |
|---|---|---|---|---|
| `FA2-01` | Masuk ke Layer 2 | Konteks email pemulihan yang benar tampil | P0 | |
| `FA2-02` | Masukkan `111111` | Pesan OTP tidak valid muncul | P0 | |
| `FA2-03` | Masukkan `000000` | Pesan OTP kedaluwarsa muncul | P0 | |
| `FA2-04` | Masukkan `123456` | Proses berlanjut ke Layer 3 | P0 | |
| `FA2-05` | Kirim ulang OTP | Penghitung jeda waktu dimulai kembali | P1 | |
| `FA2-06` | Lampaui batas kirim ulang | Pengiriman ulang berikutnya dibatasi | P0 | |
| `FA2-07` | Lampaui batas percobaan verifikasi yang salah | Pembatasan percobaan diterapkan | P0 | |
| `FA2-08` | Tekan Kembali/Keluar | Kembali ke layar asal yang dituju | P0 | |

### 6.7 Pemulihan Akun Layer 3

| ID | Langkah uji | Hasil yang diharapkan | Prioritas | Hasil |
|---|---|---|---|---|
| `FA3-01` | Masuk ke Layer 3 | Formulir pembaruan kredensial tampil | P0 | |
| `FA3-02` | Periksa nama pengguna saat formulir dibuka | Nama pengguna awal adalah `fixback_demo` | P1 | |
| `FA3-03` | Ubah nama pengguna ke nilai uji yang wajar | Pembaruan berhasil dalam alur debug | P0 | |
| `FA3-04` | Ubah nama pengguna menjadi `taken_user` | Pesan nama pengguna sudah digunakan muncul | P0 | |
| `FA3-05` | Ubah nama pengguna menjadi `blocked_user` | Pesan nama pengguna tidak valid muncul | P0 | |
| `FA3-06` | Ubah kata sandi menjadi `Rejected1!` | Pesan kata sandi tidak valid muncul | P0 | |
| `FA3-07` | Ubah kata sandi ke nilai uji yang valid | Pembaruan berhasil dalam alur debug | P0 | |
| `FA3-08` | Ubah nama pengguna dan kata sandi sekaligus | Kedua perubahan diterapkan | P0 | |
| `FA3-09` | Simpan tanpa mengubah kredensial | Aplikasi tidak menampilkan keberhasilan secara keliru | P1 | |
| `FA3-10` | Keluar sebelum selesai | Kembali ke layar asal tanpa crash | P0 | |
| `FA3-11` | Selesaikan pemulihan | Kembali ke halaman Masuk sesuai rancangan | P0 | |

### 6.8 Titik masuk dan kerangka aplikasi

Tab utama yang terlihat pada acuan adalah Beranda, Aktivitas, Peta, Pesan, dan Profil. Sebagian area konten masih berupa placeholder/dalam pengembangan. Uji perilaku yang benar-benar sudah diterapkan saja.

| ID | Langkah uji | Hasil yang diharapkan | Prioritas | Hasil |
|---|---|---|---|---|
| `AP-01` | Selesaikan proses Masuk yang berhasil | Kerangka aplikasi terbuka | P0 | |
| `AP-02` | Amati perpindahan dari Masuk ke aplikasi | Tidak ada layar kosong atau crash | P1 | |
| `AP-03` | Buka Beranda | Header dan konten/placeholder saat ini tampil | P0 | |
| `AP-04` | Buka Aktivitas | Layar saat ini tampil | P0 | |
| `AP-05` | Buka Peta | Layar saat ini tampil | P0 | |
| `AP-06` | Buka Pesan | Layar saat ini tampil | P0 | |
| `AP-07` | Buka Profil | Layar saat ini tampil | P0 | |
| `AP-08` | Berpindah di antara semua tab berulang kali | Tidak crash dan penanda tab terpilih tidak rusak | P0 | |
| `AP-09` | Kembali ke tab yang sebelumnya dibuka | Status layar konsisten dengan rancangan saat ini | P1 | |
| `AP-10` | Tekan kontrol pencarian Beranda | Tidak crash; perilaku placeholder saat ini jelas | P1 | |
| `AP-11` | Tekan kontrol filter Beranda | Tidak crash; perilaku placeholder saat ini jelas | P1 | |
| `AP-12` | Tekan kontrol lapisan Peta | Tidak crash; perilaku placeholder saat ini jelas | P1 | |
| `AP-13` | Tekan kontrol pengaturan Profil | Tidak crash; perilaku placeholder saat ini jelas | P1 | |
| `AP-14` | Muat ulang peramban | Perilaku sesi/rute konsisten dengan rancangan yang sudah diterapkan | P1 | |

### 6.9 Tampilan dan responsivitas

| ID | Layar/kondisi | Hasil yang diharapkan | Prioritas | Hasil |
|---|---|---|---|---|
| `UI-01` | Masuk pada 1366 × 768 | Tidak ada elemen meluap atau terpotong | P1 | |
| `UI-02` | Masuk pada 1280 × 720 | Tata letak tetap dapat digunakan | P1 | |
| `UI-03` | Masuk pada 360 × 800 | Kontrol tetap terlihat dan dapat digunakan | P0 | |
| `UI-04` | Papan ketik pada halaman Masuk terbuka | Kolom dan tindakan utama tetap dapat dijangkau | P0 | |
| `UI-05` | Papan ketik email Pendaftaran terbuka | Kolom dan tindakan tetap dapat dijangkau | P0 | |
| `UI-06` | Papan ketik OTP terbuka | Kontrol OTP tetap dapat digunakan | P0 | |
| `UI-07` | Papan ketik Pemulihan terbuka | Kolom dan tindakan tetap dapat dijangkau | P0 | |
| `UI-08` | Kerangka aplikasi pada layar sempit | Navigasi tidak meluap dari area layar | P0 | |
| `UI-09` | Berpindah tab | Penanda tab terpilih sesuai | P1 | |
| `UI-10` | Gulir setiap layar yang tersedia | Tidak ada kesalahan tampilan atau gulir yang macet | P1 | |
| `UI-11` | Muat ulang peramban | Tata letak tidak rusak atau kosong | P1 | |
| `UI-12` | Pembesaran peramban 125% dan 150% | Kontrol penting tetap dapat digunakan | P2 | |

---

## 7. Matriks kemudahan penggunaan dan pengalaman pengguna

Matriks ini terpisah dari pengujian fungsi. Sebuah layar dapat lulus pengujian fungsional, tetapi tetap membingungkan, sulit, atau tidak nyaman digunakan.

### 7.1 Skala penilaian

| Nilai | Arti |
|---:|---|
| 1 | Sangat buruk / masalah berat |
| 2 | Buruk / hambatan sering terjadi |
| 3 | Cukup, tetapi perlu ditingkatkan |
| 4 | Baik / hambatan kecil |
| 5 | Sangat baik / jelas dan nyaman |
| T/O | Tidak diamati atau tidak berlaku |

Untuk pernyataan positif, nilai yang lebih tinggi berarti lebih baik. Pada matriks kebingungan, butir ditulis sebagai masalah sehingga nilai yang lebih tinggi berarti kebingungan semakin besar. Perbedaan ini harus dipertahankan saat menghitung rata-rata.

### 7.2 Matriks kebingungan / hambatan kognitif

Tujuan: mengetahui apakah pengguna memahami tujuan layar, apa yang baru saja terjadi, dan tindakan apa yang perlu dilakukan berikutnya. **Nilai rata-rata yang lebih rendah lebih baik.** Setiap nilai 4 atau 5 harus diberi catatan dan, bila memungkinkan, tangkapan layar.

| ID | Titik pemeriksaan | Pertanyaan untuk pengguna | Nilai 1–5 / T/O | Bukti / catatan |
|---|---|---|---|---|
| `CF-01` | Tujuan halaman | Apakah tujuan halaman ini tidak jelas? | | |
| `CF-02` | Tindakan utama | Apakah tindakan yang harus dilakukan terlebih dahulu tidak jelas? | | |
| `CF-03` | Label | Apakah label kolom atau tombol memiliki makna ambigu? | | |
| `CF-04` | Validasi | Apakah alasan input ditolak tidak jelas? | | |
| `CF-05` | Pemulihan kesalahan | Apakah cara memulihkan diri dari kesalahan tidak jelas? | | |
| `CF-06` | Navigasi | Apakah tujuan tombol Kembali, Keluar, atau Batal tidak jelas? | | |
| `CF-07` | Kemajuan | Apakah langkah Pendaftaran/Pemulihan yang sedang aktif tidak jelas? | | |
| `CF-08` | Umpan balik | Apakah tidak jelas suatu tindakan berhasil, gagal, atau sedang diproses? | | |
| `CF-09` | Istilah | Apakah istilah teknis atau istilah asing digunakan tanpa penjelasan? | | |
| `CF-10` | Kejelasan placeholder | Apakah tidak jelas bahwa layar/kontrol masih belum selesai atau sudah dapat digunakan? | | |

### 7.3 Matriks kemudahan penggunaan

Tujuan: mengukur seberapa mudah pengguna menyelesaikan tugas umum. **Nilai rata-rata yang lebih tinggi lebih baik.** Nilai 1 atau 2 perlu ditelusuri.

| ID | Titik pemeriksaan | Pertanyaan untuk pengguna | Nilai 1–5 / T/O | Bukti / catatan |
|---|---|---|---|---|
| `EU-01` | Kemudahan ditemukan | Apakah pengguna dapat menemukan tindakan utama dengan cepat? | | |
| `EU-02` | Pengisian input | Apakah pengisian teks/email/kata sandi mudah dilakukan? | | |
| `EU-03` | Koreksi input | Apakah pengguna dapat memperbaiki input tanpa mengulang seluruh alur? | | |
| `EU-04` | Validasi | Apakah validasi membantu pengguna memperbaiki masalah? | | |
| `EU-05` | OTP | Apakah memasukkan, menghapus, dan menempel OTP mudah dilakukan? | | |
| `EU-06` | Navigasi | Apakah pengguna dapat berpindah Kembali/Lanjut tanpa kehilangan data yang seharusnya tersimpan? | | |
| `EU-07` | Pemulihan | Apakah pengguna dapat pulih dengan mudah setelah percobaan gagal? | | |
| `EU-08` | Pengulangan | Apakah tugas berulang dapat diselesaikan tanpa langkah yang tidak perlu? | | |
| `EU-09` | Responsivitas | Apakah pengguna dapat menyelesaikan tugas pada ukuran layar sempit? | | |
| `EU-10` | Penyelesaian | Apakah tanda bahwa tugas telah selesai terlihat jelas? | | |

### 7.4 Matriks kenyamanan dan kendali yang dirasakan

Tujuan: menilai apakah antarmuka terasa tenang, dapat diprediksi, menghargai pengguna, dan tetap berada dalam kendali pengguna. **Nilai rata-rata yang lebih tinggi lebih baik.** Nilai rendah perlu disertai alasan yang diamati.

| ID | Titik pemeriksaan | Pertanyaan untuk pengguna | Nilai 1–5 / T/O | Bukti / catatan |
|---|---|---|---|---|
| `UC-01` | Ketenangan visual | Apakah layar menghindari elemen visual yang tidak perlu? | | |
| `UC-02` | Keterbacaan | Apakah ukuran teks, kontras, dan jarak antarelemen terasa nyaman? | | |
| `UC-03` | Nada umpan balik | Apakah pesan kesalahan dan pemberitahuan jelas tanpa terasa agresif? | | |
| `UC-04` | Gerakan | Apakah transisi dan animasi terasa nyaman serta tidak mengganggu? | | |
| `UC-05` | Kendali | Apakah pengguna merasa memiliki kendali atas tindakan Kembali, Keluar, Batal, dan Simpan? | | |
| `UC-06` | Penyimpanan input | Apakah jelas kapan data yang sudah diisi akan disimpan atau dibuang? | | |
| `UC-07` | Waktu tunggu | Apakah umpan balik pemuatan/pembatasan percobaan menjelaskan bahwa aplikasi sedang menunggu? | | |
| `UC-08` | Petunjuk privasi | Apakah antarmuka menghindari permintaan informasi yang tidak relevan atau tidak diperlukan? | | |
| `UC-09` | Konsistensi | Apakah kontrol sejenis berperilaku konsisten di berbagai layar? | | |
| `UC-10` | Keyakinan | Apakah pengguna yakin tindakan yang dimaksud benar-benar telah dilakukan? | | |

### 7.5 Pengamatan kemudahan penggunaan berbasis tugas

Libatkan setidaknya satu penguji yang belum pernah melihat alur tersebut. Minta penguji menyelesaikan tugas tanpa arahan. Pengamat tidak boleh menjelaskan bagian mana yang harus diklik pada percobaan pertama.

| ID | Tugas | Selesai? | Waktu | Salah langkah / keraguan | Komentar pengguna |
|---|---|---|---|---|---|
| `OBS-01` | Masuk menggunakan fixture sukses | | | | |
| `OBS-02` | Pulihkan alur setelah kata sandi tidak valid | | | | |
| `OBS-03` | Mulai Pendaftaran dan lanjut hingga OTP | | | | |
| `OBS-04` | Selesaikan Pendaftaran menggunakan OTP debug yang valid | | | | |
| `OBS-05` | Mulai Pemulihan Akun dan lanjut hingga OTP pemulihan | | | | |
| `OBS-06` | Selesaikan pemulihan dan kembali ke halaman Masuk | | | | |
| `OBS-07` | Jelajahi kelima tab aplikasi | | | | |

Jika bantuan diperlukan, catat titik persis ketika penguji mulai membutuhkannya. Setelah itu, izinkan percobaan kedua.

---

## 8. Matriks pemeriksaan kualitas pendukung

Isi hasil dengan LULUS/GAGAL/TERHALANG/TIDAK BERLAKU/BELUM DIUJI dan tulis catatan bila ada masalah.

### 8.1 Konsistensi visual

| ID | Hal yang diperiksa | Hasil | Catatan |
|---|---|---|---|
| `VC-01` | Penempatan logo dan identitas merek konsisten | | |
| `VC-02` | Hierarki tipografi konsisten | | |
| `VC-03` | Jarak antar komponen sejenis konsisten | | |
| `VC-04` | Tindakan utama dan sekunder dapat dibedakan secara visual | | |
| `VC-05` | Pesan kesalahan, peringatan, informasi, dan keberhasilan dapat dibedakan | | |
| `VC-06` | Tampilan terang/gelap selaras pada bagian yang mendukungnya | | |
| `VC-07` | Tidak ada teks terpotong, kontrol bertumpuk, atau elemen meluap | | |
| `VC-08` | Halaman placeholder terlihat disengaja dan mudah dipahami | | |

### 8.2 Aksesibilitas dan input

| ID | Hal yang diperiksa | Hasil | Catatan |
|---|---|---|---|
| `AX-01` | Teks memiliki kontras yang memadai | | |
| `AX-02` | Teks penting terbaca pada pembesaran normal | | |
| `AX-03` | Kolom input memiliki label yang mudah dipahami | | |
| `AX-04` | Status fokus terlihat saat bernavigasi menggunakan papan ketik | | |
| `AX-05` | Urutan perpindahan dengan tombol Tab masuk akal | | |
| `AX-06` | Tombol dapat diaktifkan menggunakan papan ketik jika relevan | | |
| `AX-07` | Kontrol visibilitas kata sandi memiliki label yang mudah dipahami | | |
| `AX-08` | Pesan kesalahan tidak disampaikan hanya melalui warna | | |
| `AX-09` | OTP dapat dimasukkan dan diperbaiki tanpa hanya mengandalkan tetikus/sentuhan | | |
| `AX-10` | Pembesaran peramban tidak menyembunyikan tindakan penting | | |

### 8.3 Navigasi dan status

| ID | Hal yang diperiksa | Hasil | Catatan |
|---|---|---|---|
| `NV-01` | Tombol Kembali menuju layar sebelumnya yang diharapkan | | |
| `NV-02` | Tombol Keluar menuju layar asal yang dituju | | |
| `NV-03` | Tombol Batal tidak membuang data sebelum ada konfirmasi | | |
| `NV-04` | Konfirmasi menjalankan perpindahan yang dimaksud | | |
| `NV-05` | Ketukan berulang tidak menimbulkan perpindahan ganda | | |
| `NV-06` | Tab yang terpilih sesuai dengan layar yang ditampilkan | | |
| `NV-07` | Perilaku saat memuat ulang mudah dipahami dan stabil | | |
| `NV-08` | Kondisi kesalahan tidak membuat pengguna terjebak | | |

### 8.4 Stabilitas dan ketahanan

| ID | Hal yang diperiksa | Hasil | Catatan |
|---|---|---|---|
| `RS-01` | Aplikasi dimulai tanpa kesalahan yang tidak tertangani | | |
| `RS-02` | Perpindahan tab berulang tidak menyebabkan aplikasi crash | | |
| `RS-03` | Pengiriman formulir berulang ditangani dengan aman | | |
| `RS-04` | Kondisi waktu habis tidak membuat antarmuka terus memuat tanpa akhir | | |
| `RS-05` | Simulasi kesalahan server tidak membuat antarmuka crash | | |
| `RS-06` | Pembatasan percobaan mencegah pengiriman ulang secara langsung | | |
| `RS-07` | Teks panjang tidak merusak tata letak | | |
| `RS-08` | Layar sempit tidak membuat kontrol utama sulit dijangkau | | |

### 8.5 Pengamatan privasi dan penanganan data

Matriks ini hanya untuk pengamatan pada tingkat antarmuka, bukan audit keamanan.

| ID | Hal yang diperiksa | Hasil | Catatan |
|---|---|---|---|
| `PV-01` | Kata sandi disamarkan secara bawaan | | |
| `PV-02` | Kata sandi tidak ditampilkan dalam pesan kesalahan yang terlihat | | |
| `PV-03` | Pesan kesalahan Masuk tidak membocorkan apakah nama pengguna terdaftar | | |
| `PV-04` | Tangkapan layar/laporan tidak memuat data pribadi sungguhan | | |
| `PV-05` | Aplikasi tidak meminta izin yang tidak relevan selama alur yang diuji | | |
| `PV-06` | Pengguna memahami kapan data akan dibuang saat keluar | | |
| `PV-07` | Perilaku fixture debug tidak disalahartikan sebagai perilaku akun produksi | | |

---

## 9. Templat laporan bug

Buat satu laporan untuk setiap bug yang berbeda. Jangan menggabungkan bug yang tidak saling berkaitan dalam satu laporan.

```markdown
# FIXBACK Mobile QA — Laporan Bug

**ID Bug:** BUG-XXX
**Penguji:**
**Tanggal:**
**Commit:**
**Platform / Peramban:**
**Ukuran area tampilan:**
**Modul:**
**ID Kasus Uji:**

## Ringkasan
[Deskripsi singkat satu baris]

## Tingkat keparahan
[Kritis / Tinggi / Sedang / Rendah]

## Prioritas
[P0 / P1 / P2]

## Prasyarat
[Status awal, fixture, atau konteks navigasi yang diperlukan]

## Langkah untuk mereproduksi
1.
2.
3.

## Hasil yang diharapkan
[Perilaku yang seharusnya terjadi]

## Hasil aktual
[Perilaku yang benar-benar terjadi]

## Konsistensi kemunculan
[Selalu / Kadang-kadang / Sekali]

## Bukti
- Tangkapan layar:
- Rekaman layar:
- Keluaran konsol/pesan kesalahan:

## Catatan tambahan
[Pengamatan tambahan yang berguna]

**Status:** Terbuka / Sedang diperiksa / Diperbaiki / Uji ulang / Ditutup
```

### Aturan pelaporan bug

- Sertakan ID kasus uji secara tepat.
- Sertakan hash commit yang diuji.
- Sertakan input fixture yang digunakan, tetapi jangan pernah menyertakan kredensial sungguhan.
- Catat hasil yang diharapkan dan hasil aktual secara terpisah.
- Ambil tangkapan layar penuh jika konteks tata letak diperlukan untuk memahami bug.
- Jangan hanya menulis "rusak" tanpa menjelaskan kejadian sebenarnya.
- Jangan menyebut masalah sebagai bug backend jika tidak ada bukti dari sisi backend.

---

## 10. Ringkasan pelaksanaan pengujian

Gunakan templat berikut setelah seluruh sesi selesai.

```markdown
# FIXBACK Mobile User — Ringkasan Pelaksanaan QA

**Penguji:**
**Tanggal mulai:**
**Tanggal selesai:**
**Repositori:** manintexxas/Fixback
**Branch:** main
**Commit:**
**Sistem operasi:**
**Peramban:**
**Versi peramban:**
**Ukuran layar:**

## Hasil pengujian fungsional

| Modul | Jumlah | Lulus | Gagal | Terhalang | Tidak berlaku | Belum diuji |
|---|---:|---:|---:|---:|---:|---:|
| Masuk | 18 | | | | | |
| Pendaftaran Layer 1 | 12 | | | | | |
| Pendaftaran Layer 2 | 14 | | | | | |
| Pendaftaran Layer 3 | 17 | | | | | |
| Pemulihan Akun Layer 1 | 9 | | | | | |
| Pemulihan Akun Layer 2 | 8 | | | | | |
| Pemulihan Akun Layer 3 | 11 | | | | | |
| Titik Masuk dan Kerangka Aplikasi | 14 | | | | | |
| Tampilan / Responsivitas | 12 | | | | | |

## Nilai kemudahan penggunaan

| Matriks | Nilai rata-rata | Interpretasi / catatan |
|---|---:|---|
| Kebingungan (lebih rendah lebih baik) | | |
| Kemudahan (lebih tinggi lebih baik) | | |
| Kenyamanan (lebih tinggi lebih baik) | | |

## Matriks pendukung

| Matriks | Butir diperiksa | Masalah ditemukan |
|---|---:|---:|
| Konsistensi visual | | |
| Aksesibilitas dan input | | |
| Navigasi dan status | | |
| Stabilitas dan ketahanan | | |
| Pengamatan privasi | | |

## Bug yang ditemukan
- Kritis:
- Tinggi:
- Sedang:
- Rendah:
- Jumlah laporan bug:

## Penghambat
1.
2.

## Rekomendasi akhir
- [ ] Siap ditinjau pengembang
- [ ] Perlu perbaikan bug
- [ ] Perlu pengujian ulang
- [ ] Terhalang masalah lingkungan
- [ ] Bukti belum cukup untuk menarik kesimpulan

## Catatan penguji
[Ringkasan pengamatan penting]
```

---

## 11. Urutan pelaksanaan yang disarankan

| Putaran | Fokus | Hasil yang harus dicatat |
|---:|---|---|
| 0 | Persiapan lingkungan dan pemeriksaan otomatis | Catatan persiapan serta hasil `flutter analyze` dan `flutter test` |
| 1 | Masuk dan Pendaftaran | Hasil kasus uji fungsional dan laporan bug |
| 2 | Pemulihan Akun dan pembaruan kredensial | Hasil kasus uji fungsional dan laporan bug |
| 3 | Kerangka aplikasi dan navigasi yang terlihat | Hasil pemeriksaan navigasi dan stabilitas |
| 4 | Responsivitas, tampilan, dan aksesibilitas | Hasil matriks pemeriksaan pendukung |
| 5 | Kebingungan, kemudahan, kenyamanan, dan pengamatan tugas | Temuan pengalaman pengguna |
| 6 | Uji ulang bug yang sudah diperbaiki | Bukti pengujian ulang dan status penutupan bug |

Jalankan kasus P0 terlebih dahulu. Jika kasus P0 gagal, segera laporkan. Lanjutkan kasus lain yang tidak bergantung pada kasus tersebut selama aman, tetapi jangan menyembunyikan penghambat kritis di dalam ringkasan akhir.

---

## 12. Prinsip akhir QA

1. Penguji QA tidak mengubah kode sumber aplikasi.
2. Penguji mencatat commit yang benar-benar diuji.
3. Penguji hanya menggunakan fixture debug terdokumentasi untuk simulasi autentikasi.
4. Penguji membedakan perilaku yang sudah diterapkan, placeholder, dan fixture usulan untuk masa mendatang.
5. Penguji melaporkan perilaku yang diamati, bukan asumsi tentang implementasi internal.
6. Satu kasus uji memiliki satu hasil.
7. Satu bug yang berbeda memiliki satu laporan bug tersendiri.
8. Penilaian kemudahan penggunaan wajib disertai alasan jika nilainya 1, 2, atau 5.
9. Hasil LULUS pada pengujian fungsional tidak otomatis berarti pengalaman pengguna sudah mudah atau nyaman.
10. Hasil LULUS pada fixture debug tidak membuktikan perilaku backend produksi.
11. TERHALANG dan BELUM DIUJI bukanlah LULUS.
12. Perbaikan belum dapat dinyatakan selesai sampai kasus uji terkait diulang pada build yang sudah diverifikasi.
