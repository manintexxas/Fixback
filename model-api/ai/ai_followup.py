from ai.contracts import AIResponse, FollowUpResult


def ai_followup(
    analysis_result: AIResponse,
    question: str,
) -> FollowUpResult:

    raise NotImplementedError(
        "AI follow-up belum diimplementasikan."
    )