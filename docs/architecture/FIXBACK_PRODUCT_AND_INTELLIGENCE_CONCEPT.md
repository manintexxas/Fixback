# FIXBACK - Product Identity & Civic Intelligence Concept

> **Document status:** Working Concept / Draft  
> **Version:** 0.1.0  
> **Date:** 12 December 2026  
> **Scope:** Product direction, Feed and Ticketing, evidence validation, ML/NLP, dataset lifecycle, and operating principles.  
> **Implementation status:** Conceptual baseline only. This document does not claim that the proposed product or ML capabilities have been implemented.

---

## 1. Purpose and status

Dokumen ini menjadi acuan bersama agar diskusi dan pengembangan FIXBACK tetap berada pada arah yang sama. Dokumen merangkum konsep yang telah dibahas, membedakan arah yang sudah dinyatakan pengguna dari usulan yang masih perlu diuji, dan memberi batas agar konsep tidak melebar menjadi produk yang berbeda.

Dokumen ini bukan spesifikasi API, database migration, model card, atau implementation plan final. Detail teknis dibuat setelah konsep disetujui dan kebutuhan implementasinya diperiksa terhadap source code repository.

Gunakan status berikut:
- **Direction stated:** arah yang secara eksplisit dinyatakan pengguna.
- **Working proposal:** rancangan yang masuk akal untuk diuji, belum menjadi keputusan final.
- **Open decision:** membutuhkan pembahasan atau bukti sebelum dikunci.
- **Out of current scope:** bukan fokus tahap konsep saat ini.

Jangan mengubah working proposal menjadi keputusan final tanpa persetujuan.

## 2. Product identity

### 2.1 Arah identitas

FIXBACK tetap merupakan aplikasi Civic-Tech berbasis kontribusi masyarakat. Produk tidak diarahkan menjadi sistem pengelolaan pekerjaan instansi, dashboard admin sebagai pusat produk, aplikasi navigasi, atau social network generik.

**Rumusan kerja identitas:**

> FIXBACK adalah aplikasi Civic-Tech berbasis komunitas yang mengumpulkan dan menghubungkan observasi masyarakat mengenai kondisi lokasi, fasilitas, dan lingkungan publik, lalu menyajikan informasi yang telah melalui pemeriksaan bukti secara transparan.

Nilai utama bukan sekadar mengumpulkan laporan. Nilainya adalah membuat kontribusi masyarakat dapat ditemukan, dihubungkan dengan informasi relevan, diperbarui dari waktu ke waktu, dan ditampilkan dengan tingkat kepastian yang jujur.

### 2.2 Masalah yang ingin diselesaikan

Informasi tentang kondisi ruang publik dan fasilitas tersebar di post, komentar, foto, percakapan komunitas, sumber resmi, dan layanan data eksternal. Informasi tersebut sering tidak terhubung, tidak memiliki konteks waktu/lokasi yang memadai, sulit dibedakan antara klaim dan bukti, serta dapat menjadi usang tanpa diketahui pengguna.

FIXBACK ingin membantu mengatasi kesenjangan tersebut dengan:
1. menyediakan ruang kontribusi yang mudah digunakan;
2. menghubungkan kontribusi yang membahas kondisi atau masalah yang sama;
3. menilai kualitas, konteks, kebaruan, dan hubungan antar-bukti;
4. menyajikan hasilnya melalui peta/Ticket dengan status yang dapat dipahami;
5. mempertahankan riwayat perubahan dan ketidakpastian informasi.

### 2.3 Batas domain

Arah domain utama adalah informasi tentang kondisi lokasi, fasilitas, dan lingkungan publik. Contoh awal meliputi kerusakan jalan, fasilitas tidak berfungsi, genangan, pembongkaran atau pekerjaan jalan, gangguan akses, penerangan, dan kondisi ruang publik lainnya.

Feed dapat menampung ekspresi pengguna dengan format fleksibel. Namun, tidak semua konten harus diproses menjadi informasi civic atau ditampilkan sebagai Ticket. Konten yang tidak relevan tetap tunduk pada kebijakan Feed dan moderasi.

FIXBACK tidak perlu mengambil alih fungsi penyedia navigasi, peta umum, mesin pencari, atau media sosial umum. API eksternal memperkaya konteks, bukan memperluas produk menjadi agregator segala topik.

## 3. Core product experience: Feed and Ticketing

FIXBACK memiliki dua pengalaman utama yang saling terhubung melalui satu pipeline informasi.

