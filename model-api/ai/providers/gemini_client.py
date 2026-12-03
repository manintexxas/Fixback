from ai.config import AIConfig
from ai.contracts import GeminiResult, SiteContext


def analyze_image(
    image_bytes: bytes,
    mime_type: str,
    site_context: SiteContext,
    config: AIConfig,
) -> GeminiResult:

    raise NotImplementedError(
        "Gemini integration belum diimplementasikan."
    )