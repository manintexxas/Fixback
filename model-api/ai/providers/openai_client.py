from ai.config import AIConfig
from ai.contracts import (
    AIResponse,
    FollowUpResult,
    RecommendationAnalysis,
    SiteContext,
    VisualAnalysis,
)


def generate_recommendation(
    visual_analysis: VisualAnalysis,
    site_context: SiteContext,
    config: AIConfig,
) -> RecommendationAnalysis:

    raise NotImplementedError(
        "OpenAI recommendation belum diimplementasikan."
    )

def answer_followup(
    analysis_result: AIResponse,
    question: str,
    config: AIConfig,
) -> FollowUpResult:

    raise NotImplementedError(
        "OpenAI follow-up belum diimplementasikan."
    )