### 3.1 Feed: ruang kontribusi pengguna

Feed adalah canvas kontribusi pengguna. Pengguna dapat membuat post, mengunggah foto/video, menulis catatan, bertanya, memberi komentar, mengoreksi informasi, atau membagikan pembaruan kondisi.

Ketentuan konsep:
- Post tidak harus menjadi laporan formal.
- Post tidak otomatis menghasilkan Ticket.
- Komentar tetap merupakan interaksi Feed sampai sistem menemukan nilai informasi yang relevan.
- Post/komentar yang relevan dapat menjadi kandidat observasi, klaim, pembaruan, atau bukti untuk Ticket.
- Kebebasan berkontribusi tidak berarti semua konten otomatis aman, relevan, atau layak didistribusikan.

### 3.2 Ticketing: peta kondisi tervalidasi

Menu Ticketing menyajikan peta dengan titik-titik yang mewakili kondisi atau masalah terstruktur. Ticket bukan salinan satu Post dan bukan tiket pekerjaan yang ditugaskan kepada petugas.

Dalam model domain, istilah internal **Issue** atau **Condition Record** lebih tepat untuk merepresentasikan masalah/kondisi. Nama menu publik masih dapat menggunakan "Ticketing", tetapi jangan mengasumsikan workflow assignment, SLA, atau penyelesaian pekerjaan instansi.

Ticket dapat berisi kategori kondisi/masalah, referensi lokasi, kondisi terkini yang diketahui, sekumpulan Post/komentar/observasi terkait, hasil pemeriksaan dan sumber bukti, riwayat perubahan, serta indikator freshness.

Peta utama tidak boleh menyajikan klaim mentah seolah-olah sudah terverifikasi. Informasi yang belum memenuhi kriteria dapat tetap ditemukan melalui Feed atau label kandidat yang jelas, tetapi tidak boleh disamarkan sebagai kondisi terkonfirmasi.

### 3.3 Hubungan Post dan Ticket

Prinsip inti:

> Satu Ticket dapat menghubungkan banyak Post. Satu Post bukan otomatis satu Ticket.

Post baru dapat dihubungkan ke Ticket yang sudah ada jika relevan. Post juga dapat berdiri sendiri jika hubungannya belum diketahui atau tidak memenuhi kriteria.

Hubungan dapat ditemukan melalui:
1. **User-assisted linking:** pengguna memilih Ticket yang relevan saat membuat pembaruan.
2. **ML-assisted suggestion:** model menyarankan Ticket terkait berdasarkan teks, konteks, waktu, lokasi, atau kemiripan visual.
3. **Validation/correlation rules:** sistem memeriksa apakah hubungan yang disarankan layak diterapkan.

Untuk MVP, batasi kompleksitas relasi bila perlu. Satu Post yang membahas beberapa Issue dapat ditangani melalui beberapa relasi setelah aturan pemisahan klaim tersedia.

### 3.4 Jenis hubungan kontribusi dengan Ticket

Label awal yang dapat diuji:
- INITIAL_OBSERVATION: observasi awal;
- SUPPORTING: mendukung klaim/kondisi yang sudah ada;
- CONTRADICTING: memberikan informasi yang bertentangan;
- CONDITION_UPDATE: memperbarui kondisi;
- RESOLUTION_CLAIM: mengklaim kondisi telah diperbaiki;
- LOCATION_CORRECTION: mengoreksi lokasi;
- QUESTION: meminta informasi atau klarifikasi;
- DUPLICATE_OR_REPOST: kemungkinan pengulangan, bukan bukti independen;
- UNRELATED: tidak berkaitan.

Daftar ini adalah taxonomy awal, bukan enum final. Label harus diuji dengan contoh bahasa pengguna nyata sebelum dikunci.

## 4. Evidence-first principle

FIXBACK tidak menjadikan AI, ML, jumlah komentar, atau popularitas post sebagai single source of truth.

> Bukti dan sumber yang dapat ditelusuri adalah dasar informasi. Model menghasilkan prediksi. Validation Engine menerapkan aturan penggunaan bukti. Generative AI menjelaskan hasilnya jika diperlukan.

### 4.1 Pisahkan empat hal

1. **Raw source:** teks, foto, video, metadata, waktu penerimaan, dan referensi sumber asli.
2. **Claim/observation:** pernyataan terstruktur yang diekstrak dari sumber, belum tentu benar.
3. **Model assessment:** prediksi ML/AI, confidence, versi model, dan waktu inferensi.
4. **Validation outcome:** hasil aturan dan evaluasi bukti yang digunakan untuk menentukan status informasi.

