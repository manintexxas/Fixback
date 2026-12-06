
# ============================================================
# 1. IMPORT LIBRARY
# ============================================================

# Library bawaan Python.
import re
from typing import cast

# Library eksternal untuk validasi JSON Schema.
from jsonschema import Draft202012Validator

# Library internal proyek.
from ai.contracts import (
    GeminiResult,
    RecommendationAnalysis,
    VisualAnalysis,
)

# Schema untuk memeriksa hasil Gemini dan GPT.
from ai.schemas import (
    GEMINI_RESULT_SCHEMA,
    OPENAI_RECOMMENDATION_SCHEMA,
)


# ============================================================
# 2. MEMBUAT VALIDATOR
# ============================================================

# Validator khusus untuk hasil analisis visual Gemini.
gemini_validator = Draft202012Validator(
    GEMINI_RESULT_SCHEMA
)

# Validator khusus untuk hasil rekomendasi OpenAI.
recommendation_validator = Draft202012Validator(
    OPENAI_RECOMMENDATION_SCHEMA
)


# ============================================================
# 3. VALIDASI HASIL GEMINI
# ============================================================

def validate_gemini_result(data: object) -> GeminiResult:
    """
    Memeriksa apakah hasil analisis Gemini sesuai kontrak.

    Pemeriksaan mencakup:
    - Struktur dan tipe data JSON.
    - Konsistensi scope dan observation status.
    - Kesesuaian jumlah temuan.
    - Kelengkapan deskripsi dan bukti visual.
    - Format, keunikan, dan urutan ID temuan.
    """

    # --------------------------------------------------------
    # A. VALIDASI STRUKTUR JSON
    # --------------------------------------------------------

    errors = sorted(
        gemini_validator.iter_errors(data),
        key=lambda error: tuple(
            str(part) for part in error.absolute_path
        ),
    )

    # Jika struktur JSON salah, kumpulkan maksimal lima error.
    if errors:
        details = []

        for error in errors[:5]:
            path = ".".join(
                str(part) for part in error.absolute_path
            ) or "root"

            details.append(f"{path}: {error.message}")

        raise ValueError(
            "Respons Gemini tidak sesuai schema: "
            + "; ".join(details)
        )

    # Struktur sudah sesuai schema, lanjut pemeriksaan logika.
    result = cast(dict[str, object], data)

    # Mengambil tiga komponen utama hasil Gemini.
    scope_status = result["scope_status"]
    observation_status = result["observation_status"]
    visual_analysis = result["visual_analysis"]

    # --------------------------------------------------------
    # B. VALIDASI SCOPE STATUS
    # --------------------------------------------------------

    # Jika gambar di luar cakupan atau belum dapat dipastikan,
    # kedua informasi pengamatan wajib bernilai null.
    if scope_status in ("OUT_OF_SCOPE", "UNCERTAIN"):

        if observation_status is not None:
            raise ValueError(
                f"{scope_status} harus memiliki "
                "observation_status null."
            )

        if visual_analysis is not None:
            raise ValueError(
                f"{scope_status} harus memiliki "
                "visual_analysis null."
            )

        # Hasil valid, tetapi tidak perlu diproses lebih lanjut.
        return cast(GeminiResult, result)

    # --------------------------------------------------------
    # C. VALIDASI OBSERVATION STATUS
    # --------------------------------------------------------

    # IN_SCOPE wajib memiliki status dan hasil pengamatan.
    if observation_status is None:
        raise ValueError(
            "IN_SCOPE tidak boleh memiliki observation_status null."
        )

    if visual_analysis is None:
        raise ValueError(
            "IN_SCOPE harus memiliki visual_analysis."
        )

    # Mengambil daftar temuan dari hasil pengamatan.
    analysis = cast(dict[str, object], visual_analysis)
    findings = cast(
        list[dict[str, object]],
        analysis["findings"]
    )

    # FINDINGS_FOUND berarti minimal ada satu temuan.
    if observation_status == "FINDINGS_FOUND" and not findings:
        raise ValueError(
            "FINDINGS_FOUND harus memiliki minimal satu temuan."
        )

    # NO_VISIBLE_FINDINGS berarti tidak ada temuan abnormal.
    if observation_status == "NO_VISIBLE_FINDINGS" and findings:
        raise ValueError(
            "NO_VISIBLE_FINDINGS harus memiliki findings kosong."
        )

    # Jika kualitas gambar tidak memadai, jangan mencatat temuan
    # yang belum dapat dipertanggungjawabkan secara visual.
    if observation_status == "INSUFFICIENT_IMAGE_QUALITY" and findings:
        raise ValueError(
            "INSUFFICIENT_IMAGE_QUALITY harus memiliki findings kosong."
        )

    # --------------------------------------------------------
    # D. VALIDASI ISI DAN ID SETIAP TEMUAN
    # --------------------------------------------------------

    # Set digunakan untuk menyimpan ID yang sudah diperiksa.
    seen_ids: set[str] = set()

    # enumerate memberikan nomor urut setiap temuan mulai dari 1.
    for index, finding in enumerate(findings, start=1):

        # Mengambil ID temuan.
        finding_id = cast(str, finding["id"])

        # Mengambil deskripsi kondisi kerusakan.
        description = cast(str, finding["description"])

        # Mengambil bukti visual yang mendukung temuan.
        evidence = cast(list[str], finding["evidence"])

        # Deskripsi tidak boleh kosong atau hanya berisi spasi.
        if not description.strip():
            raise ValueError(
                f"Temuan {finding_id} tidak memiliki deskripsi."
            )

        # Setiap temuan wajib memiliki minimal satu bukti visual.
        if not evidence:
            raise ValueError(
                f"Temuan {finding_id} tidak memiliki bukti visual."
            )

        # Setiap bukti visual harus memiliki isi.
        if any(not item.strip() for item in evidence):
            raise ValueError(
                f"Temuan {finding_id} memiliki bukti visual kosong."
            )

        # Memastikan format ID mengikuti pola F01, F02, F03.
        if not re.fullmatch(r"F(?:0[1-9]|[1-9]\d+)", finding_id):
            raise ValueError(
                f"Format ID temuan tidak valid: {finding_id}."
            )

        # Memastikan ID tidak digunakan oleh temuan lain.
        if finding_id in seen_ids:
            raise ValueError(
                f"ID temuan duplikat: {finding_id}."
            )

        # Membuat ID yang seharusnya berdasarkan posisi temuan.
        expected_id = f"F{index:02d}"

        # Menolak ID yang melompat atau tidak sesuai urutan.
        if finding_id != expected_id:
            raise ValueError(
                f"ID temuan harus berurutan. "
                f"Diharapkan {expected_id}, ditemukan {finding_id}."
            )

        # Menyimpan ID agar dapat diperiksa pada iterasi berikutnya.
        seen_ids.add(finding_id)

    # Semua pemeriksaan Gemini berhasil.
    return cast(GeminiResult, result)


