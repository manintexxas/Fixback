
# ============================================================
# 1. IMPORT LIBRARY
# ============================================================

# Library bawaan Python.
import base64
import json
from pathlib import Path

# Library eksternal untuk berkomunikasi dengan Gemini.
from google import genai
# Mengimpor tipe error khusus dari Gemini Interactions API.
from google.genai._interactions_errors import (
    APITimeoutError,
    APIConnectionError,
    APIError,
)
from google.genai import types

# Library internal dari proyek kita.
from ai.config import AIConfig
from ai.contracts import GeminiResult, SiteContext
from ai.schemas import GEMINI_RESULT_SCHEMA
from ai.validation import validate_gemini_result


# ============================================================
# 2. MEMUAT PROMPT GEMINI
# ============================================================

def _load_visual_prompt() -> str:
    """
    Membaca instruksi visual analysis dari file gemini_visual.txt.

    Fungsi ini memastikan prompt tersedia dan tidak kosong
    sebelum dikirim bersama gambar ke Gemini.
    """

    # Menentukan lokasi file prompt berdasarkan lokasi file ini.
    prompt_path = (
        Path(__file__).resolve().parents[1]
        / "prompts"
        / "gemini_visual.txt"
    )

    try:
        # Membaca isi prompt sebagai teks UTF-8.
        prompt = prompt_path.read_text(encoding="utf-8").strip()

    except (OSError, UnicodeError) as exc:
        # Menghentikan proses jika prompt gagal dibaca.
        raise RuntimeError(
            "File prompt Gemini tidak dapat dibaca."
        ) from exc

    # Memastikan file prompt memiliki isi.
    if not prompt:
        raise RuntimeError("File prompt Gemini kosong.")

    return prompt


# ============================================================
# 3. ANALISIS GAMBAR MENGGUNAKAN GEMINI
# ============================================================

def analyze_image(
    image_bytes: bytes,
    mime_type: str,
    site_context: SiteContext,
    config: AIConfig,
) -> GeminiResult:
    """
    Mengirim gambar dan instruksi ke Gemini untuk dianalisis.

    Proses:
    1. Memeriksa input gambar.
    2. Memuat prompt visual.
    3. Mengubah gambar menjadi Base64.
    4. Mengirim satu request ke Gemini.
    5. Memeriksa status dan respons Gemini.
    6. Mengubah respons JSON menjadi dictionary.
    7. Memvalidasi hasil sebelum dikembalikan.
    """

    # --------------------------------------------------------
    # A. VALIDASI INPUT
    # --------------------------------------------------------

    # Memastikan gambar memiliki data.
    if not image_bytes:
        raise ValueError("Data gambar kosong.")

    # Memastikan MIME type tersedia dan merupakan tipe gambar.
    if not mime_type or not mime_type.startswith("image/"):
        raise ValueError("MIME type gambar tidak valid.")

    # --------------------------------------------------------
    # B. MENYIAPKAN INPUT GEMINI
    # --------------------------------------------------------

    # Memuat instruksi visual analysis dari file prompt.
    prompt = _load_visual_prompt()

    # Menambahkan konteks lokasi agar Gemini dapat memahami
    # lingkungan yang sedang diperiksa.
    input_text = (
        f"{prompt}\n\n"
        f"Konteks area: {site_context.value}"
    )

    # Mengubah bytes gambar menjadi string Base64.
    # Base64 diperlukan untuk mengirim data gambar dalam input API.
    image_data = base64.b64encode(image_bytes).decode("utf-8")

    # --------------------------------------------------------
    # C. MENGIRIM REQUEST KE GEMINI
    # --------------------------------------------------------

    try:
        # Membuka client Gemini.
        # Context manager akan menutup koneksi setelah proses selesai.
        with genai.Client(
            api_key=config.gemini_api_key,
            http_options=types.HttpOptions(
                # Timeout HTTP pada konfigurasi client menggunakan milidetik.
                timeout=config.gemini_timeout_seconds * 1000
            ),
        ) as client:

            # Mengirim prompt dan gambar dalam satu request.
            response = client.interactions.create(
                model=config.gemini_model,

                # Gemini menerima instruksi teks dan gambar.
                input=[
                    {
                        "type": "text",
                        "text": input_text,
                    },
                    {
                        "type": "image",
                        "data": image_data,
                        "mime_type": mime_type,
                    },
                ],

                # Meminta Gemini menghasilkan JSON yang mengikuti schema.
                response_format={
                    "type": "text",
                    "mime_type": "application/json",
                    "schema": GEMINI_RESULT_SCHEMA,
                },

                # Tidak menyimpan interaksi sebagai riwayat server.
                store=False,

                # Timeout request dalam satuan detik.
                timeout=config.gemini_timeout_seconds,
            )

    # Menangani timeout ketika Gemini tidak merespons tepat waktu.
    # Menangani timeout khusus dari Gemini Interactions API.
    # APITimeoutError merupakan turunan APIConnectionError.
    except APITimeoutError as exc:
        raise RuntimeError(
            f"Request Gemini melewati batas waktu "
            f"{config.gemini_timeout_seconds} detik."
        ) from exc

    # Menangani timeout bawaan Python jika terjadi pada proses request.
    except TimeoutError as exc:
        raise RuntimeError(
            "Request Gemini mengalami timeout."
        ) from exc

    # Menangani kegagalan koneksi ke layanan Gemini.
    except APIConnectionError as exc:
        raise RuntimeError(
            f"Koneksi ke Gemini gagal: {exc.message}"
        ) from exc

    # Menangani error yang dikembalikan oleh Gemini API,
    # misalnya autentikasi, permission, rate limit, atau server error.
    except APIError as exc:
        raise RuntimeError(
            f"Gemini API gagal. "
            f"Status: {exc.status_code}. "
            f"Pesan: {exc.message}"
        ) from exc

    # Menangani error lain yang belum termasuk kategori di atas.
    except Exception as exc:
        raise RuntimeError(
            f"Kesalahan tidak terduga pada Gemini "
            f"({type(exc).__name__}): {exc}"
        ) from exc

    # --------------------------------------------------------
    # D. MEMERIKSA STATUS RESPONS
    # --------------------------------------------------------

    # Memastikan proses interaksi Gemini benar-benar selesai.
    if response.status != "completed":
        raise RuntimeError(
            f"Interaksi Gemini belum selesai. "
            f"Status: {response.status}"
        )

    # Mengambil teks hasil analisis dari respons Gemini.
    output_text = response.output_text

    # Memastikan Gemini mengembalikan teks yang tidak kosong.
    if not output_text or not output_text.strip():
        raise RuntimeError("Gemini tidak menghasilkan output.")

    # --------------------------------------------------------
    # E. MENGUBAH JSON MENJADI PYTHON DICTIONARY
    # --------------------------------------------------------

    try:
        # Mengubah string JSON menjadi dictionary Python.
        result = json.loads(output_text)

    except json.JSONDecodeError as exc:
        # Menolak respons jika format JSON tidak valid.
        raise RuntimeError(
            "Respons Gemini bukan JSON yang valid."
        ) from exc

    # Memastikan hasil JSON berbentuk object/dictionary,
    # bukan list, string, angka, atau tipe data lainnya.
    if not isinstance(result, dict):
        raise RuntimeError(
            "Output Gemini harus berupa JSON object."
        )

    # --------------------------------------------------------
    # F. VALIDASI HASIL AKHIR
    # --------------------------------------------------------

    # Memeriksa struktur JSON dan konsistensi logikanya.
    # Hasil hanya dikembalikan jika lolos seluruh validasi.
    return validate_gemini_result(result)