Prediksi model tidak boleh ditulis ulang sebagai fakta mentah. Simpan hubungan antara assessment dengan input dan model yang menghasilkannya.

### 4.2 Dimensi penilaian bukti

| Dimensi | Pertanyaan |
|---|---|
| Integrity | Apakah file/data dapat diproses dan konsisten secara teknis? |
| Provenance | Apa sumber informasi dan bagaimana informasi diperoleh? |
| Semantic | Apakah isi sumber sesuai dengan klaim/kategori yang dimaksud? |
| Spatial | Apakah informasi mengacu pada lokasi yang sesuai? |
| Temporal | Kapan kondisi diamati dan apakah masih relevan? |
| Corroboration | Apakah ada bukti pendukung yang benar-benar independen? |
| Contradiction | Apakah ada bukti yang bertentangan? |
| Evidence quality | Apakah foto/teks cukup untuk mendukung klaim tertentu? |

Jangan gabungkan semua dimensi menjadi satu angka yang diklaim sebagai probabilitas kebenaran. Skor komposit boleh digunakan untuk routing atau prioritas pemeriksaan jika definisinya terukur, tetapi status perlu menjelaskan dimensi yang lulus, kurang, atau bertentangan.

### 4.3 Sumber eksternal

Google Maps/geocoding, data lalu lintas, cuaca, portal pemerintah, dokumen resmi, open data, atau sumber publik lain dapat memberikan konteks tambahan.

Namun, masing-masing sumber hanya mendukung jenis klaim tertentu:
- layanan peta membantu resolusi tempat/ruas dan konteks geospasial, bukan membuktikan kerusakan fisik;
- data lalu lintas membantu kondisi lalu lintas pada cakupan dan waktu yang tersedia, bukan membuktikan semua penyebab gangguan;
- pengumuman resmi dapat membuktikan adanya pengumuman/jadwal/tindakan administratif, bukan otomatis membuktikan pekerjaan selesai atau kondisi lapangan pulih;
- tidak ditemukannya laporan bukan bukti bahwa masalah tidak ada atau suatu tempat aman.

Semua integrasi perlu mencatat provider, waktu pengambilan, cakupan, batasan, dan referensi sumber.

## 5. Ticket lifecycle: validation, condition, handling, freshness

Jangan menggunakan satu status untuk merepresentasikan seluruh keadaan Ticket. Pisahkan setidaknya empat dimensi.

### 5.1 Validation status

Status awal yang dapat diuji:
- SUBMITTED: informasi baru diterima;
- PLAUSIBLE: lolos pemeriksaan awal, tetapi belum cukup terkonfirmasi;
- CORROBORATED: didukung bukti lain yang relevan dan cukup independen;
- VERIFIED: memenuhi kriteria verifikasi khusus kategori;
- DISPUTED: terdapat bukti yang bertentangan;
- INSUFFICIENT_EVIDENCE: bukti belum cukup;
- REJECTED_OR_SUPPRESSED: tidak dapat dipublikasikan/diproses karena pelanggaran atau bukti tidak layak sesuai kebijakan.

CORROBORATED tidak sama dengan VERIFIED. Banyak komentar yang mengulang sumber sama bukan banyak bukti independen.

### 5.2 Condition status

Status kondisi yang dapat diuji:
- ACTIVE_REPORTED: masalah dilaporkan/teramati;
- UNKNOWN: kondisi terkini belum diketahui;
- AWAITING_CONFIRMATION: ada klaim perubahan/penanganan, tetapi kondisi setelahnya belum terkonfirmasi;
- RESOLVED: kondisi membaik/masalah selesai berdasarkan kriteria bukti yang ditetapkan;
- RECURRED: masalah muncul kembali setelah pernah dinyatakan selesai.

### 5.3 Handling status

Handling status hanya mencatat informasi tindakan yang diketahui, bukan mengelola pekerjaan instansi:
- NO_ACTION_RECORDED;
- SCHEDULED;
- IN_PROGRESS;
- REPORTED_COMPLETED.

Pengumuman penanganan selesai tidak otomatis menjadikan Condition Status RESOLVED.

### 5.4 Freshness lifecycle

Ticket tidak dihapus hanya karena informasinya lama. Relevansi informasi dapat menurun.

