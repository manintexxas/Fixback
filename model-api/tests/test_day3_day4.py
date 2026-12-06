
# ============================================================
# 1. IMPORT LIBRARY
# ============================================================

# Library bawaan Python untuk automated testing.
import json
import unittest

# Library HTTP untuk membuat objek request simulasi timeout.
import httpx

# Digunakan untuk membuat simulasi OpenAI tanpa API sungguhan.
from unittest.mock import MagicMock, patch

# Exception timeout dari OpenAI SDK.
from openai import APITimeoutError

# Konfigurasi dan kontrak proyek.
from ai.config import AIConfig
from ai.contracts import ProcessStatus, SiteContext

# Fungsi routing Day 3.
from ai.routing import (
    should_generate_recommendation,
    build_early_response,
)

# Provider GPT Day 4.
from ai.providers.openai_client import generate_recommendation

# Fungsi validasi Gemini dan GPT.
from ai.validation import (
    validate_gemini_result,
    validate_recommendation_result,
)


# ============================================================
# 2. DATA PEMBANTU UNTUK PENGUJIAN
# ============================================================

def make_finding(finding_id="F01"):
    """
    Membuat satu contoh temuan visual yang valid.

    Fungsi ini menghindari penulisan data temuan berulang kali
    pada setiap pengujian.
    """

    return {
        "id": finding_id,
        "object": "Jalan",
        "condition": "Berlubang",
        "description": "Terdapat lubang pada permukaan jalan.",
        "dimensions": None,
        "evidence": ["Lubang terlihat pada permukaan jalan."],
        "uncertainties": ["Kedalaman lubang tidak diketahui."],
    }


def make_visual_analysis():
    """
    Membuat contoh laporan visual Gemini yang sudah sesuai kontrak.
    """

    return {
        "summary": "Terdapat kerusakan pada permukaan jalan.",
        "findings": [
            make_finding("F01"),
            make_finding("F02"),
        ],
        "limitations": [
            "Kedalaman kerusakan tidak dapat dipastikan dari gambar."
        ],
    }


def make_gemini_result(
    scope_status="IN_SCOPE",
    observation_status="FINDINGS_FOUND",
    visual_analysis=None,
):
    """
    Membuat contoh hasil Gemini untuk menguji routing.

    Nilai default menghasilkan gambar relevan dengan temuan.
    """

    if visual_analysis is None:
        if scope_status == "IN_SCOPE":
            if observation_status == "FINDINGS_FOUND":
                visual_analysis = make_visual_analysis()
            else:
                visual_analysis = {
                    "summary": "Kondisi gambar telah diamati.",
                    "findings": [],
                    "limitations": [],
                }
        else:
            visual_analysis = None

    return {
        "scope_status": scope_status,
        "observation_status": observation_status,
        "visual_analysis": visual_analysis,
    }


def make_valid_recommendation():
    """
    Membuat contoh output GPT yang sesuai schema.

    Kedua rekomendasi merujuk kepada ID temuan Gemini.
    """

    return {
        "status": "COMPLETED",
        "urgency": {
            "level": "MEDIUM",
            "reason": "Kerusakan terlihat dan memerlukan tindak lanjut.",
            "basis_finding_ids": ["F01", "F02"],
        },
        "recommendations": [
            {
                "action": "Lakukan pemeriksaan langsung pada permukaan jalan.",
                "reason": "Kondisi lubang perlu diperiksa lebih lanjut.",
                "basis_finding_ids": ["F01"],
            }
        ],
        "suggested_questions": [
            "Sejak kapan kerusakan jalan mulai terlihat?"
        ],
    }


def make_config(api_key="test-api-key"):
    """
    Membuat konfigurasi palsu untuk pengujian OpenAI.

    API Key ini hanya nilai buatan untuk simulasi.
    Tidak digunakan untuk mengakses layanan OpenAI.
    """

    return AIConfig(
        gemini_api_key=None,
        openai_api_key=api_key,
        gemini_model=None,
        openai_model="test-model",
        gemini_timeout_seconds=90,
        openai_timeout_seconds=30,
    )


# ============================================================
# 3. DAY 3: VALIDASI GEMINI DAN ROUTING
# ============================================================

