
from dataclasses import dataclass
from pathlib import Path
import os

from dotenv import load_dotenv


class ConfigurationError(ValueError):
    """Error ketika konfigurasi AI tidak valid."""
    pass


@dataclass(frozen=True)
class AIConfig:
    # Konfigurasi untuk analisis gambar menggunakan Gemini.
    gemini_api_key: str | None
    gemini_model: str | None
    gemini_timeout_seconds: int

    # Konfigurasi untuk rekomendasi dan follow-up menggunakan Groq.
    groq_api_key: str | None
    groq_model: str | None
    groq_timeout_seconds: int


def get_timeout(name: str, default: int) -> int:
    # Membaca timeout dari environment variable.
    raw_value = os.getenv(name, str(default))

    try:
        timeout = int(raw_value)
    except ValueError:
        raise ConfigurationError(
            f"{name} harus berupa bilangan bulat."
        )

    # Timeout harus lebih besar dari nol.
    if timeout <= 0:
        raise ConfigurationError(
            f"{name} harus lebih besar dari 0."
        )

    return timeout


def load_config() -> AIConfig:
    # Mengambil file .env dari direktori utama model-api.
    env_path = Path(__file__).resolve().parent.parent / ".env"

    load_dotenv(dotenv_path=env_path)

    return AIConfig(
        # Konfigurasi Gemini.
        gemini_api_key=os.getenv("GEMINI_API_KEY") or None,
        gemini_model=os.getenv("GEMINI_MODEL") or None,
        gemini_timeout_seconds=get_timeout(
            "GEMINI_TIMEOUT_SECONDS", 90
        ),

        # Konfigurasi Groq.
        groq_api_key=os.getenv("GROQ_API_KEY") or None,
        groq_model=os.getenv("GROQ_MODEL") or None,
        groq_timeout_seconds=get_timeout(
            "GROQ_TIMEOUT_SECONDS", 30
        ),
    )
