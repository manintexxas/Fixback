# 1. Library bawaan Python
import re
from typing import cast

# 2. Library eksternal
from jsonschema import Draft202012Validator

# 3. Library internal proyek
from ai.contracts import GeminiResult
from ai.schemas import GEMINI_RESULT_SCHEMA

validator = Draft202012Validator(GEMINI_RESULT_SCHEMA)


def validate_gemini_result(data: object) -> GeminiResult:
    # 1. Validasi struktur JSON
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
            "Respons Gemini tidak sesuai schema: "
            + "; ".join(details)
        )

    result = cast(dict[str, object], data)

    # 2. Ambil status hasil analisis
    scope_status = result["scope_status"]
    observation_status = result["observation_status"]
    visual_analysis = result["visual_analysis"]

    # 3. OUT_OF_SCOPE dan UNCERTAIN
    if scope_status in ("OUT_OF_SCOPE", "UNCERTAIN"):

        if observation_status is not None:
            raise ValueError(
                f"{scope_status} harus memiliki observation_status null."
            )

        if visual_analysis is not None:
            raise ValueError(
                f"{scope_status} harus memiliki visual_analysis null."
            )

        return cast(GeminiResult, result)

    # 4. IN_SCOPE
    if observation_status is None:
        raise ValueError(
            "IN_SCOPE tidak boleh memiliki observation_status null."
        )

    if visual_analysis is None:
        raise ValueError(
            "IN_SCOPE harus memiliki visual_analysis."
        )

    analysis = cast(dict[str, object], visual_analysis)
    findings = cast(list[object], analysis["findings"])

    # 5. Periksa konsistensi jumlah temuan
    if observation_status == "FINDINGS_FOUND" and not findings:
        raise ValueError(
            "FINDINGS_FOUND harus memiliki minimal satu temuan."
        )

    if observation_status == "NO_VISIBLE_FINDINGS" and findings:
        raise ValueError(
            "NO_VISIBLE_FINDINGS harus memiliki findings kosong."
        )

    # 6. Memastikan kualitas gambar yang tidak memadai
    #   tidak menghasilkan temuan yang belum bisa dipertanggungjawabkan.
    if observation_status == "INSUFFICIENT_IMAGE_QUALITY" and findings:
        raise ValueError(
            "INSUFFICIENT_IMAGE_QUALITY harus memiliki findings kosong."
    )
    # 7. Memeriksa format, keunikan, dan urutan ID temuan.
    seen_ids: set[str] = set()

    # enumerate menghitung urutan temuan mulai dari angka 1.
    for index, finding in enumerate(findings, start=1):

        # Mengambil data satu temuan dalam bentuk dictionary.
        finding_data = cast(dict[str, object], finding)

        # Mengambil ID dari temuan yang sedang diperiksa.
        finding_id = cast(str, finding_data["id"])

        # Memastikan format ID sesuai pola F01, F02, F03, dan seterusnya.
        if not re.fullmatch(r"F(?:0[1-9]|[1-9]\d+)", finding_id):
            raise ValueError(
                f"Format ID temuan tidak valid: {finding_id}."
            )

        # Memastikan ID belum pernah digunakan sebelumnya.
        if finding_id in seen_ids:
            raise ValueError(
                f"ID temuan duplikat: {finding_id}."
            )

        # Membuat ID yang seharusnya berdasarkan urutan temuan.
        expected_id = f"F{index:02d}"

        # Memastikan ID aktual sesuai dengan urutan yang diharapkan.
        if finding_id != expected_id:
            raise ValueError(
                f"ID temuan harus berurutan. "
                f"Diharapkan {expected_id}, ditemukan {finding_id}."
            )

        # Menyimpan ID agar dapat diperiksa pada temuan berikutnya.
        seen_ids.add(finding_id)

    return cast(GeminiResult, result)