Freshness status yang dapat diuji:
- FRESH: masih dalam jendela relevansi;
- EXPIRING: mendekati kebutuhan pembaruan;
- OUT_OF_DATE: perlu observasi/pembaruan baru;
- UPDATED: telah menerima observasi baru yang lolos kriteria pembaruan; status ini kemudian dapat kembali menjadi FRESH.

Masa relevansi harus berbeda menurut kategori. Kemacetan dapat memiliki jendela menit, genangan jam, sedangkan kerusakan fasilitas dapat memiliki jendela hari/minggu. Angka final harus dikalibrasi dari data dan risiko kategori, bukan ditetapkan secara universal.

Field konseptual yang mungkin diperlukan: last_observed_at, freshness_due_at, freshness_status, dan freshness_policy_id.

Hanya observasi baru yang relevan yang boleh memperbarui freshness. Komentar sosial atau pengumuman jadwal tidak otomatis memperbarui waktu observasi kondisi fisik.

### 5.5 Confirmation dan post terbaru

Konfirmasi tidak harus selalu menggunakan formulir khusus di Ticketing. Post baru dapat menjadi pembaruan atau konfirmasi ketika dikaitkan ke Ticket.

Keduanya dapat disediakan:
- pengguna membuat post biasa lalu mengaitkannya atau menerima saran hubungan;
- pengguna membuka Ticket dan memberikan konfirmasi terstruktur, opsional dengan foto/video.

Konfirmasi dapat menyatakan: masih terjadi, membaik sebagian, sudah diperbaiki, memburuk, atau tidak dapat menentukan.

Tidak adanya konfirmasi bukan bukti bahwa masalah belum diperbaiki, dan bukan pula bukti bahwa masalah sudah selesai. Tampilkan ketidakpastian secara eksplisit.

## 6. ML and AI responsibilities

### 6.1 Pembagian tanggung jawab

| Komponen | Tanggung jawab |
|---|---|
| Backend/rules | Validasi input, batas ukuran, rate limit, waktu, aturan deterministik |
| Specialized ML/NLP | Klasifikasi, ekstraksi, similarity, deteksi pola |
| Computer Vision | Klasifikasi/analisis gambar saat diperlukan |
| Geospatial processing | Resolusi dan pemeriksaan spasial melalui data/aturan |
| Evidence Correlation | Menghubungkan klaim, observasi, post, komentar, lokasi, dan sumber |
| Validation Engine | Menentukan status penggunaan informasi berdasarkan aturan dan bukti |
| Generative AI/LLM | Sintesis/penjelasan atau tanya-jawab berbasis data terstruktur secara selektif |
| Human exception review | Menangani kasus sensitif, sengketa, keselamatan, banding, dan kegagalan sistem |

LLM bukan pemeriksa pertama dan tidak menerima semua input mentah. Sebagian besar pekerjaan harus diselesaikan oleh backend, aturan, SQL/PostGIS, model khusus, serta pencarian terstruktur.

### 6.2 Tugas ML awal

Prioritas yang disarankan:
1. **Civic relevance classification:** memilah tulisan yang relevan dengan domain FIXBACK dari interaksi sosial/off-topic.
2. **Comment relation classification:** mengidentifikasi dukungan, bantahan, pembaruan, klaim penyelesaian, koreksi lokasi, pertanyaan, atau hubungan lain.
3. **Semantic similarity/retrieval:** mencari post/claim/ticket yang berpotensi berkaitan.
4. **Claim and context extraction:** mengekstrak objek, kondisi, lokasi yang disebut, ekspresi waktu, source basis, dan ketidakpastian.
5. **Spam/anomaly detection:** membantu mendeteksi pola spam, duplikasi, dan aktivitas tidak wajar.
6. **Computer vision:** analisis visual hanya untuk jenis laporan yang memerlukan bukti gambar.

Tidak semua tugas harus menjadi model terpisah. Pilihan model tunggal/multitask atau beberapa model kecil ditentukan lewat baseline dan evaluasi.

### 6.3 Konteks tulisan

Komentar pendek sering tidak dapat ditafsirkan dari teks sendiri. Model relasi komentar perlu menerima konteks terbatas dan relevan:
- teks komentar;
- post induk atau klaim target;
- ringkasan Ticket yang relevan;
- waktu komentar dibuat;
- lokasi yang diketahui sebagai konteks, dengan penanda apakah lokasi diwarisi atau dinyatakan langsung;
- metadata sumber yang memang diperlukan.

Jangan mengirim seluruh riwayat Feed/Ticket atau data pribadi yang tidak diperlukan.

