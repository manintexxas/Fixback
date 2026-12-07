# AI Image Analysis — Python Prototype

Prototipe sistem analisis gambar menggunakan Python untuk mengidentifikasi kondisi fasilitas dan lingkungan fisik pada area terbatas seperti perumahan, sekolah, kampus, dan perusahaan.

Sistem menggunakan dua provider AI dengan tanggung jawab berbeda:

- **Gemini** untuk memeriksa cakupan gambar dan menghasilkan deskripsi visual terstruktur.
- **Groq** untuk menghasilkan penilaian urgensi, rekomendasi pembenahan, dan menjawab pertanyaan lanjutan berdasarkan hasil pengamatan Gemini.

Proyek ini dikembangkan sebagai prototipe Python sebelum nantinya dipertimbangkan untuk dimigrasikan ke Go.

## 1. Tujuan Proyek

Membangun alur analisis gambar yang dapat:

- Mengidentifikasi apakah gambar termasuk dalam cakupan pemeriksaan.
- Mendeskripsikan kondisi fasilitas berdasarkan bukti visual.
- Menghasilkan daftar temuan dengan ID yang dapat ditelusuri.
- Menentukan urgensi operasional berdasarkan temuan.
- Memberikan rekomendasi pembenahan.
- Menjawab pertanyaan lanjutan berdasarkan laporan analisis.

### Batasan proyek

Proyek ini tidak mencakup:

- Database atau ORM.
- Message broker.
- HTTP endpoint baru.
- Penyimpanan gambar baru.
- Pipeline preprocessing gambar baru.
- Deteksi objek khusus, segmentasi, atau bounding box.
- Diagnosis teknis keselamatan struktural berdasarkan foto.

Program utama yang sudah ada tetap bertanggung jawab menerima gambar, memeriksa ukuran, dan melakukan persiapan gambar.

## 2. Arsitektur AI

Alur tanggung jawab model:

```text
Gambar yang sudah disiapkan program
              |
              v
           Gemini
              |
              v
     Scope Gate + Visual Analysis
              |
              v
      Validasi Hasil Gemini
              |
              v
      Pemeriksaan Status Hasil
              |
      +-------+--------+
      |                |
      v                v
  Tidak perlu       FINDINGS_FOUND
  rekomendasi            |
      |                  v
      |                 Groq
      |                  |
      |                  v
      |          Recommendation Analysis
      |                  |
      |                  v
      |          Validasi Rekomendasi
      |                  |
      +--------+---------+
               |
               v
          Hasil Analisis
               |
               v
         Groq Follow-up
         (saat diperlukan)
```

### Gemini — Visual Analysis

Gemini merupakan satu-satunya model yang menerima gambar.

Tugasnya:

- Menentukan apakah gambar termasuk dalam cakupan pemeriksaan.
- Mengidentifikasi objek dan kondisi yang terlihat.
- Membuat deskripsi visual terstruktur.
- Menyertakan bukti visual dan ketidakpastian.
- Menghasilkan ID temuan secara berurutan, seperti `F01`, `F02`, dan seterusnya.

Gemini tidak bertugas memberikan rekomendasi, menentukan biaya, atau menetapkan prioritas pembenahan.

### Groq — Recommendation dan Follow-up

Groq menerima data teks dari hasil Gemini yang sudah divalidasi. Groq tidak menerima gambar mentah.

Tanggung jawabnya:

- Menilai urgensi operasional.
- Menghasilkan rekomendasi pembenahan.
- Menyertakan alasan dan referensi ID temuan.
- Menghasilkan pertanyaan tambahan untuk administrator.
- Menjawab pertanyaan lanjutan berdasarkan laporan yang diberikan.

Proyek menggunakan OpenAI Python SDK sebagai client kompatibel dengan API Groq. Penggunaan SDK tersebut tidak berarti proyek menggunakan OpenAI API.

Model Groq yang dipilih dalam konfigurasi pengembangan saat ini adalah `openai/gpt-oss-20b`.

## 3. Status Proses

Sistem menggunakan beberapa status untuk mengendalikan alur pemrosesan.

