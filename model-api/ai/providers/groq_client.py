# ============================================================
# 1. IMPORT LIBRARY
# ============================================================

# Library bawaan Python.
import json
from pathlib import Path
from typing import cast

# SDK OpenAI digunakan sebagai client kompatibel dengan Groq.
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
    AIResponse,
    FollowUpResult,
    FollowUpStatus,
    RecommendationAnalysis,
    SiteContext,
    VisualAnalysis,
)

from ai.schemas import (
    RECOMMENDATION_SCHEMA,
    FOLLOWUP_SCHEMA,
)

from ai.validation import (
    validate_recommendation_result,
    validate_followup_result,
)


# ============================================================
# 2. KONFIGURASI PROVIDER GROQ
# ============================================================

# Base URL resmi API Groq yang kompatibel dengan OpenAI SDK.
GROQ_BASE_URL = "https://api.groq.com/openai/v1"


# ============================================================
# 3. MEMUAT FILE PROMPT
# ============================================================

def _load_prompt(filename: str) -> str:
    """
    Membaca file prompt dari folder ai/prompts.
    """

    # Menentukan lokasi folder prompt.
    prompt_path = (
        Path(__file__).resolve().parents[1]
        / "prompts"
        / filename
    )

    try:
        # Membaca prompt menggunakan encoding UTF-8.
        prompt = prompt_path.read_text(
            encoding="utf-8"
        ).strip()

    except (OSError, UnicodeError) as exc:
        raise RuntimeError(
            f"File prompt {filename} tidak dapat dibaca."
        ) from exc

    if not prompt:
        raise RuntimeError(
            f"File prompt {filename} kosong."
        )

    return prompt


# ============================================================
# 4. MEMERIKSA KONFIGURASI GROQ
# ============================================================

def _validate_groq_config(config: AIConfig) -> None:
    """
    Memastikan API key dan model Groq tersedia.
    """

    if not config.groq_api_key:
        raise RuntimeError(
            "GROQ_API_KEY belum dikonfigurasi."
        )

    if not config.groq_model:
        raise RuntimeError(
            "GROQ_MODEL belum dikonfigurasi."
        )


# ============================================================
# 5. MENGIRIM REQUEST STRUCTURED OUTPUT KE GROQ
# ============================================================

def _request_structured_output(
    prompt: str,
    input_data: str,
    schema: dict,
    schema_name: str,
    config: AIConfig,
) -> dict[str, object]:
    """
    Mengirim instruksi dan data ke Groq.

    Respons harus mengikuti JSON Schema dalam strict mode.
    Fungsi ini digunakan bersama oleh rekomendasi dan follow-up.
    """

    # Memastikan konfigurasi tersedia sebelum request.
    _validate_groq_config(config)

    try:
        # Membuat client Groq menggunakan OpenAI SDK.
        with OpenAI(
            api_key=config.groq_api_key,
            base_url=GROQ_BASE_URL,
            timeout=config.groq_timeout_seconds,
        ) as client:

            # Menggunakan Chat Completions API Groq.
            response = client.chat.completions.create(
                model=config.groq_model,

                # Instruksi sistem dan data pengguna.
                messages=[
                    {
                        "role": "system",
                        "content": prompt,
                    },
                    {
                        "role": "user",
                        "content": input_data,
                    },
                ],

                # Meminta keluaran JSON sesuai schema.
                response_format={
                    "type": "json_schema",
                    "json_schema": {
                        "name": schema_name,
                        "strict": True,
                        "schema": schema,
                    },
                },
            )

    # Menangani request yang melewati batas waktu.
    except APITimeoutError as exc:
        raise RuntimeError(
            f"Request Groq melewati batas waktu "
            f"{config.groq_timeout_seconds} detik."
        ) from exc

    # Menangani kegagalan koneksi.
    except APIConnectionError as exc:
        raise RuntimeError(
            f"Koneksi ke Groq gagal: {exc}"
        ) from exc

    # Menangani error HTTP seperti autentikasi atau rate limit.
    except APIStatusError as exc:
        request_id = exc.request_id or "Tidak tersedia"

        raise RuntimeError(
            f"Groq API gagal. "
            f"Status: {exc.status_code}. "
            f"Request ID: {request_id}."
        ) from exc

    # Menangani error SDK lainnya.
    except OpenAIError as exc:
        raise RuntimeError(
            f"Kesalahan SDK Groq: {type(exc).__name__}."
        ) from exc

    # Menangani kesalahan yang tidak terduga.
    except Exception as exc:
        raise RuntimeError(
            f"Kesalahan tidak terduga pada Groq "
            f"({type(exc).__name__}): {exc}"
        ) from exc

    # --------------------------------------------------------
    # A. MEMERIKSA RESPONS
    # --------------------------------------------------------

    if not response.choices:
        raise RuntimeError(
            "Groq tidak menghasilkan pilihan respons."
        )

    choice = response.choices[0]

    # Jika respons terpotong karena batas token,
    # hasil tidak boleh dianggap sebagai JSON lengkap.
    if choice.finish_reason == "length":
        raise RuntimeError(
            "Respons Groq terpotong karena batas token."
        )

    # Memeriksa apakah model memberikan penolakan.
    message = choice.message

    refusal = getattr(message, "refusal", None)

    if refusal:
        raise RuntimeError(
            f"Groq menolak permintaan: {refusal}"
        )

    # Mengambil JSON dari isi pesan.
    output_text = message.content

    if not output_text or not output_text.strip():
        raise RuntimeError(
            "Groq tidak menghasilkan output."
        )

    # --------------------------------------------------------
    # B. PARSING JSON
    # --------------------------------------------------------

    try:
        result = json.loads(output_text)

    except json.JSONDecodeError as exc:
        raise RuntimeError(
            "Respons Groq bukan JSON yang valid."
        ) from exc

    if not isinstance(result, dict):
        raise RuntimeError(
            "Output Groq harus berupa JSON object."
        )

    return cast(dict[str, object], result)


