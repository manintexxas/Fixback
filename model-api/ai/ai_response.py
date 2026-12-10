# ============================================================
# 1. IMPORT LIBRARY
# ============================================================

# Library bawaan Python.
from typing import cast

# Konfigurasi dan kontrak internal proyek.
from ai.config import (
    AIConfig,
    load_config,
)
from ai.contracts import (
    AIResponse,
    GeminiResult,
    ProcessStatus,
    RecommendationAnalysis,
    RecommendationStatus,
    ScopeStatus,
    SiteContext,
)

# Provider untuk analisis visual Gemini.
from ai.providers.gemini_client import analyze_image

# Provider untuk rekomendasi Groq.
from ai.providers.groq_client import generate_recommendation

# Fungsi routing yang sudah dibuat pada Day 3.
from ai.routing import (
    build_early_response,
    should_generate_recommendation,
)


# ============================================================
# 2. MEMBENTUK RESPONS GAGAL
# ============================================================

def _build_failed_response(
    code: str,
    message: str,
) -> AIResponse:
    """
    Membentuk respons FAILED ketika proses inti gagal.

    Fungsi ini digunakan untuk input invalid, konfigurasi
    gagal, atau analisis Gemini gagal.
    """

    return {
        "status": ProcessStatus.FAILED,
        "scope_status": None,
        "observation_status": None,
        "visual_analysis": None,
        "recommendation_analysis": None,
        "error": {
            "code": code,
            "message": message,
        },
    }


# ============================================================
# 3. MEMBENTUK RESPONS PARTIAL
# ============================================================

def _build_partial_response(
    gemini_result: GeminiResult,
    code: str,
    message: str,
) -> AIResponse:
    """
    Mempertahankan hasil Gemini ketika proses setelahnya gagal.

    Hasil visual tidak dibuang hanya karena Groq atau
    proses routing mengalami kegagalan.
    """

    # Rekomendasi ditandai UNAVAILABLE, bukan dibuat-buat.
    recommendation_analysis: RecommendationAnalysis = {
        "status": RecommendationStatus.UNAVAILABLE,
        "error_code": code,
    }

    return {
        "status": ProcessStatus.PARTIAL,
        "scope_status": gemini_result["scope_status"],
        "observation_status": gemini_result["observation_status"],
        "visual_analysis": gemini_result["visual_analysis"],
        "recommendation_analysis": recommendation_analysis,
        "error": {
            "code": code,
            "message": message,
        },
    }


# ============================================================
# 4. MENYIAPKAN SITE CONTEXT
# ============================================================

def _normalize_site_context(
    site_context: SiteContext | str,
) -> SiteContext:
    """
    Memastikan site_context termasuk enum yang diperbolehkan.

    String seperti "SCHOOL" juga dapat diterima, lalu diubah
    menjadi SiteContext.SCHOOL.
    """

    # Jika sudah berupa enum, tidak perlu dikonversi.
    if isinstance(site_context, SiteContext):
        return site_context

    # Jika berupa string, coba ubah menjadi enum.
    if isinstance(site_context, str):
        try:
            return SiteContext(
                site_context.strip().upper()
            )

        except ValueError as exc:
            raise ValueError(
                f"Site context tidak dikenal: {site_context}."
            ) from exc

    raise ValueError(
        "Site context harus berupa SiteContext atau string yang valid."
    )


# ============================================================
# 5. MELINDUNGI PESAN ERROR
# ============================================================

def _safe_error_message(
    error: Exception,
    config: AIConfig,
) -> str:
    """
    Mengambil pesan error tanpa membocorkan API key.

    Pesan dibatasi agar tidak menyimpan output error
    yang terlalu panjang ke dalam respons.
    """

    message = str(error).strip()

    if not message:
        message = type(error).__name__

    # Menghapus API key jika secara tidak sengaja muncul
    # di dalam pesan exception.
    secrets = [
        config.gemini_api_key,
        config.groq_api_key,
    ]

    for secret in secrets:
        if secret:
            message = message.replace(
                secret,
                "[REDACTED]",
            )

    # Membatasi panjang pesan error.
    return message[:1000]


# ============================================================
# 6. FUNGSI UTAMA AI RESPONSE
# ============================================================

