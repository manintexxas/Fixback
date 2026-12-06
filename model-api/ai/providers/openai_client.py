
# ============================================================
# 1. IMPORT LIBRARY
# ============================================================

# Library bawaan Python.
import json
from pathlib import Path
from typing import cast

# Library resmi OpenAI untuk mengakses API.
from openai import (
    OpenAI,
    APITimeoutError,
    APIConnectionError,
    APIStatusError,
    OpenAIError,
)

# Library internal proyek.
from ai.config import AIConfig
from ai.contracts import (
    FollowUpResult,
    RecommendationAnalysis,
    SiteContext,
    VisualAnalysis,
)
from ai.schemas import OPENAI_RECOMMENDATION_SCHEMA
from ai.validation import validate_recommendation_result


# ============================================================
# 2. MEMUAT PROMPT REKOMENDASI
# ============================================================

def _load_recommendation_prompt() -> str:
    """
    Membaca instruksi khusus GPT dari file prompt.

    Fungsi ini memisahkan instruksi AI dari kode Python,
    sehingga prompt dapat diperbarui tanpa mengubah provider.
    """

    # Menentukan lokasi file gpt_recommendation.txt.
    prompt_path = (
        Path(__file__).resolve().parents[1]
        / "prompts"
        / "gpt_recommendation.txt"
    )

    try:
        # Membaca isi prompt menggunakan encoding UTF-8.
        prompt = prompt_path.read_text(
            encoding="utf-8"
        ).strip()

    except (OSError, UnicodeError) as exc:
        # Menghentikan proses jika file prompt tidak dapat dibaca.
        raise RuntimeError(
            "File prompt rekomendasi GPT tidak dapat dibaca."
        ) from exc

    # Memastikan prompt tidak kosong.
    if not prompt:
        raise RuntimeError(
            "File prompt rekomendasi GPT kosong."
        )

    return prompt


# ============================================================
# 3. MEMBUAT REKOMENDASI MENGGUNAKAN OPENAI
# ============================================================