class TestDay3Routing(unittest.TestCase):

    # Memastikan hasil Gemini yang valid dapat diarahkan ke GPT.
    def test_findings_found_can_continue_to_gpt(self):
        data = make_gemini_result()

        result = validate_gemini_result(data)

        self.assertTrue(
            should_generate_recommendation(result)
        )

        self.assertIsNone(
            build_early_response(result)
        )

    # OUT_OF_SCOPE harus dihentikan dengan status SKIPPED.
    def test_out_of_scope_returns_skipped(self):
        data = make_gemini_result(
            scope_status="OUT_OF_SCOPE",
            observation_status=None,
        )

        result = validate_gemini_result(data)
        response = build_early_response(result)

        self.assertFalse(
            should_generate_recommendation(result)
        )

        self.assertEqual(
            response["status"],
            ProcessStatus.SKIPPED,
        )

        self.assertIsNone(
            response["recommendation_analysis"]
        )

    # UNCERTAIN harus membutuhkan pemeriksaan ulang.
    def test_uncertain_returns_needs_review(self):
        data = make_gemini_result(
            scope_status="UNCERTAIN",
            observation_status=None,
        )

        result = validate_gemini_result(data)
        response = build_early_response(result)

        self.assertFalse(
            should_generate_recommendation(result)
        )

        self.assertEqual(
            response["status"],
            ProcessStatus.NEEDS_REVIEW,
        )

    # Gambar relevan tetapi kualitasnya tidak memadai
    # tidak boleh diteruskan ke GPT.
    def test_insufficient_quality_returns_needs_review(self):
        data = make_gemini_result(
            observation_status="INSUFFICIENT_IMAGE_QUALITY",
        )

        result = validate_gemini_result(data)
        response = build_early_response(result)

        self.assertFalse(
            should_generate_recommendation(result)
        )

        self.assertEqual(
            response["status"],
            ProcessStatus.NEEDS_REVIEW,
        )

    # Gambar relevan tanpa temuan abnormal harus SKIPPED.
    def test_no_visible_findings_returns_skipped(self):
        data = make_gemini_result(
            observation_status="NO_VISIBLE_FINDINGS",
        )

        result = validate_gemini_result(data)
        response = build_early_response(result)

        self.assertFalse(
            should_generate_recommendation(result)
        )

        self.assertEqual(
            response["status"],
            ProcessStatus.SKIPPED,
        )

    # Temuan tanpa deskripsi tidak boleh lolos.
    def test_empty_description_is_rejected(self):
        analysis = make_visual_analysis()
        analysis["findings"][0]["description"] = "   "

        data = make_gemini_result(
            visual_analysis=analysis,
        )

        with self.assertRaisesRegex(
            ValueError,
            "tidak memiliki deskripsi",
        ):
            validate_gemini_result(data)

    # Temuan tanpa bukti visual tidak boleh lolos.
    def test_empty_evidence_is_rejected(self):
        analysis = make_visual_analysis()
        analysis["findings"][0]["evidence"] = []

        data = make_gemini_result(
            visual_analysis=analysis,
        )

        with self.assertRaisesRegex(
            ValueError,
            "tidak memiliki bukti visual",
        ):
            validate_gemini_result(data)


# ============================================================
# 4. DAY 4: VALIDASI HASIL GPT
# ============================================================

class TestRecommendationValidation(unittest.TestCase):

    # Output GPT yang benar harus diterima.
    def test_valid_recommendation_is_accepted(self):
        data = make_valid_recommendation()
        visual = make_visual_analysis()

        result = validate_recommendation_result(
            data=data,
            visual_analysis=visual,
        )

        self.assertEqual(
            result["status"],
            "COMPLETED",
        )

    # Urgency tidak boleh merujuk ID yang tidak tersedia.
    def test_unknown_urgency_finding_id_is_rejected(self):
        data = make_valid_recommendation()

        data["urgency"]["basis_finding_ids"] = ["F99"]

        with self.assertRaisesRegex(
            ValueError,
            "ID temuan yang tidak dikenal",
        ):
            validate_recommendation_result(
                data=data,
                visual_analysis=make_visual_analysis(),
            )

    # Rekomendasi tidak boleh merujuk ID palsu.
    def test_unknown_recommendation_finding_id_is_rejected(self):
        data = make_valid_recommendation()

        data["recommendations"][0]["basis_finding_ids"] = ["F99"]

        with self.assertRaisesRegex(
            ValueError,
            "ID temuan yang tidak dikenal",
        ):
            validate_recommendation_result(
                data=data,
                visual_analysis=make_visual_analysis(),
            )

    # Rekomendasi wajib mempunyai referensi temuan.
    def test_recommendation_without_basis_is_rejected(self):
        data = make_valid_recommendation()

        data["recommendations"][0]["basis_finding_ids"] = []

        with self.assertRaisesRegex(
            ValueError,
            "harus memiliki basis_finding_ids",
        ):
            validate_recommendation_result(
                data=data,
                visual_analysis=make_visual_analysis(),
            )

    # Jika urgensi tidak dapat dipastikan,
    # basis_finding_ids boleh kosong.
    def test_undetermined_urgency_can_have_empty_basis(self):
        data = make_valid_recommendation()

        data["urgency"] = {
            "level": "UNDETERMINED",
            "reason": "Bukti visual belum cukup.",
            "basis_finding_ids": [],
        }

        result = validate_recommendation_result(
            data=data,
            visual_analysis=make_visual_analysis(),
        )

        self.assertEqual(
            result["urgency"]["level"],
            "UNDETERMINED",
        )

    # Pertanyaan kosong tidak boleh diterima.
    def test_empty_suggested_question_is_rejected(self):
        data = make_valid_recommendation()

        data["suggested_questions"] = ["   "]

        with self.assertRaisesRegex(
            ValueError,
            "pertanyaan kosong",
        ):
            validate_recommendation_result(
                data=data,
                visual_analysis=make_visual_analysis(),
            )


# ============================================================
# 5. DAY 4: OPENAI PROVIDER DENGAN MOCK
# ============================================================

