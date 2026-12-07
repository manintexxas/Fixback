# ============================================================
# 1. IMPORT LIBRARY
# ============================================================

import re
from typing import cast

from jsonschema import Draft202012Validator

from ai.contracts import (
    AIResponse,
    FollowUpResult,
    GeminiResult,
    RecommendationAnalysis,
    VisualAnalysis,
)

from ai.schemas import (
    GEMINI_RESULT_SCHEMA,
    RECOMMENDATION_SCHEMA,
    FOLLOWUP_SCHEMA,
)


# ============================================================
# 2. MEMBUAT VALIDATOR
# ============================================================

gemini_validator = Draft202012Validator(
    GEMINI_RESULT_SCHEMA
)

recommendation_validator = Draft202012Validator(
    RECOMMENDATION_SCHEMA
)

followup_validator = Draft202012Validator(
    FOLLOWUP_SCHEMA
)


# ============================================================
# 3. FUNGSI PEMBANTU VALIDASI SCHEMA
# ============================================================

def _validate_schema(
    data: object,
    validator: Draft202012Validator,
    source: str,
) -> None:
    """
    Memeriksa struktur data menggunakan JSON Schema.
    """

    errors = sorted(
        validator.iter_errors(data),
        key=lambda error: tuple(
            str(part) for part in error.absolute_path
        ),
    )

    if errors:
        details = []

        for error in errors[:5]:
            path = ".".join(
                str(part) for part in error.absolute_path
            ) or "root"

            details.append(f"{path}: {error.message}")

        raise ValueError(
            f"Respons {source} tidak sesuai schema: "
            + "; ".join(details)
        )


# ============================================================
# 4. VALIDASI HASIL GEMINI
# ============================================================

def validate_gemini_result(data: object) -> GeminiResult:
    """
    Memeriksa struktur dan konsistensi hasil analisis Gemini.
    """

    # Memastikan struktur JSON sesuai schema.
    _validate_schema(
        data=data,
        validator=gemini_validator,
        source="Gemini",
    )

    result = cast(dict[str, object], data)

    scope_status = result["scope_status"]
    observation_status = result["observation_status"]
    visual_analysis = result["visual_analysis"]

    # --------------------------------------------------------
    # A. VALIDASI SCOPE
    # --------------------------------------------------------

    # Gambar di luar cakupan atau belum dapat dipastikan
    # tidak boleh memiliki hasil pengamatan.
    if scope_status in ("OUT_OF_SCOPE", "UNCERTAIN"):

        if observation_status is not None:
            raise ValueError(
                f"{scope_status} harus memiliki "
                "observation_status null."
            )

        if visual_analysis is not None:
            raise ValueError(
                f"{scope_status} harus memiliki "
                "visual_analysis null."
            )

        return cast(GeminiResult, result)

    # --------------------------------------------------------
    # B. VALIDASI OBSERVATION STATUS
    # --------------------------------------------------------

    if observation_status is None:
        raise ValueError(
            "IN_SCOPE tidak boleh memiliki observation_status null."
        )

    if visual_analysis is None:
        raise ValueError(
            "IN_SCOPE harus memiliki visual_analysis."
        )

    analysis = cast(dict[str, object], visual_analysis)

    findings = cast(
        list[dict[str, object]],
        analysis["findings"],
    )

    # FINDINGS_FOUND harus memiliki minimal satu temuan.
    if observation_status == "FINDINGS_FOUND" and not findings:
        raise ValueError(
            "FINDINGS_FOUND harus memiliki minimal satu temuan."
        )

    # NO_VISIBLE_FINDINGS tidak boleh memiliki temuan.
    if observation_status == "NO_VISIBLE_FINDINGS" and findings:
        raise ValueError(
            "NO_VISIBLE_FINDINGS harus memiliki findings kosong."
        )

    # Gambar yang kualitasnya tidak memadai tidak boleh
    # menghasilkan temuan yang belum dapat dipastikan.
    if (
        observation_status == "INSUFFICIENT_IMAGE_QUALITY"
        and findings
    ):
        raise ValueError(
            "INSUFFICIENT_IMAGE_QUALITY harus memiliki findings kosong."
        )

    # --------------------------------------------------------
    # C. VALIDASI ISI DAN ID TEMUAN
    # --------------------------------------------------------

    seen_ids: set[str] = set()

    for index, finding in enumerate(findings, start=1):

        finding_id = cast(str, finding["id"])
        description = cast(str, finding["description"])
        evidence = cast(list[str], finding["evidence"])

        if not description.strip():
            raise ValueError(
                f"Temuan {finding_id} tidak memiliki deskripsi."
            )

        if not evidence:
            raise ValueError(
                f"Temuan {finding_id} tidak memiliki bukti visual."
            )

        if any(not item.strip() for item in evidence):
            raise ValueError(
                f"Temuan {finding_id} memiliki bukti visual kosong."
            )

        # Format ID: F01, F02, F03, dan seterusnya.
        if not re.fullmatch(r"F(?:0[1-9]|[1-9]\d+)", finding_id):
            raise ValueError(
                f"Format ID temuan tidak valid: {finding_id}."
            )

        if finding_id in seen_ids:
            raise ValueError(
                f"ID temuan duplikat: {finding_id}."
            )

        # ID wajib berurutan sesuai posisi temuan.
        expected_id = f"F{index:02d}"

        if finding_id != expected_id:
            raise ValueError(
                f"ID temuan harus berurutan. "
                f"Diharapkan {expected_id}, ditemukan {finding_id}."
            )

        seen_ids.add(finding_id)

    return cast(GeminiResult, result)