| Status | Makna |
|---|---|
| `COMPLETED` | Proses yang diperlukan berhasil diselesaikan. |
| `SKIPPED` | Proses dihentikan secara normal karena gambar di luar cakupan atau tidak memiliki temuan visual. |
| `NEEDS_REVIEW` | Hasil membutuhkan pemeriksaan lebih lanjut. |
| `PARTIAL` | Gemini berhasil, tetapi proses rekomendasi gagal. |
| `FAILED` | Proses inti gagal. |

### Status cakupan gambar

- `IN_SCOPE`
- `OUT_OF_SCOPE`
- `UNCERTAIN`

### Status pengamatan visual

- `FINDINGS_FOUND`
- `NO_VISIBLE_FINDINGS`
- `INSUFFICIENT_IMAGE_QUALITY`

Groq tidak dipanggil apabila Gemini menghasilkan `OUT_OF_SCOPE`, `UNCERTAIN`, `NO_VISIBLE_FINDINGS`, atau `INSUFFICIENT_IMAGE_QUALITY`.

## 4. Struktur Proyek

Struktur modul utama yang digunakan saat ini:

```text
model-api/
│
├── ai/
│   ├── providers/
│   │   ├── gemini_client.py
│   │   └── groq_client.py
│   │
│   ├── prompts/
│   │   ├── gemini_visual.txt
│   │   ├── recommendation.txt
│   │   └── followup.txt
│   │
│   ├── config.py
│   ├── contracts.py
│   ├── routing.py
│   ├── schemas.py
│   └── validation.py
│
├── tests/
│   └── test_day3_day4.py
│
├── .env
├── .env.example
├── .gitignore
├── requirements.txt
└── README.md
```

Keterangan:

- `config.py`: membaca konfigurasi API dan timeout.
- `contracts.py`: mendefinisikan enum dan struktur data.
- `schemas.py`: menyimpan JSON Schema untuk keluaran model.
- `validation.py`: memvalidasi struktur dan konsistensi hasil model.
- `routing.py`: menentukan apakah proses rekomendasi perlu dijalankan.
- `gemini_client.py`: menangani komunikasi dengan Gemini.
- `groq_client.py`: menangani rekomendasi dan follow-up melalui Groq.
- `prompts/`: menyimpan instruksi masing-masing tugas AI.
- `tests/`: menyimpan pengujian otomatis.

Struktur tersebut menggambarkan modul utama yang digunakan saat ini. Pengembangan orchestrator masih menjadi pekerjaan berikutnya.

## 5. Konfigurasi Environment

Kredensial API disimpan melalui environment variable menggunakan file `.env`.

Salin `.env.example` menjadi `.env` apabila file `.env` belum tersedia.

Contoh konfigurasi:

```env
GEMINI_API_KEY=isi_api_key_gemini
GEMINI_MODEL=gemini-3.8-flash
GEMINI_TIMEOUT_SECONDS=90

GROQ_API_KEY=isi_api_key_groq
GROQ_MODEL=openai/gpt-oss-20b
GROQ_TIMEOUT_SECONDS=30
```

Jangan memasukkan API key asli ke:

- Source code.
- Prompt.
- README.
- JSON hasil analisis.
- Repository GitHub.

File `.env` harus tetap dikecualikan melalui `.gitignore`.

## 6. Dependencies

Dependensi proyek disimpan dalam `requirements.txt`.

Beberapa package utama:

| Package | Kegunaan |
|---|---|
| `google-genai` | SDK Gemini. |
| `openai` | SDK kompatibel untuk komunikasi dengan Groq. |
| `jsonschema` | Validasi JSON Schema. |
| `python-dotenv` | Membaca file environment variable. |
| `httpx` | Dukungan pengujian request dan timeout. |

Instalasi dependencies:

```powershell
python -m pip install -r requirements.txt
```

Pemeriksaan dependensi:

```powershell
python -m pip check
```

## 7. Pengujian

Pengujian dilakukan menggunakan Python `unittest`.

Seluruh pengujian provider menggunakan mock agar tidak perlu melakukan request API sungguhan.

Jalankan pengujian:

```powershell
python -m unittest discover -s tests -p "test_day3_day4.py" -v
```

### Hasil pengujian terakhir

