from ai.contracts import (
    AIResponse,
    SiteContext,
)


def ai_response(
    image_bytes: bytes,
    mime_type: str,
    site_context: SiteContext = SiteContext.UNKNOWN,
) -> AIResponse:

    raise NotImplementedError(
        "AI response orchestration belum diimplementasikan."
    )