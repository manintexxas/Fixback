# Mengimpor kontrak dan status yang digunakan dalam routing.
from ai.contracts import (
    AIResponse,
    GeminiResult,
    ProcessStatus,
    ScopeStatus,
    ObservationStatus,
)


def should_generate_recommendation(
    gemini_result: GeminiResult,
) -> bool:
    """
    Menentukan apakah hasil visual Gemini layak diteruskan ke GPT.

    GPT hanya boleh dipanggil jika:
    1. Gambar termasuk cakupan pemeriksaan.
    2. Ada temuan abnormal yang berhasil diamati.

    Fungsi ini menerima hasil Gemini yang sudah divalidasi.
    """

    # Memastikan gambar relevan dan memiliki temuan visual.
    return (
        gemini_result["scope_status"] == ScopeStatus.IN_SCOPE
        and
        gemini_result["observation_status"]
        == ObservationStatus.FINDINGS_FOUND
    )


def build_early_response(
    gemini_result: GeminiResult,
) -> AIResponse | None:
    """
    Membentuk respons akhir sementara jika GPT tidak diperlukan.

    Mengembalikan:
    - AIResponse: jika proses harus dihentikan lebih awal.
    - None: jika hasil Gemini layak diteruskan ke GPT.

    Fungsi ini akan dipanggil oleh orchestrator pada Day 6.
    """

    # Periksa terlebih dahulu apakah GPT perlu dipanggil.
    if should_generate_recommendation(gemini_result):
        return None

    # Ambil status hasil analisis Gemini.
    scope_status = gemini_result["scope_status"]
    observation_status = gemini_result["observation_status"]

    # Gambar jelas tidak termasuk cakupan pemeriksaan.
    if scope_status == ScopeStatus.OUT_OF_SCOPE:
        process_status = ProcessStatus.SKIPPED

    # Cakupan gambar belum bisa dipastikan.
    elif scope_status == ScopeStatus.UNCERTAIN:
        process_status = ProcessStatus.NEEDS_REVIEW

    # Gambar relevan, tetapi kualitasnya tidak memadai.
    elif (
        observation_status
        == ObservationStatus.INSUFFICIENT_IMAGE_QUALITY
    ):
        process_status = ProcessStatus.NEEDS_REVIEW

    # Gambar relevan, tetapi tidak ditemukan kondisi abnormal.
    elif observation_status == ObservationStatus.NO_VISIBLE_FINDINGS:
        process_status = ProcessStatus.SKIPPED

    # Kombinasi status yang tidak dikenal tidak boleh diteruskan.
    else:
        raise ValueError(
            "Kombinasi status Gemini tidak memiliki aturan routing."
        )

    # Membentuk AIResponse sesuai kontrak proyek.
    return {
        "status": process_status,
        "scope_status": scope_status,
        "observation_status": observation_status,
        "visual_analysis": gemini_result["visual_analysis"],
        "recommendation_analysis": None,
        "error": None,
    }