Contoh: komentar "Sudah diperbaiki tadi" di bawah post tentang lampu jalan mati dapat diklasifikasikan sebagai RESOLUTION_CLAIM. Itu hanya klasifikasi maksud; bukan bukti bahwa lampu benar-benar berfungsi.

### 6.4 Abstention

Model harus boleh menjawab UNCLEAR, UNKNOWN, atau INSUFFICIENT_CONTEXT. Jangan memaksa klasifikasi ketika konteks kurang atau confidence belum dikalibrasi. Confidence model bukan probabilitas kebenaran klaim.

## 7. Content moderation and abuse controls

Kebebasan kontribusi tidak berarti distribusi tanpa batas. Pisahkan tiga penilaian:
1. **Content safety:** potensi spam, pelecehan, ancaman, doxxing, eksploitasi, atau pelanggaran privasi.
2. **Civic relevance:** relevansi dengan domain FIXBACK.
3. **Information value:** apakah isi membawa klaim/observasi yang dapat diproses.

Contoh: komentar "Saya lihat dia mandi" tidak otomatis menjadi informasi civic. Konten tersebut perlu dinilai konteks dan risiko privasinya. Jika hanya informasi privat tentang individu, jangan promosikan menjadi Ticket atau dataset civic. Jika berkaitan dengan kondisi fasilitas publik, minimalkan detail pribadi dan hanya proses bagian yang benar-benar relevan.

Tindakan pemrosesan dapat mencakup:
- FEED_ONLY: tetap sebagai interaksi Feed, tidak masuk pipeline Ticket;
- PROCESS_AS_CIVIC_SIGNAL: dapat diproses lebih lanjut;
- LIMIT_DISTRIBUTION: distribusi dibatasi karena spam/kualitas rendah;
- QUARANTINE_OR_RESTRICT: dibatasi sementara karena risiko privasi/keselamatan;
- NEEDS_HUMAN_REVIEW: kasus ambigu atau berisiko tinggi.

Aturan deterministik (rate limit, batas ukuran, duplikasi file/teks yang jelas) mendahului model yang lebih berat. Prediksi ML tidak boleh menjadi satu-satunya dasar sanksi permanen terhadap akun.

## 8. Comment intelligence and dataset strategy

### 8.1 Komentar bukan otomatis bukti atau dataset

Setiap komentar dapat menjadi interaksi sosial, sinyal informasi operasional, atau kandidat dataset. Ketiganya berbeda.

Pisahkan tiga tingkat:
1. **Raw Interaction:** komentar asli untuk kebutuhan interaksi/riwayat sesuai kebijakan retensi.
2. **Operational Signal:** klaim/relasi terstruktur yang berguna untuk memperbarui atau menilai Ticket.
3. **Curated Dataset Sample:** sampel yang lolos pemeriksaan privasi, deduplikasi, relevansi, dan kualitas label untuk training/evaluasi.

Komentar yang mengandung informasi operasional tidak otomatis layak menjadi training example. Komentar yang menjadi training example juga tidak otomatis menjadi bukti benar.

### 8.2 Dataset yang diperlukan

| Dataset | Bentuk contoh | Tujuan |
|---|---|---|
| Civic relevance | teks -> relevant/not relevant/unclear | Menyaring tulisan terkait civic |
| Comment relation | klaim target + komentar -> supports/contradicts/update/question/etc. | Memahami fungsi komentar dalam konteks |
| Claim extraction | teks -> objek/kondisi/lokasi/waktu/source basis | Mengubah tulisan menjadi klaim terstruktur |
| Semantic similarity | pasangan teks/claim -> related/unrelated/uncertain | Pencarian Post/Ticket terkait |
| Moderation | teks/konteks -> spam/privacy/harassment/etc. | Membantu keselamatan dan moderasi |
| Visual condition (kelak) | foto + label kondisi | Analisis visual untuk kategori terpilih |

### 8.3 Dataset curation

Candidate dataset dipilih berdasarkan nilai informasi, kelengkapan konteks, kualitas dan konsistensi label, variasi bahasa/wilayah/kategori, kontribusi terhadap kelas minoritas, kelayakan privasi/izin/retensi, deduplikasi, dan independensi sampel.

Jangan memasukkan semua komentar secara otomatis. Hindari dataset yang didominasi satu Ticket, satu pengguna, satu kategori, atau komentar yang menyalin sumber sama.

### 8.4 Label dan ground truth

