from dataclasses import dataclass
from pathlib import Path
import os

from dotenv import load_dotenv


class ConfigurationError(ValueError):
    pass


@dataclass(frozen=True)
class AIConfig:
    gemini_api_key: str | None
    openai_api_key: str | None

    gemini_model: str | None
    openai_model: str | None

    gemini_timeout_seconds: int
    openai_timeout_seconds: int


def get_timeout(name: str, default: int) -> int:
    raw_value = os.getenv(name, str(default))

    try:
        timeout = int(raw_value)
    except ValueError:
        raise ConfigurationError(
            f"{name} harus berupa bilangan bulat."
        )

    if timeout <= 0:
        raise ConfigurationError(
            f"{name} harus lebih besar dari 0."
        )

    return timeout


def load_config() -> AIConfig:
    env_path = Path(__file__).resolve().parent.parent / ".env"

    load_dotenv(dotenv_path=env_path)

    return AIConfig(
        gemini_api_key=os.getenv("GEMINI_API_KEY") or None,
        openai_api_key=os.getenv("OPENAI_API_KEY") or None,

        gemini_model=os.getenv("GEMINI_MODEL") or None,
        openai_model=os.getenv("OPENAI_MODEL") or None,

        gemini_timeout_seconds=get_timeout(
            "GEMINI_TIMEOUT_SECONDS", 30
        ),

        openai_timeout_seconds=get_timeout(
            "OPENAI_TIMEOUT_SECONDS", 30
        ),
    )