# ============================================================
# 4. VALIDASI HASIL REKOMENDASI GPT
# ============================================================

def validate_recommendation_result(
    data: object,
    visual_analysis: VisualAnalysis,
) -> RecommendationAnalysis:
    """
    Memeriksa apakah rekomendasi GPT sesuai kontrak dan
    benar-benar merujuk kepada temuan Gemini.

    Pemeriksaan mencakup:
    - Struktur JSON rekomendasi.
    - Alasan penilaian urgensi.
    - Referensi ID pada urgensi.
    - Tindakan dan alasan rekomendasi.
    - Referensi ID pada setiap rekomendasi.
    - Pertanyaan lanjutan.
    """

    # --------------------------------------------------------
    # A. VALIDASI STRUKTUR JSON GPT
    # --------------------------------------------------------

    errors = sorted(
        recommendation_validator.iter_errors(data),
        key=lambda error: tuple(
            str(part) for part in error.absolute_path
        ),
    )

    # Menolak respons yang tidak sesuai JSON Schema.
    if errors:
        details = []

        for error in errors[:5]:
            path = ".".join(
                str(part) for part in error.absolute_path
            ) or "root"

            details.append(f"{path}: {error.message}")

        raise ValueError(
            "Respons OpenAI tidak sesuai schema: "
            + "; ".join(details)
        )

    result = cast(dict[str, object], data)

    # --------------------------------------------------------
    # B. MENGUMPULKAN ID TEMUAN ASLI DARI GEMINI
    # --------------------------------------------------------

    # Membuat kumpulan seluruh ID yang benar-benar tersedia.
    valid_finding_ids = {
        finding["id"]
        for finding in visual_analysis["findings"]
    }

    # Fungsi pembantu untuk memeriksa referensi ID dari GPT.
    def validate_basis_ids(
        basis_ids: list[str],
        source: str,
        require_nonempty: bool,
    ) -> None:

        # Beberapa penilaian boleh tidak memiliki referensi
        # jika tingkat urgensinya UNDETERMINED.
        if require_nonempty and not basis_ids:
            raise ValueError(
                f"{source} harus memiliki basis_finding_ids."
            )

        # Mencari ID yang tidak terdapat dalam laporan Gemini.
        unknown_ids = set(basis_ids) - valid_finding_ids

        if unknown_ids:
            raise ValueError(
                f"{source} menggunakan ID temuan "
                f"yang tidak dikenal: {sorted(unknown_ids)}."
            )

    # --------------------------------------------------------
    # C. VALIDASI PENILAIAN URGENSI
    # --------------------------------------------------------

    urgency = cast(
        dict[str, object],
        result["urgency"]
    )

    # Alasan penilaian urgensi tidak boleh kosong.
    urgency_reason = cast(str, urgency["reason"])

    if not urgency_reason.strip():
        raise ValueError(
            "Alasan penilaian urgensi tidak boleh kosong."
        )

    # Mengambil tingkat urgensi dan ID pendukungnya.
    urgency_level = urgency["level"]

    urgency_ids = cast(
        list[str],
        urgency["basis_finding_ids"]
    )

    # LOW, MEDIUM, dan HIGH wajib memiliki temuan pendukung.
    # UNDETERMINED boleh tidak memiliki referensi temuan.
    validate_basis_ids(
        basis_ids=urgency_ids,
        source="Urgency",
        require_nonempty=urgency_level != "UNDETERMINED",
    )

    # --------------------------------------------------------
    # D. VALIDASI SETIAP REKOMENDASI
    # --------------------------------------------------------

    recommendations = cast(
        list[dict[str, object]],
        result["recommendations"]
    )

    for index, recommendation in enumerate(
        recommendations,
        start=1,
    ):

        # Mengambil tindakan yang disarankan GPT.
        action = cast(str, recommendation["action"])

        # Mengambil alasan rekomendasi tersebut.
        reason = cast(str, recommendation["reason"])

        # Tindakan tidak boleh kosong.
        if not action.strip():
            raise ValueError(
                f"Action rekomendasi nomor {index} kosong."
            )

        # Alasan tidak boleh kosong.
        if not reason.strip():
            raise ValueError(
                f"Reason rekomendasi nomor {index} kosong."
            )

        # Mengambil referensi ID temuan dari rekomendasi.
        basis_ids = cast(
            list[str],
            recommendation["basis_finding_ids"]
        )

        # Setiap rekomendasi wajib memiliki minimal satu
        # referensi ID yang benar-benar berasal dari Gemini.
        validate_basis_ids(
            basis_ids=basis_ids,
            source=f"Recommendation {index}",
            require_nonempty=True,
        )

    # --------------------------------------------------------
    # E. VALIDASI PERTANYAAN LANJUTAN
    # --------------------------------------------------------

    questions = cast(
        list[str],
        result["suggested_questions"]
    )

    # Menolak pertanyaan kosong atau hanya berisi spasi.
    if any(not question.strip() for question in questions):
        raise ValueError(
            "Suggested questions tidak boleh berisi pertanyaan kosong."
        )

    # Semua pemeriksaan GPT berhasil.
    return cast(RecommendationAnalysis, result)