Prediksi model (model_prediction) harus disimpan terpisah dari anotasi dataset (dataset_label). Jangan memasukkan prediksi model sebagai ground truth tanpa proses kurasi. Untuk data awal, anotasi manusia dan pedoman label yang jelas menjadi dasar kualitas.

Sampel ambigu dapat diberi label UNCERTAIN atau dikirim untuk anotasi ulang. Gunakan active learning untuk memilih sampel yang paling informatif, bukan untuk menganggap prediksi dengan confidence rendah otomatis benar setelah ditinjau model lain.

### 8.5 Privasi dan penggunaan data

Penggunaan komentar/post untuk pengembangan model harus mengikuti kebijakan privasi, dasar izin yang sesuai, tujuan penggunaan yang transparan, minimisasi data, dan retensi yang ditentukan. Hapus atau samarkan PII yang tidak dibutuhkan. Data privat/sensitif tidak boleh dimasukkan ke dataset civic NLP hanya demi memperbesar volume.

## 9. Training, testing, evaluation, and model lifecycle

### 9.1 Training approach

Mulai dari model pretrained yang sesuai bahasa Indonesia dan fine-tuning pada dataset FIXBACK setelah taxonomy dan anotasi stabil. Jangan melatih foundation model dari nol pada tahap awal.

Bandingkan sekurangnya:
- deterministic/rule baseline;
- baseline traditional ML seperti TF-IDF + Logistic Regression/SVM untuk klasifikasi yang sesuai;
- pretrained NLP model yang di-fine-tune;
- pretrained embedding model untuk semantic retrieval.

Pilih berdasarkan performa, latency, ukuran model, biaya inference, kemudahan deployment, dan kemampuan abstain.

### 9.2 Dataset splits dan leakage prevention

Pisahkan train/validation/test. Jangan membagi komentar secara acak jika komentar satu thread/Ticket atau duplikasi semantik dapat tersebar ke semua split.

Gunakan grouping berdasarkan ticket_id, thread_id, sumber, atau pengguna bila relevan. Tambahkan evaluasi temporal untuk melihat performa pada data yang dikumpulkan setelah periode training. Simpan test set yang tidak digunakan untuk tuning.

### 9.3 Metrik

Gunakan metrik sesuai tugas:
- precision, recall, F1 per kelas;
- macro-F1 untuk kelas yang tidak seimbang;
- confusion matrix;
- PR-AUC bila relevan untuk kelas langka;
- calibration dan coverage/abstention untuk routing;
- retrieval precision@k/recall@k untuk semantic matching;
- false-link rate antara Post dan Ticket;
- false-resolution rate untuk perubahan kondisi Ticket;
- spam false-positive rate agar kontribusi sah tidak dibatasi berlebihan.

Accuracy saja tidak cukup. Evaluasi operasional harus memeriksa kesalahan yang berdampak pada status Ticket, privasi, atau visibilitas pengguna.

### 9.4 Testing berkala

- Pemeriksaan dataset: setiap batch ingestion/curation.
- Automated model evaluation: setiap kandidat model.
- Regression suite: sebelum deployment.
- Production monitoring: berkelanjutan.
- Error analysis dan drift review: berkala atau saat metrik berubah.
- Retraining: saat ada data berlabel berkualitas dan alasan terukur, bukan setiap komentar masuk.

### 9.5 Deployment safety

Model baru melalui offline evaluation, regression tests, shadow mode, controlled rollout, monitoring, dan rollback. Model lama dan artefak evaluasinya tetap tersedia.

Setiap inference record sebaiknya mencatat model_name, model_version, task_name, input_reference, prediction, confidence (bila tersedia), created_at, serta preprocessing/schema version.

Jangan memproses ulang semua komentar hanya karena model baru dirilis. Lakukan backfill selektif berdasarkan kebutuhan dan biaya.

## 10. Cost and processing strategy

Gunakan pemrosesan bertingkat agar LLM generatif tidak menerima input mentah secara terus-menerus.

1. **Tier 0 - deterministic:** validasi input, rate limit, hash, metadata parsing, aturan sederhana.
2. **Tier 1 - lightweight ML:** relevance dan klasifikasi komentar.
3. **Tier 2 - retrieval/embedding:** hanya untuk konten yang relevan dan perlu dicari hubungannya.
4. **Tier 3 - specialized model:** computer vision atau model khusus ketika dibutuhkan.
5. **Tier 4 - generative AI:** on-demand untuk merangkum/menjelaskan hasil terstruktur atau menangani interpretasi kompleks.