def ai_response(
    image_bytes: bytes,
    mime_type: str,
    site_context: SiteContext | str = SiteContext.UNKNOWN,
) -> AIResponse:
    """
    Menjalankan seluruh alur analisis gambar.

    Urutan:
    1. Memvalidasi input.
    2. Memuat konfigurasi AI.
    3. Memanggil Gemini untuk analisis visual.
    4. Menerima hasil Gemini yang sudah divalidasi.
    5. Memeriksa apakah Groq perlu dipanggil.
    6. Melakukan early return jika rekomendasi tidak diperlukan.
    7. Memanggil Groq untuk menghasilkan rekomendasi.
    8. Membentuk AIResponse.

    Jika Groq gagal, hasil Gemini tetap dipertahankan
    dengan status PARTIAL.

    Fungsi ini tidak menerima, menyimpan, atau memproses
    ulang gambar di luar kebutuhan provider Gemini.
    """

    # --------------------------------------------------------
    # A. VALIDASI INPUT GAMBAR
    # --------------------------------------------------------

    # Memastikan data gambar benar-benar berupa bytes.
    if not isinstance(image_bytes, bytes):
        return _build_failed_response(
            code="INVALID_IMAGE_INPUT",
            message="Data gambar harus berupa bytes.",
        )

    # Gambar kosong tidak boleh dikirim ke provider.
    if not image_bytes:
        return _build_failed_response(
            code="EMPTY_IMAGE",
            message="Data gambar kosong.",
        )

    # MIME type harus berupa tipe gambar yang valid.
    if (
        not isinstance(mime_type, str)
        or not mime_type.strip().lower().startswith("image/")
    ):
        return _build_failed_response(
            code="INVALID_MIME_TYPE",
            message="MIME type gambar tidak valid.",
        )

    # --------------------------------------------------------
    # B. VALIDASI SITE CONTEXT
    # --------------------------------------------------------

    try:
        normalized_context = _normalize_site_context(
            site_context
        )

    except ValueError as exc:
        return _build_failed_response(
            code="INVALID_SITE_CONTEXT",
            message=str(exc),
        )

    # --------------------------------------------------------
    # C. MEMUAT KONFIGURASI
    # --------------------------------------------------------

    try:
        # Konfigurasi hanya dimuat satu kali.
        config = load_config()

    except Exception as exc:
        return _build_failed_response(
            code="CONFIGURATION_ERROR",
            message=(
                "Konfigurasi AI gagal dimuat: "
                f"{type(exc).__name__}."
            ),
        )

    # Memastikan konfigurasi Gemini tersedia sebelum request.
    if not config.gemini_api_key:
        return _build_failed_response(
            code="MISSING_GEMINI_API_KEY",
            message="GEMINI_API_KEY belum dikonfigurasi.",
        )

    if not config.gemini_model:
        return _build_failed_response(
            code="MISSING_GEMINI_MODEL",
            message="GEMINI_MODEL belum dikonfigurasi.",
        )

    # --------------------------------------------------------
    # D. MEMANGGIL GEMINI
    # --------------------------------------------------------

    try:
        # Gemini menjadi satu-satunya provider yang menerima gambar.
        #
        # analyze_image sudah melakukan:
        # - Pengiriman gambar.
        # - Pemeriksaan status respons.
        # - Parsing JSON.
        # - Validasi hasil menggunakan validator.
        gemini_result = analyze_image(
            image_bytes=image_bytes,
            mime_type=mime_type.strip(),
            site_context=normalized_context,
            config=config,
        )

    except ValueError as exc:
        # Output Gemini tidak lolos validasi.
        return _build_failed_response(
            code="INVALID_GEMINI_RESULT",
            message=_safe_error_message(exc, config),
        )

    except Exception as exc:
        # Kegagalan request, koneksi, atau proses Gemini lainnya.
        return _build_failed_response(
            code="GEMINI_ANALYSIS_FAILED",
            message=_safe_error_message(exc, config),
        )

    # --------------------------------------------------------
    # E. MEMERIKSA HASIL DAN ROUTING GEMINI
    # --------------------------------------------------------

    try:
        # Jika Gemini menghasilkan status yang tidak membutuhkan
        # rekomendasi, build_early_response akan mengembalikan
        # AIResponse tanpa memanggil Groq.
        early_response = build_early_response(
            gemini_result
        )

    except Exception as exc:
        # Gemini telah berhasil, tetapi hasilnya gagal diproses
        # oleh routing. Pertahankan hasil visual.
        return _build_partial_response(
            gemini_result=gemini_result,
            code="ROUTING_FAILED",
            message=_safe_error_message(exc, config),
        )

    # Early response langsung dikembalikan.
    if early_response is not None:
        return early_response

    # --------------------------------------------------------
    # F. MEMASTIKAN REKOMENDASI MEMANG DIPERLUKAN
    # --------------------------------------------------------

    # Pemeriksaan tambahan untuk menjaga aturan routing.
    if not should_generate_recommendation(gemini_result):
        return _build_partial_response(
            gemini_result=gemini_result,
            code="UNEXPECTED_ROUTING_STATE",
            message=(
                "Hasil Gemini tidak memenuhi syarat "
                "untuk menghasilkan rekomendasi."
            ),
        )

    # --------------------------------------------------------
    # G. MEMANGGIL GROQ UNTUK REKOMENDASI
    # --------------------------------------------------------

    try:
        # Groq hanya menerima visual_analysis yang sudah
        # divalidasi oleh Gemini.
        recommendation = generate_recommendation(
            visual_analysis=gemini_result["visual_analysis"],
            site_context=normalized_context,
            config=config,
        )

    except ValueError as exc:
        # Struktur atau referensi ID rekomendasi tidak valid.
        return _build_partial_response(
            gemini_result=gemini_result,
            code="INVALID_RECOMMENDATION_RESULT",
            message=_safe_error_message(exc, config),
        )

    except Exception as exc:
        # Provider Groq gagal, tetapi hasil Gemini tetap tersedia.
        return _build_partial_response(
            gemini_result=gemini_result,
            code="GROQ_RECOMMENDATION_FAILED",
            message=_safe_error_message(exc, config),
        )

    # --------------------------------------------------------
    # H. MEMBENTUK RESPONS AKHIR
    # --------------------------------------------------------

    # Gemini dan Groq berhasil menyelesaikan tugasnya.
    return {
        "status": ProcessStatus.COMPLETED,
        "scope_status": gemini_result["scope_status"],
        "observation_status": gemini_result["observation_status"],
        "visual_analysis": gemini_result["visual_analysis"],
        "recommendation_analysis": recommendation,
        "error": None,
    }