# ============================================================
# 5. VALIDASI HASIL REKOMENDASI
# ============================================================

def validate_recommendation_result(
    data: object,
    visual_analysis: VisualAnalysis,
) -> RecommendationAnalysis:
    """
    Memeriksa rekomendasi dan memastikan referensi ID
    benar-benar berasal dari temuan Gemini.
    """

    # Memastikan struktur JSON sesuai schema.
    _validate_schema(
        data=data,
        validator=recommendation_validator,
        source="Groq Recommendation",
    )

    result = cast(dict[str, object], data)

    # Mengumpulkan semua ID temuan yang tersedia.
    valid_finding_ids = {
        finding["id"]
        for finding in visual_analysis["findings"]
    }

    # Fungsi pembantu untuk memeriksa referensi ID.
    def validate_basis_ids(
        basis_ids: list[str],
        source: str,
        require_nonempty: bool,
    ) -> None:

        if require_nonempty and not basis_ids:
            raise ValueError(
                f"{source} harus memiliki basis_finding_ids."
            )

        unknown_ids = set(basis_ids) - valid_finding_ids

        if unknown_ids:
            raise ValueError(
                f"{source} menggunakan ID temuan "
                f"yang tidak dikenal: {sorted(unknown_ids)}."
            )

        if len(basis_ids) != len(set(basis_ids)):
            raise ValueError(
                f"{source} memiliki basis_finding_ids duplikat."
            )

    # --------------------------------------------------------
    # A. VALIDASI URGENSI
    # --------------------------------------------------------

    urgency = cast(
        dict[str, object],
        result["urgency"],
    )

    urgency_reason = cast(str, urgency["reason"])

    if not urgency_reason.strip():
        raise ValueError(
            "Alasan penilaian urgensi tidak boleh kosong."
        )

    urgency_level = urgency["level"]

    urgency_ids = cast(
        list[str],
        urgency["basis_finding_ids"],
    )

    # UNDETERMINED boleh tidak memiliki ID temuan.
    validate_basis_ids(
        basis_ids=urgency_ids,
        source="Urgency",
        require_nonempty=urgency_level != "UNDETERMINED",
    )

    # --------------------------------------------------------
    # B. VALIDASI REKOMENDASI
    # --------------------------------------------------------

    recommendations = cast(
        list[dict[str, object]],
        result["recommendations"],
    )

    for index, recommendation in enumerate(
        recommendations,
        start=1,
    ):

        action = cast(str, recommendation["action"])
        reason = cast(str, recommendation["reason"])

        if not action.strip():
            raise ValueError(
                f"Action rekomendasi nomor {index} kosong."
            )

        if not reason.strip():
            raise ValueError(
                f"Reason rekomendasi nomor {index} kosong."
            )

        basis_ids = cast(
            list[str],
            recommendation["basis_finding_ids"],
        )

        validate_basis_ids(
            basis_ids=basis_ids,
            source=f"Recommendation {index}",
            require_nonempty=True,
        )

    # --------------------------------------------------------
    # C. VALIDASI PERTANYAAN LANJUTAN
    # --------------------------------------------------------

    questions = cast(
        list[str],
        result["suggested_questions"],
    )

    if any(not question.strip() for question in questions):
        raise ValueError(
            "Suggested questions tidak boleh berisi pertanyaan kosong."
        )

    return cast(RecommendationAnalysis, result)


# ============================================================
# 6. VALIDASI HASIL FOLLOW-UP
# ============================================================

def validate_followup_result(
    data: object,
    analysis_result: AIResponse,
) -> FollowUpResult:
    """
    Memeriksa jawaban follow-up berdasarkan laporan
    yang sudah tersedia.
    """

    # Memastikan struktur JSON sesuai schema.
    _validate_schema(
        data=data,
        validator=followup_validator,
        source="Groq Follow-up",
    )

    result = cast(dict[str, object], data)

    status = result["status"]
    answer = cast(str, result["answer"])

    # Jawaban tidak boleh kosong.
    if not answer.strip():
        raise ValueError(
            "Jawaban follow-up tidak boleh kosong."
        )

    # --------------------------------------------------------
    # A. MENGUMPULKAN ID TEMUAN DARI LAPORAN
    # --------------------------------------------------------

    visual_analysis = analysis_result["visual_analysis"]

    if visual_analysis is not None:
        valid_finding_ids = {
            finding["id"]
            for finding in visual_analysis["findings"]
        }
    else:
        valid_finding_ids = set()

    # --------------------------------------------------------
    # B. MEMVALIDASI REFERENSI ID
    # --------------------------------------------------------

    basis_ids = cast(
        list[str],
        result["basis_finding_ids"],
    )

    unknown_ids = set(basis_ids) - valid_finding_ids

    if unknown_ids:
        raise ValueError(
            "Follow-up menggunakan ID temuan "
            f"yang tidak dikenal: {sorted(unknown_ids)}."
        )

    if len(basis_ids) != len(set(basis_ids)):
        raise ValueError(
            "Follow-up memiliki basis_finding_ids duplikat."
        )

    # Jika model tidak berhasil menjawab pertanyaan,
    # model tidak boleh mengklaim adanya temuan pendukung.
    if status != "ANSWERED" and basis_ids:
        raise ValueError(
            f"Status {status} tidak boleh memiliki "
            "basis_finding_ids."
        )

    # --------------------------------------------------------
    # C. MEMBENTUK HASIL AKHIR
    # --------------------------------------------------------

    # Error diisi None karena validasi berhasil.
    validated_result = {
        **result,
        "error": None,
    }

    return cast(FollowUpResult, validated_result)