# ============================================================
# 6. MEMBUAT REKOMENDASI
# ============================================================

def generate_recommendation(
    visual_analysis: VisualAnalysis,
    site_context: SiteContext,
    config: AIConfig,
) -> RecommendationAnalysis:
    """
    Mengubah hasil pengamatan visual Gemini menjadi
    penilaian urgensi dan rekomendasi pembenahan.

    Groq hanya menerima data teks yang sudah divalidasi.
    Gambar tidak dikirim ke fungsi ini.
    """

    # --------------------------------------------------------
    # A. MEMUAT PROMPT
    # --------------------------------------------------------

    prompt = _load_prompt(
        "recommendation.txt"
    )

    # --------------------------------------------------------
    # B. MENYIAPKAN INPUT
    # --------------------------------------------------------

    input_data = json.dumps(
        {
            "site_context": site_context.value,
            "visual_analysis": visual_analysis,
        },
        ensure_ascii=False,
    )

    # --------------------------------------------------------
    # C. MEMINTA REKOMENDASI DARI GROQ
    # --------------------------------------------------------

    result = _request_structured_output(
        prompt=prompt,
        input_data=input_data,
        schema=RECOMMENDATION_SCHEMA,
        schema_name="recommendation_analysis",
        config=config,
    )

    # --------------------------------------------------------
    # D. MEMVALIDASI HASIL REKOMENDASI
    # --------------------------------------------------------

    return validate_recommendation_result(
        data=result,
        visual_analysis=visual_analysis,
    )


# ============================================================
# 7. MENANGANI KEGAGALAN FOLLOW-UP
# ============================================================

def _failed_followup(
    code: str,
    message: str,
) -> FollowUpResult:
    """
    Membentuk hasil FAILED ketika proses follow-up gagal.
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
# 8. MENJAWAB PERTANYAAN LANJUTAN
# ============================================================

def answer_followup(
    analysis_result: AIResponse,
    question: str,
    config: AIConfig,
) -> FollowUpResult:
    """
    Menjawab pertanyaan administrator berdasarkan laporan
    analisis yang sudah tersedia.

    Fungsi ini:
    1. Memeriksa pertanyaan.
    2. Memuat prompt follow-up.
    3. Mengirim laporan dan pertanyaan ke Groq.
    4. Memvalidasi jawaban dan referensi ID temuan.

    Tidak membaca database atau mengirim gambar baru.
    """

    # --------------------------------------------------------
    # A. MEMERIKSA PERTANYAAN
    # --------------------------------------------------------

    # Pertanyaan kosong tidak perlu dikirim ke model.
    if not isinstance(question, str) or not question.strip():
        return {
            "status": FollowUpStatus.NEEDS_INFORMATION,
            "answer": (
                "Pertanyaan belum diisi. "
                "Silakan masukkan pertanyaan yang ingin diajukan."
            ),
            "basis_finding_ids": [],
            "error": None,
        }

    # --------------------------------------------------------
    # B. MENYIAPKAN PROSES FOLLOW-UP
    # --------------------------------------------------------

    try:
        # Membaca instruksi khusus follow-up.
        prompt = _load_prompt(
            "followup.txt"
        )

        # Mengirim laporan yang sudah tersedia dan pertanyaan.
        #
        # Tidak ada gambar atau akses database di sini.
        input_data = json.dumps(
            {
                "analysis_result": analysis_result,
                "question": question.strip(),
            },
            ensure_ascii=False,
        )

        # ----------------------------------------------------
        # C. MEMINTA JAWABAN DARI GROQ
        # ----------------------------------------------------

        result = _request_structured_output(
            prompt=prompt,
            input_data=input_data,
            schema=FOLLOWUP_SCHEMA,
            schema_name="followup_result",
            config=config,
        )

    except RuntimeError as exc:
        # Kegagalan koneksi, konfigurasi, atau request Groq.
        return _failed_followup(
            code="GROQ_REQUEST_FAILED",
            message=str(exc),
        )

    except Exception as exc:
        # Menangani kesalahan tak terduga saat persiapan input.
        return _failed_followup(
            code="FOLLOWUP_PROCESSING_FAILED",
            message=f"{type(exc).__name__}: {exc}",
        )

    # --------------------------------------------------------
    # D. MEMVALIDASI JAWABAN
    # --------------------------------------------------------

    try:
        return validate_followup_result(
            data=result,
            analysis_result=analysis_result,
        )

    except ValueError as exc:
        # Menolak jawaban dengan struktur atau ID temuan salah.
        return _failed_followup(
            code="INVALID_FOLLOWUP_RESPONSE",
            message=str(exc),
        )

    except Exception as exc:
        return _failed_followup(
            code="FOLLOWUP_VALIDATION_FAILED",
            message=f"{type(exc).__name__}: {exc}",
        )