Proses berat berjalan asynchronous melalui worker. Simpan hasil inferensi dan gunakan cache berdasarkan versi data/model bila aman. Perubahan input atau versi model dapat memicu proses ulang selektif.

ML juga memakai compute dan memori; ML tidak gratis. Pemilihan model harus mempertimbangkan biaya total, bukan hanya penghematan token LLM.

## 11. Operating model: minimal admin, not unsupervised

FIXBACK tidak perlu admin yang menyetujui setiap Post atau memperbarui status Ticket satu per satu.

Prinsip operasional:
- ordinary submission melalui automated checks;
- informasi yang lolos pemeriksaan dasar dapat muncul di Feed dengan label yang tepat;
- Ticket hanya menampilkan kondisi sesuai kriteria evidence/validation;
- komunitas dapat menambahkan bukti, konfirmasi, pembaruan, dan bantahan;
- lifecycle freshness berjalan otomatis;
- kasus berisiko tinggi, sengketa, banding, keamanan, dan privasi memiliki jalur human review.

**Targetnya adalah automated by default, human intervention for exceptions.** Bukan adminless absolut.

Platform tetap memerlukan tanggung jawab operasional untuk keamanan, backup, observability, insiden, kebijakan moderasi, dan perbaikan sistem.

## 12. Conceptual data objects

Objek berikut adalah model konseptual, bukan schema database final.

| Object | Tanggung jawab |
|---|---|
| Post | Konten kontribusi pengguna |
| Comment | Respons/interaksi terhadap Post |
| Observation | Catatan bahwa pengguna/sumber mengamati suatu kondisi pada waktu tertentu |
| Claim | Pernyataan faktual yang diekstrak dari sumber, belum tentu benar |
| Issue/Ticket | Representasi terstruktur dari satu kondisi/masalah |
| IssueEvidence | Relasi Post/Comment/Observation/Claim dengan Issue dan tipe relasinya |
| Assessment | Prediksi/pemeriksaan dari rules atau model beserta versi dan input referensi |
| ValidationEvent | Perubahan hasil/status validasi beserta alasan dan bukti |
| FreshnessPolicy | Aturan relevansi waktu per kategori |
| DatasetSample | Contoh yang dipilih untuk anotasi/training/evaluasi |
| ModelVersion | Identitas artefak model dan hasil evaluasinya |
| ExternalSourceRecord | Referensi data/API eksternal, waktu pengambilan, provider, dan batasan |

Jangan membangun seluruh objek sebagai tabel permanen sebelum alur MVP dan kebutuhan query dipahami. Model konseptual digunakan untuk menjaga pemisahan tanggung jawab.

## 13. MVP boundary and delivery sequence

Untuk menghindari overengineering, bangun kemampuan berdasarkan bukti kebutuhan.

### Phase 1 - Product and data foundation
- Pastikan definisi Feed, Post, Comment, Issue/Ticket, dan hubungan Evidence.
- Tentukan taxonomy civic awal yang sempit.
- Tentukan status validasi, kondisi, handling, dan freshness secara terpisah.
- Belum membutuhkan model custom.

### Phase 2 - Deterministic + human-labelled baseline
- Basic input/security checks.
- Penyimpanan raw source dan provenance.
- Definisi label dan dataset schema.
- Kumpulan contoh awal dengan anotasi konsisten.
- Baseline rules dan traditional ML.

### Phase 3 - First NLP models
- Civic relevance classifier.
- Comment relation classifier.
- Selective semantic retrieval.
- Shadow mode dan evaluasi error.

### Phase 4 - Evidence correlation and Ticket updates
- Post/Comment linking assistance.
- Evidence comparison matrix.
- Freshness lifecycle.
- Resolution claims vs verified condition separation.

### Phase 5 - Additional intelligence
- Claim extraction dan temporal extraction.
- Model computer vision untuk kategori yang sudah memiliki dataset cukup.
- Sumber eksternal terpilih.
- Generative AI on-demand untuk ringkasan berbasis bukti.

Jangan menambahkan semua kategori masalah, semua provider eksternal, model vision, graph database, atau online training sebelum ada use case dan bukti kebutuhan.

## 14. Explicit non-goals

