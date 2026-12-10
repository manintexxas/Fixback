# ============================================================
# 1. IMPORT LIBRARY
# ============================================================

from ai.config import load_config
from ai.contracts import (
    AIResponse,
    FollowUpResult,
    FollowUpStatus,
)

from ai.providers.groq_client import answer_followup


# ============================================================
# 2. MEMBENTUK HASIL FOLLOW-UP GAGAL
# ============================================================

def _build_failed_result(
    code: str,
    message: str,
) -> FollowUpResult:
    """
    Membentuk hasil FAILED ketika follow-up tidak dapat diproses.
    """

    return {
        "status": FollowUpStatus.FAILED,
        "answer": "Pertanyaan belum dapat diproses.",
        "basis_finding_ids": [],
        "error": {
            "code": code,
            "message": message,
        },
    }


# ============================================================
# 3. MEMVALIDASI LAPORAN ANALISIS
# ============================================================

def _validate_analysis_result(
    analysis_result: object,
) -> None:
    """
    Memeriksa struktur minimum laporan sebelum follow-up.

    Pemeriksaan dilakukan agar fungsi tidak meneruskan
    objek laporan yang tidak sesuai kontrak ke Groq.
    """

    if not isinstance(analysis_result, dict):
        raise ValueError(
            "Analysis result harus berupa dictionary."
        )

    # Semua field utama AIResponse wajib tersedia.
    required_fields = {
        "status",
        "scope_status",
        "observation_status",
        "visual_analysis",
        "recommendation_analysis",
        "error",
    }

    missing_fields = required_fields - analysis_result.keys()

    if missing_fields:
        raise ValueError(
            "Analysis result tidak lengkap. "
            f"Field yang hilang: {sorted(missing_fields)}."
        )

    # Visual analysis boleh null untuk hasil tertentu,
    # tetapi jika tersedia harus memiliki struktur yang benar.
    visual_analysis = analysis_result["visual_analysis"]

    if visual_analysis is not None:
        if not isinstance(visual_analysis, dict):
            raise ValueError(
                "visual_analysis harus berupa dictionary atau null."
            )

        findings = visual_analysis.get("findings")

        if not isinstance(findings, list):
            raise ValueError(
                "visual_analysis.findings harus berupa list."
            )

        # Setiap temuan harus memiliki ID berupa string.
        for index, finding in enumerate(findings, start=1):
            if not isinstance(finding, dict):
                raise ValueError(
                    f"Temuan nomor {index} harus berupa dictionary."
                )

            finding_id = finding.get("id")

            if not isinstance(finding_id, str) or not finding_id.strip():
                raise ValueError(
                    f"Temuan nomor {index} memiliki ID tidak valid."
                )


# ============================================================
# 4. FUNGSI FOLLOW-UP UNTUK PROGRAM UTAMA
# ============================================================

def ai_followup(
    analysis_result: AIResponse,
    question: str,
) -> FollowUpResult:
    """
    Menjawab pertanyaan administrator berdasarkan laporan AI.

    Fungsi ini menjadi interface follow-up untuk program utama.

    Proses:
    1. Memvalidasi struktur minimum laporan.
    2. Memuat konfigurasi AI.
    3. Meneruskan laporan dan pertanyaan ke Groq.
    4. Mengembalikan hasil follow-up.

    Fungsi ini tidak menggunakan database dan tidak menerima
    gambar baru.
    """

    # --------------------------------------------------------
    # A. VALIDASI LAPORAN
    # --------------------------------------------------------

    try:
        _validate_analysis_result(analysis_result)

    except ValueError as exc:
        return _build_failed_result(
            code="INVALID_ANALYSIS_RESULT",
            message=str(exc),
        )

    # --------------------------------------------------------
    # B. MEMUAT KONFIGURASI
    # --------------------------------------------------------

    try:
        config = load_config()

    except Exception as exc:
        return _build_failed_result(
            code="CONFIGURATION_ERROR",
            message=(
                "Konfigurasi AI gagal dimuat: "
                f"{type(exc).__name__}."
            ),
        )

    # --------------------------------------------------------
    # C. MEMANGGIL PROVIDER GROQ
    # --------------------------------------------------------

    try:
        return answer_followup(
            analysis_result=analysis_result,
            question=question,
            config=config,
        )

    except Exception as exc:
        # Menangani error tak terduga dari provider.
        return _build_failed_result(
            code="FOLLOWUP_PROCESSING_FAILED",
            message=f"{type(exc).__name__}: {exc}",
        )