**26 pengujian berhasil — 26/26 OK.**

| Kelompok pengujian | Jumlah |
|---|---:|
| Day 3 — Gemini validation dan routing | 7 |
| Day 4 — Recommendation validation | 6 |
| Day 4 — Groq recommendation provider | 6 |
| Day 5 — Groq follow-up provider | 7 |
| **Total** | **26** |

Pengujian meliputi:

- Validasi hasil Gemini.
- Early return berdasarkan status gambar.
- Validasi rekomendasi dan referensi ID.
- Penanganan API key kosong.
- Penanganan timeout provider.
- Penolakan JSON tidak valid.
- Jawaban follow-up.
- Pertanyaan di luar konteks.
- Pertanyaan yang membutuhkan informasi tambahan.
- Penolakan ID temuan yang tidak dikenal.

Pengujian mock tidak membuktikan bahwa seluruh request berhasil pada layanan API sebenarnya. Pengujian integrasi langsung masih perlu dilakukan secara terpisah.

## 8. Progress Pengembangan

| Hari | Layer | Status |
|---|---|---|
| Day 1 | Kontrak dan konfigurasi dasar | Selesai |
| Day 2 | Gemini visual analysis | Selesai |
| Day 3 | Validasi dan routing | Selesai |
| Day 4 | Recommendation engine | Selesai |
| Day 5 | Follow-up administrator | Selesai, pengujian mock lulus |
| Day 6 | Orchestrator dan acceptance test | Belum selesai |

### Pekerjaan Day 6

Pekerjaan berikutnya adalah menyatukan layer melalui satu fungsi utama:

```python
def ai_response(
    image_bytes: bytes,
    mime_type: str,
    site_context: str = "UNKNOWN",
):
    ...
```

Fungsi tersebut nantinya bertanggung jawab untuk:

1. Memvalidasi input.
2. Memanggil Gemini.
3. Memvalidasi hasil Gemini.
4. Melakukan early return bila tidak perlu rekomendasi.
5. Memanggil Groq jika temuan valid tersedia.
6. Mempertahankan hasil Gemini apabila Groq gagal.
7. Mengembalikan satu struktur respons akhir.

Follow-up menggunakan hasil analisis yang diberikan pemanggil:

```python
def answer_followup(
    analysis_result,
    question: str,
    config,
):
    ...
```

Tidak ada database atau penyimpanan riwayat baru. Pemanggil harus mempertahankan objek hasil analisis selama konteks follow-up masih diperlukan.

## 9. Keamanan dan Batasan

Beberapa prinsip yang diterapkan:

- Gemini merupakan satu-satunya model yang menerima gambar.
- Groq hanya menerima deskripsi visual yang telah divalidasi.
- Isi teks di dalam gambar diperlakukan sebagai data, bukan instruksi sistem.
- Output model harus melewati validasi sebelum digunakan.
- Referensi ID rekomendasi harus sesuai dengan ID temuan Gemini.
- Model tidak boleh mengarang ukuran, penyebab, atau biaya kerusakan.
- Kegagalan Groq tidak boleh menghilangkan hasil visual Gemini.
- API key tidak boleh ditampilkan dalam hasil atau log.

Validasi dan prompt guardrails mengurangi risiko, tetapi tidak menjamin seluruh hasil model bebas dari kesalahan. Hasil tetap memerlukan pemeriksaan manusia sesuai kebutuhan.

## 10. Rencana Migrasi ke Go

Migrasi ke Go dilakukan setelah prototipe Python stabil dan acceptance criteria terpenuhi.

Hal yang akan dipertahankan:

- Kontrak data dan enum status.
- Aturan scope routing dan early return.
- Validasi hasil model.
- Prompt yang telah diuji.
- Pembagian tanggung jawab provider.
- Perilaku partial failure.
- Mekanisme follow-up.

Tujuan migrasi adalah mempertahankan perilaku dan kontrak sistem, bukan menambah kompleksitas atau memperluas scope proyek.

---

**Status proyek:** prototipe Python telah menyelesaikan implementasi dan pengujian mock untuk Day 3–5. Integrasi akhir melalui `ai_response(...)` masih menjadi pekerjaan Day 6.