class TestOpenAIProvider(unittest.TestCase):

    def setUp(self):
        """
        Menyiapkan client palsu dan respons GPT.

        Tidak ada koneksi ke server OpenAI.
        """

        self.visual = make_visual_analysis()
        self.config = make_config()

        # Membuat client OpenAI palsu.
        self.fake_client = MagicMock()

        # Menyesuaikan perilaku context manager OpenAI.
        self.fake_client.__enter__.return_value = self.fake_client

        # Membuat respons GPT palsu dengan JSON valid.
        self.fake_response = MagicMock()
        self.fake_response.status = "completed"
        self.fake_response.output_text = json.dumps(
            make_valid_recommendation()
        )

        self.fake_client.responses.create.return_value = (
            self.fake_response
        )

    # Memastikan provider dapat memproses respons GPT
    # tanpa menghubungi OpenAI sungguhan.
    @patch("ai.providers.openai_client.OpenAI")
    def test_recommendation_provider_with_mock(self, mock_openai):
        mock_openai.return_value = self.fake_client

        result = generate_recommendation(
            visual_analysis=self.visual,
            site_context=SiteContext.SCHOOL,
            config=self.config,
        )

        self.assertEqual(
            result["status"],
            "COMPLETED",
        )

        self.assertEqual(
            result["urgency"]["level"],
            "MEDIUM",
        )

        # Memastikan OpenAI client dipanggil.
        mock_openai.assert_called_once()

        # Memeriksa input yang dikirim kepada GPT.
        request_data = (
            self.fake_client.responses.create.call_args.kwargs
        )

        payload = json.loads(request_data["input"])

        # GPT hanya menerima data visual Gemini,
        # bukan gambar mentah.
        self.assertEqual(
            payload["site_context"],
            "SCHOOL",
        )

        self.assertEqual(
            payload["visual_analysis"],
            self.visual,
        )

        self.assertNotIn("image", payload)

        # Memastikan Structured Outputs diaktifkan.
        self.assertTrue(
            request_data["text"]["format"]["strict"]
        )

    # Tanpa API Key, provider harus berhenti sebelum membuat client.
    @patch("ai.providers.openai_client.OpenAI")
    def test_missing_api_key_is_rejected(self, mock_openai):
        config = make_config(api_key=None)

        with self.assertRaisesRegex(
            RuntimeError,
            "OPENAI_API_KEY belum dikonfigurasi",
        ):
            generate_recommendation(
                visual_analysis=self.visual,
                site_context=SiteContext.SCHOOL,
                config=config,
            )

        mock_openai.assert_not_called()

    # Jika GPT timeout, provider memberikan error yang jelas.
    @patch("ai.providers.openai_client.OpenAI")
    def test_openai_timeout_is_handled(self, mock_openai):
        self.fake_client.responses.create.side_effect = (
            APITimeoutError(
                request=httpx.Request(
                    "POST",
                    "https://api.openai.com/v1/responses",
                )
            )
        )

        mock_openai.return_value = self.fake_client

        with self.assertRaisesRegex(
            RuntimeError,
            "melewati batas waktu",
        ):
            generate_recommendation(
                visual_analysis=self.visual,
                site_context=SiteContext.SCHOOL,
                config=self.config,
            )

    # Respons yang belum selesai tidak boleh diterima.
    @patch("ai.providers.openai_client.OpenAI")
    def test_incomplete_openai_response_is_rejected(self, mock_openai):
        self.fake_response.status = "in_progress"
        mock_openai.return_value = self.fake_client

        with self.assertRaisesRegex(
            RuntimeError,
            "belum selesai",
        ):
            generate_recommendation(
                visual_analysis=self.visual,
                site_context=SiteContext.SCHOOL,
                config=self.config,
            )

    # Respons yang bukan JSON harus ditolak.
    @patch("ai.providers.openai_client.OpenAI")
    def test_invalid_json_response_is_rejected(self, mock_openai):
        self.fake_response.output_text = "Ini bukan JSON."
        mock_openai.return_value = self.fake_client

        with self.assertRaisesRegex(
            RuntimeError,
            "bukan JSON yang valid",
        ):
            generate_recommendation(
                visual_analysis=self.visual,
                site_context=SiteContext.SCHOOL,
                config=self.config,
            )

    # GPT tidak boleh menghasilkan referensi ID yang palsu.
    @patch("ai.providers.openai_client.OpenAI")
    def test_provider_rejects_unknown_finding_id(self, mock_openai):
        invalid_output = make_valid_recommendation()

        invalid_output["recommendations"][0][
            "basis_finding_ids"
        ] = ["F99"]

        self.fake_response.output_text = json.dumps(
            invalid_output
        )

        mock_openai.return_value = self.fake_client

        with self.assertRaisesRegex(
            ValueError,
            "ID temuan yang tidak dikenal",
        ):
            generate_recommendation(
                visual_analysis=self.visual,
                site_context=SiteContext.SCHOOL,
                config=self.config,
            )


# ============================================================
# 6. MENJALANKAN SEMUA PENGUJIAN
# ============================================================

if __name__ == "__main__":
    unittest.main(verbosity=2)
