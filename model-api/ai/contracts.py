from enum import Enum
from typing import NotRequired, TypedDict


class ProcessStatus(str, Enum):
    COMPLETED = "COMPLETED"
    SKIPPED = "SKIPPED"
    NEEDS_REVIEW = "NEEDS_REVIEW"
    PARTIAL = "PARTIAL"
    FAILED = "FAILED"

class ScopeStatus(str, Enum):
    IN_SCOPE = "IN_SCOPE"
    OUT_OF_SCOPE = "OUT_OF_SCOPE"
    UNCERTAIN = "UNCERTAIN"

class ObservationStatus(str, Enum):
    FINDINGS_FOUND = "FINDINGS_FOUND"
    NO_VISIBLE_FINDINGS = "NO_VISIBLE_FINDINGS"
    INSUFFICIENT_IMAGE_QUALITY = "INSUFFICIENT_IMAGE_QUALITY"

class RecommendationStatus(str, Enum):
    COMPLETED = "COMPLETED"
    UNAVAILABLE = "UNAVAILABLE"
    
class FollowUpStatus(str, Enum):
    ANSWERED = "ANSWERED"
    OUT_OF_CONTEXT = "OUT_OF_CONTEXT"
    NEEDS_INFORMATION = "NEEDS_INFORMATION"
    FAILED = "FAILED"

class SiteContext(str, Enum):
    RESIDENTIAL = "RESIDENTIAL"
    SCHOOL = "SCHOOL"
    CAMPUS = "CAMPUS"
    COMPANY = "COMPANY"
    UNKNOWN = "UNKNOWN"

class UrgencyLevel(str, Enum):
    LOW = "LOW"
    MEDIUM = "MEDIUM"
    HIGH = "HIGH"
    UNDETERMINED = "UNDETERMINED"

class Finding(TypedDict):
    id: str
    object: str
    condition: str
    description: str
    dimensions: str | None
    evidence: list[str]
    uncertainties: list[str]

class VisualAnalysis(TypedDict):
    summary: str
    findings: list[Finding]
    limitations: list[str]

class UrgencyAssessment(TypedDict):
    level: UrgencyLevel
    reason: str
    basis_finding_ids: list[str]

class Recommendation(TypedDict):
    action: str
    reason: str
    basis_finding_ids: list[str]

class RecommendationAnalysis(TypedDict):
    status: RecommendationStatus
    urgency: NotRequired[UrgencyAssessment]
    recommendations: NotRequired[list[Recommendation]]
    suggested_questions: NotRequired[list[str]]
    error_code: NotRequired[str]

class ErrorInfo(TypedDict):
    code: str
    message: str    

class FollowUpResult(TypedDict):
    status: FollowUpStatus
    answer: str
    basis_finding_ids: list[str]
    error: ErrorInfo | None

class AIResponse(TypedDict):
    status: ProcessStatus
    scope_status: ScopeStatus | None
    observation_status: ObservationStatus | None
    visual_analysis: VisualAnalysis | None
    recommendation_analysis: RecommendationAnalysis | None
    error: ErrorInfo | None

class GeminiResult(TypedDict):
    scope_status: ScopeStatus
    observation_status: ObservationStatus | None
    visual_analysis: VisualAnalysis | None