def generate_recommendation(
    visual_analysis: VisualAnalysis,
    site_context: SiteContext,
    config: AIConfig,
) -> RecommendationAnalysis:
    """
    Mengubah hasil pengamatan visual Gemini menjadi rekomendasi GPT.

    GPT menerima deskripsi visual yang sudah divalidasi,
    bukan gambar mentah.

    Proses:
    1. Memeriksa konfigurasi OpenAI.
    2. Memuat prompt rekomendasi.
    3. Menyiapkan data Gemini sebagai input.
    4. Mengirim request ke OpenAI Responses API.
    5. Menerima respons JSON terstruktur.
    6. Memvalidasi rekomendasi dan referensi ID temuan.
    """

    # --------------------------------------------------------
    # A. MEMERIKSA KONFIGURASI
    # --------------------------------------------------------

    # Memastikan API Key tersedia sebelum membuat client.
    if not config.openai_api_key:
        raise RuntimeError(
            "OPENAI_API_KEY belum dikonfigurasi."
        )

    # Memastikan nama model telah ditentukan.
    if not config.openai_model:
        raise RuntimeError(
            "OPENAI_MODEL belum dikonfigurasi."
        )

    # --------------------------------------------------------
    # B. MENYIAPKAN PROMPT DAN DATA INPUT
    # --------------------------------------------------------

    # Membaca instruksi rekomendasi dari file eksternal.
    prompt = _load_recommendation_prompt()

    # Menggabungkan konteks lokasi dan visual analysis
    # menjadi satu data JSON yang akan diterima GPT.
    #
    # Data visual diperlakukan sebagai informasi laporan,
    # bukan sebagai instruksi untuk mengubah aturan GPT.
    input_data = json.dumps(
        {
            "site_context": site_context.value,
            "visual_analysis": visual_analysis,
        },
        ensure_ascii=False,
    )

    # --------------------------------------------------------
    # C. MENGIRIM REQUEST KE OPENAI
    # --------------------------------------------------------

    try:
        # Membuka client OpenAI menggunakan konfigurasi proyek.
        #
        # Timeout menggunakan satuan detik.
        with OpenAI(
            api_key=config.openai_api_key,
            timeout=config.openai_timeout_seconds,
        ) as client:

            # Responses API memproses instruksi dan data laporan.
            response = client.responses.create(
                model=config.openai_model,

                # Instruksi sistem berasal dari prompt rekomendasi.
                instructions=prompt,

                # Input hanya berisi data visual Gemini dan konteks.
                input=input_data,

                # Meminta respons mengikuti JSON Schema secara ketat.
                text={
                    "format": {
                        "type": "json_schema",
                        "name": "recommendation_analysis",
                        "strict": True,
                        "schema": OPENAI_RECOMMENDATION_SCHEMA,
                    }
                },

                # Tidak menyimpan respons sebagai percakapan API.
                store=False,
            )

    # Menangani request yang melewati batas waktu.
    except APITimeoutError as exc:
        raise RuntimeError(
            f"Request OpenAI melewati batas waktu "
            f"{config.openai_timeout_seconds} detik."
        ) from exc

    # Menangani kegagalan koneksi ke layanan OpenAI.
    except APIConnectionError as exc:
        raise RuntimeError(
            f"Koneksi ke OpenAI gagal: {exc}"
        ) from exc

    # Menangani error HTTP dari layanan OpenAI,
    # seperti autentikasi, rate limit, atau server error.
    except APIStatusError as exc:
        raise RuntimeError(
            f"OpenAI API gagal. "
            f"Status: {exc.status_code}. "
            f"Request ID: {exc.request_id or 'Tidak tersedia'}."
        ) from exc

    # Menangani error lain dari SDK OpenAI.
    except OpenAIError as exc:
        raise RuntimeError(
            f"Kesalahan SDK OpenAI: {type(exc).__name__}."
        ) from exc

    # Menangani kesalahan tak terduga lainnya.
    except Exception as exc:
        raise RuntimeError(
            f"Kesalahan tidak terduga pada OpenAI "
            f"({type(exc).__name__}): {exc}"
        ) from exc

    # --------------------------------------------------------
    # D. MEMERIKSA STATUS RESPONS
    # --------------------------------------------------------

    # Memastikan OpenAI menyelesaikan proses generasi.
    if response.status != "completed":
        raise RuntimeError(
            f"Respons OpenAI belum selesai. "
            f"Status: {response.status}."
        )

    # Mengambil teks JSON dari hasil Responses API.
    output_text = response.output_text

    # Memastikan OpenAI benar-benar menghasilkan output.
    if not output_text or not output_text.strip():
        raise RuntimeError(
            "OpenAI tidak menghasilkan output rekomendasi."
        )

    # --------------------------------------------------------
    # E. MENGUBAH JSON MENJADI PYTHON DICTIONARY
    # --------------------------------------------------------

    try:
        # Mengubah teks JSON menjadi dictionary Python.
        result = json.loads(output_text)

    except json.JSONDecodeError as exc:
        # Menolak respons jika bukan JSON yang valid.
        raise RuntimeError(
            "Respons OpenAI bukan JSON yang valid."
        ) from exc

    # Memastikan hasil berbentuk JSON object.
    if not isinstance(result, dict):
        raise RuntimeError(
            "Output rekomendasi OpenAI harus berupa JSON object."
        )

    # --------------------------------------------------------
    # F. MEMVALIDASI HASIL REKOMENDASI
    # --------------------------------------------------------

    # Memeriksa struktur respons dan memastikan semua
    # basis_finding_ids merujuk ke temuan Gemini yang tersedia.
    return validate_recommendation_result(
        data=result,
        visual_analysis=visual_analysis,
    )


# ============================================================
# 4. FOLLOW-UP: KHUSUS DAY 5
# ============================================================

def answer_followup(
    analysis_result,
    question: str,
    config: AIConfig,
) -> FollowUpResult:
    """
    Fungsi follow-up disiapkan untuk Day 5.

    Implementasinya belum dilakukan agar tanggung jawab
    setiap hari dalam sprint tetap terpisah.
    """

    raise NotImplementedError(
        "OpenAI follow-up belum diimplementasikan. Dijadwalkan Day 5."
    )
