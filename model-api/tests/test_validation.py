# 1. Library bawaan Python untuk automated testing
import unittest

# 2. Fungsi validator yang akan diuji
from ai.validation import validate_gemini_result


# Membuat satu contoh temuan untuk digunakan dalam pengujian.
def make_finding(finding_id="F01"):
    return {
        "id": finding_id,
        "object": "Jalan",
        "condition": "Berlubang",
        "description": "Terdapat lubang pada permukaan jalan.",
        "dimensions": None,
        "evidence": ["Lubang terlihat pada permukaan jalan."],
        "uncertainties": ["Kedalaman lubang tidak diketahui."]
    }


# Membuat contoh hasil analisis IN_SCOPE.
# Fungsi ini menghindari penulisan struktur JSON berulang kali.
def make_result(observation_status="FINDINGS_FOUND", findings=None):
    if findings is None:
        findings = (
            [make_finding()]
            if observation_status == "FINDINGS_FOUND"
            else []
        )

    return {
        "scope_status": "IN_SCOPE",
        "observation_status": observation_status,
        "visual_analysis": {
            "summary": "Hasil pengamatan kondisi fasilitas.",
            "findings": findings,
            "limitations": []
        }
    }


# Mengelompokkan seluruh pengujian validator.
class TestGeminiValidation(unittest.TestCase):

    # Memastikan hasil analisis yang benar diterima.
    def test_valid_result_is_accepted(self):
        data = make_result()

        result = validate_gemini_result(data)

        self.assertEqual(result, data)

    # Memastikan field wajib yang hilang akan ditolak.
    def test_missing_required_field_is_rejected(self):
        data = make_result()
        del data["visual_analysis"]["summary"]

        with self.assertRaises(ValueError):
            validate_gemini_result(data)

    # FINDINGS_FOUND harus memiliki minimal satu temuan.
    def test_findings_found_without_findings_is_rejected(self):
        data = make_result(
            observation_status="FINDINGS_FOUND",
            findings=[]
        )

        with self.assertRaisesRegex(ValueError, "minimal satu temuan"):
            validate_gemini_result(data)

    # NO_VISIBLE_FINDINGS harus memiliki findings kosong.
    def test_no_visible_findings_with_findings_is_rejected(self):
        data = make_result(
            observation_status="NO_VISIBLE_FINDINGS",
            findings=[make_finding()]
        )

        with self.assertRaisesRegex(ValueError, "findings kosong"):
            validate_gemini_result(data)

    # NO_VISIBLE_FINDINGS dengan findings kosong harus diterima.
    def test_no_visible_findings_is_accepted(self):
        data = make_result("NO_VISIBLE_FINDINGS")

        validate_gemini_result(data)

    # OUT_OF_SCOPE harus memiliki observation_status dan visual_analysis null.
    def test_out_of_scope_with_observation_status_is_rejected(self):
        data = {
            "scope_status": "OUT_OF_SCOPE",
            "observation_status": "FINDINGS_FOUND",
            "visual_analysis": None
        }

        with self.assertRaisesRegex(ValueError, "observation_status null"):
            validate_gemini_result(data)

    # OUT_OF_SCOPE dengan kedua field null harus diterima.
    def test_valid_out_of_scope_is_accepted(self):
        data = {
            "scope_status": "OUT_OF_SCOPE",
            "observation_status": None,
            "visual_analysis": None
        }

        validate_gemini_result(data)

    # UNCERTAIN tidak boleh memiliki visual_analysis.
    def test_uncertain_with_visual_analysis_is_rejected(self):
        data = {
            "scope_status": "UNCERTAIN",
            "observation_status": None,
            "visual_analysis": {
                "summary": "Gambar tidak dapat dipastikan.",
                "findings": [],
                "limitations": []
            }
        }

        with self.assertRaisesRegex(ValueError, "visual_analysis null"):
            validate_gemini_result(data)

    # INSFFICIENT_IMAGE_QUALITY tidak boleh menghasilkan temuan.
    def test_insufficient_quality_with_findings_is_rejected(self):
        data = make_result(
            observation_status="INSUFFICIENT_IMAGE_QUALITY",
            findings=[make_finding()]
        )

        with self.assertRaisesRegex(ValueError, "findings kosong"):
            validate_gemini_result(data)

    # INSFFICIENT_IMAGE_QUALITY dengan temuan kosong harus diterima.
    def test_valid_insufficient_quality_is_accepted(self):
        data = make_result("INSUFFICIENT_IMAGE_QUALITY")

        validate_gemini_result(data)

    # ID harus memiliki format F01, F02, F03, dan seterusnya.
    def test_invalid_id_format_is_rejected(self):
        data = make_result(
            findings=[make_finding("F1")]
        )

        with self.assertRaisesRegex(ValueError, "Format ID"):
            validate_gemini_result(data)

    # Dua temuan tidak boleh menggunakan ID yang sama.
    def test_duplicate_id_is_rejected(self):
        data = make_result(
            findings=[
                make_finding("F01"),
                make_finding("F01")
            ]
        )

        with self.assertRaisesRegex(ValueError, "ID temuan duplikat"):
            validate_gemini_result(data)

    # ID harus berurutan sesuai posisi temuan.
    def test_non_sequential_id_is_rejected(self):
        data = make_result(
            findings=[
                make_finding("F01"),
                make_finding("F03")
            ]
        )

        with self.assertRaisesRegex(ValueError, "harus berurutan"):
            validate_gemini_result(data)


# Menjalankan pengujian ketika file dieksekusi secara langsung.
if __name__ == "__main__":
    unittest.main()