Arah konsep ini tidak mengharuskan FIXBACK menjadi:
- aplikasi navigasi atau pengganti Google Maps;
- social network generik untuk seluruh topik;
- sistem ticket assignment/SLA/work-order milik instansi;
- dashboard admin yang harus menyetujui semua laporan;
- chatbot yang mengirim semua komentar/foto ke LLM;
- sistem yang melatih model dari seluruh komentar secara otomatis;
- sistem yang menentukan keamanan seseorang atau lokasi secara absolut;
- sistem yang menganggap banyak like/komentar sebagai bukti kebenaran;
- sistem yang menganggap pengumuman pekerjaan selesai sebagai bukti kondisi fisik sudah pulih.

## 15. Current repository context

Repository yang menjadi konteks dokumen ini adalah **manintexxas/Fixback**.

Saat dokumen ini disusun, pemeriksaan GitHub menunjukkan:
- docs/architecture/ belum memiliki dokumen arsitektur produk dan berisi placeholder;
- model-api/README.md mendokumentasikan prototipe analisis gambar Python;
- prototipe tersebut menggunakan Gemini untuk scope/visual analysis dan Groq untuk recommendation/follow-up berbasis hasil teks yang telah divalidasi;
- README prototipe menyebut tidak mencakup database/ORM, message broker, endpoint baru, atau pipeline training ML;
- README mencatat 26 pengujian mock berhasil pada saat dokumentasi tersebut ditulis. Hasil itu merupakan laporan dalam README, bukan pengujian ulang yang dilakukan saat dokumen konsep ini dibuat.

Dokumen ini tidak menggantikan model-api/README.md, tidak mengubah perilaku prototipe, dan tidak menyatakan bahwa NLP classifier, comment intelligence, dataset curation, atau model training sudah tersedia.

Implementasi berikutnya harus memeriksa source code dan test aktual sebelum memilih apakah prototipe yang ada akan diperluas, dipisahkan, atau dipertahankan untuk tugas visual tertentu.

## 16. Open decisions

Hal-hal berikut belum dikunci dan harus dibahas sebelum menjadi spesifikasi:
1. Taxonomy kategori civic pertama untuk MVP.
2. Apakah satu Post boleh terhubung dengan lebih dari satu Ticket pada versi pertama.
3. Kriteria yang membedakan CORROBORATED dan VERIFIED untuk setiap kategori.
4. Aturan independensi sumber dan penanganan repost/komentar yang saling menyalin.
5. Freshness window per kategori dan siapa/apa yang boleh memperbaruinya.
6. Kriteria RESOLVED per kategori dan kebutuhan konfirmasi setelah penanganan.
7. Kebijakan konten Feed yang benar-benar off-topic.
8. Dasar izin, transparansi, retensi, dan opt-out penggunaan konten untuk dataset training.
9. Bahasa, variasi lokal, dan cakupan geografis dataset awal.
10. Model pretrained, baseline, threshold, dan target evaluasi setelah dataset awal tersedia.
11. Sumber eksternal/API mana yang relevan, legal, terjangkau, dan memiliki cakupan memadai.
12. Apakah konfirmasi Ticket menggunakan field khusus, Post baru, atau keduanya pada MVP.

## 17. Guardrails for future design and implementation

Sebelum mengusulkan fitur, model, tabel, endpoint, atau integrasi baru, jawab:
1. Masalah pengguna apa yang diselesaikan?
2. Apakah fitur mendukung Feed, Ticketing, evidence, atau informasi kondisi publik?
3. Apakah tugasnya membutuhkan ML/AI, atau cukup dengan aturan/backend/database?
4. Sumber bukti apa yang digunakan dan apa batas validitasnya?
5. Bagaimana sistem menjelaskan ketidakpastian dan kontradiksi?
6. Apa dampak privasi, biaya, operasional, dan kompleksitasnya?
7. Apakah kemampuan itu diperlukan untuk MVP atau dapat ditunda?

Jangan memperluas scope hanya karena suatu model/API tersedia. Jangan mengubah konsep menjadi sistem pengelolaan instansi. Jangan menganggap prediksi model sebagai fakta. Jangan menambah komponen infrastruktur tanpa kebutuhan terukur.

## 18. Change log

| Version | Date | Change |
|---|---|---|
| 0.1.0 | 2026-12-12 | Konsolidasi awal identitas produk, Feed/Ticketing, evidence validation, comment intelligence, ML/dataset lifecycle, freshness, dan operating principles dari sesi brainstorming. |

**Next step:** review dan persetujuan konsep; setelah itu pecah menjadi dokumen spesifik (product requirements, taxonomy/annotation, data model, dan ML workstream) sesuai urutan prioritas. Jangan langsung mengimplementasikan seluruh rancangan dari dokumen ini.
