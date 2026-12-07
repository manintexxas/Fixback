# ============================================================
# 1. IMPORT LIBRARY
# ============================================================

import json
import unittest
import httpx

from unittest.mock import MagicMock, patch
from openai import APITimeoutError

from ai.config import AIConfig
from ai.contracts import (
    FollowUpStatus,
    ProcessStatus,
    SiteContext,
)

from ai.routing import (
    should_generate_recommendation,
    build_early_response,
)

from ai.providers.groq_client import (
    generate_recommendation,
    answer_followup,
)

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
    """

    return {
        "id": finding_id,
        "object": "Jalan",
        "condition": "Berlubang",
        "description": "Terdapat lubang pada permukaan jalan.",
        "dimensions": None,
        "evidence": [
            "Lubang terlihat pada permukaan jalan."
        ],
        "uncertainties": [
            "Kedalaman lubang tidak diketahui."
        ],
    }


def make_visual_analysis():
    """
    Membuat contoh laporan visual Gemini yang valid.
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
    Membuat contoh output rekomendasi yang valid.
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


def make_valid_followup(
    status="ANSWERED",
    basis_finding_ids=None,
):
    """
    Membuat contoh output follow-up yang valid.
    """

    if basis_finding_ids is None:
        if status == "ANSWERED":
            basis_finding_ids = ["F01"]
        else:
            basis_finding_ids = []

    return {
        "status": status,
        "answer": (
            "Berdasarkan laporan, terdapat lubang pada permukaan jalan. "
            "Kedalamannya belum diketahui."
        ),
        "basis_finding_ids": basis_finding_ids,
    }


def make_ai_response():
    """
    Membuat contoh laporan AI lengkap untuk pengujian follow-up.

    Tidak memerlukan database atau API sungguhan.
    """

    return {
        "status": "COMPLETED",
        "scope_status": "IN_SCOPE",
        "observation_status": "FINDINGS_FOUND",
        "visual_analysis": make_visual_analysis(),
        "recommendation_analysis": make_valid_recommendation(),
        "error": None,
    }


def make_config(api_key="test-groq-api-key"):
    """
    Membuat konfigurasi palsu untuk pengujian Groq.

    API Key hanya nilai buatan untuk simulasi.
    """

    return AIConfig(
        gemini_api_key=None,
        gemini_model=None,
        gemini_timeout_seconds=90,
        groq_api_key=api_key,
        groq_model="test-model",
        groq_timeout_seconds=30,
    )


def configure_fake_chat_response(
    fake_client,
    output_text,
    finish_reason="stop",
):
    """
    Membuat respons Chat Completions palsu.

    Fungsi ini memastikan semua pengujian berjalan tanpa
    menghubungi API Groq sungguhan.
    """

    fake_response = MagicMock()
    fake_choice = MagicMock()

    fake_choice.finish_reason = finish_reason
    fake_choice.message.content = output_text
    fake_choice.message.refusal = None

    fake_response.choices = [fake_choice]

    fake_client.chat.completions.create.return_value = fake_response

    return fake_response, fake_choice


def make_fake_client(output_data):
    """
    Membuat client Groq palsu dengan respons JSON.
    """

    fake_client = MagicMock()

    # Menyesuaikan perilaku context manager SDK.
    fake_client.__enter__.return_value = fake_client

    fake_response, fake_choice = configure_fake_chat_response(
        fake_client,
        json.dumps(output_data, ensure_ascii=False),
    )

    return fake_client, fake_response, fake_choice


# ============================================================
# 3. DAY 3: VALIDASI GEMINI DAN ROUTING
# ============================================================

class TestRouting(unittest.TestCase):

    # Temuan valid harus dapat diteruskan ke proses rekomendasi.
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

    # Kualitas gambar tidak memadai harus membutuhkan pemeriksaan.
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
# 4. DAY 4: VALIDASI HASIL REKOMENDASI
# ============================================================

class TestRecommendationValidation(unittest.TestCase):

    # Output rekomendasi yang valid harus diterima.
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

    # UNDETERMINED boleh tidak memiliki referensi temuan.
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
# 5. DAY 4: GROQ PROVIDER DENGAN MOCK
# ============================================================

class TestGroqRecommendationProvider(unittest.TestCase):

    def setUp(self):
        """
        Menyiapkan client palsu dan respons rekomendasi.
        """

        self.visual = make_visual_analysis()
        self.config = make_config()

        self.fake_client, self.fake_response, self.fake_choice = (
            make_fake_client(make_valid_recommendation())
        )

    # Provider harus dapat memproses rekomendasi tanpa API sungguhan.
    @patch("ai.providers.groq_client.OpenAI")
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

        # Memastikan client dipanggil.
        mock_openai.assert_called_once()

        # Memastikan konfigurasi menggunakan endpoint Groq.
        client_config = mock_openai.call_args.kwargs

        self.assertEqual(
            client_config["base_url"],
            "https://api.groq.com/openai/v1",
        )

        # Memeriksa request Chat Completions.
        request_data = (
            self.fake_client.chat.completions.create.call_args.kwargs
        )

        # User message berisi data laporan.
        payload = json.loads(
            request_data["messages"][1]["content"]
        )

        self.assertEqual(
            payload["site_context"],
            "SCHOOL",
        )

        self.assertEqual(
            payload["visual_analysis"],
            self.visual,
        )

        # Memastikan gambar tidak ikut dikirim.
        self.assertNotIn("image", payload)

        # Memastikan instruksi dikirim sebagai system message.
        self.assertEqual(
            request_data["messages"][0]["role"],
            "system",
        )

        # Memastikan Structured Outputs strict mode aktif.
        self.assertTrue(
            request_data["response_format"]["json_schema"]["strict"]
        )

    # Tanpa API key, provider harus berhenti sebelum membuat client.
    @patch("ai.providers.groq_client.OpenAI")
    def test_missing_api_key_is_rejected(self, mock_openai):
        config = make_config(api_key=None)

        with self.assertRaisesRegex(
            RuntimeError,
            "GROQ_API_KEY belum dikonfigurasi",
        ):
            generate_recommendation(
                visual_analysis=self.visual,
                site_context=SiteContext.SCHOOL,
                config=config,
            )

        mock_openai.assert_not_called()

    # Timeout Groq harus ditangani dengan pesan yang jelas.
    @patch("ai.providers.groq_client.OpenAI")
    def test_groq_timeout_is_handled(self, mock_openai):
        self.fake_client.chat.completions.create.side_effect = (
            APITimeoutError(
                request=httpx.Request(
                    "POST",
                    "https://api.groq.com/openai/v1/chat/completions",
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

    # Respons yang terpotong tidak boleh diterima.
    @patch("ai.providers.groq_client.OpenAI")
    def test_incomplete_groq_response_is_rejected(self, mock_openai):
        self.fake_choice.finish_reason = "length"
        mock_openai.return_value = self.fake_client

        with self.assertRaisesRegex(
            RuntimeError,
            "terpotong",
        ):
            generate_recommendation(
                visual_analysis=self.visual,
                site_context=SiteContext.SCHOOL,
                config=self.config,
            )

    # Respons yang bukan JSON harus ditolak.
    @patch("ai.providers.groq_client.OpenAI")
    def test_invalid_json_response_is_rejected(self, mock_openai):
        self.fake_choice.message.content = "Ini bukan JSON."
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

    # Provider tidak boleh menerima referensi ID temuan palsu.
    @patch("ai.providers.groq_client.OpenAI")
    def test_provider_rejects_unknown_finding_id(self, mock_openai):
        invalid_output = make_valid_recommendation()

        invalid_output["recommendations"][0][
            "basis_finding_ids"
        ] = ["F99"]

        configure_fake_chat_response(
            self.fake_client,
            json.dumps(invalid_output),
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
# 6. DAY 5: GROQ FOLLOW-UP DENGAN MOCK
# ============================================================

class TestGroqFollowUpProvider(unittest.TestCase):

    def setUp(self):
        """
        Menyiapkan laporan analisis dan client Groq palsu.
        """

        self.analysis_result = make_ai_response()
        self.config = make_config()

        self.fake_client, self.fake_response, self.fake_choice = (
            make_fake_client(make_valid_followup())
        )

    # Pertanyaan yang dapat dijawab harus menghasilkan ANSWERED.
    @patch("ai.providers.groq_client.OpenAI")
    def test_answered_followup_with_mock(self, mock_openai):
        mock_openai.return_value = self.fake_client

        question = "Apa kondisi kerusakan yang ditemukan?"

        result = answer_followup(
            analysis_result=self.analysis_result,
            question=question,
            config=self.config,
        )

        self.assertEqual(
            result["status"],
            FollowUpStatus.ANSWERED,
        )

        self.assertEqual(
            result["basis_finding_ids"],
            ["F01"],
        )

        self.assertIsNone(
            result["error"],
        )

        # Memastikan client Groq dipanggil.
        mock_openai.assert_called_once()

        request_data = (
            self.fake_client.chat.completions.create.call_args.kwargs
        )

        # Memastikan system prompt terpisah dari pertanyaan.
        self.assertEqual(
            request_data["messages"][0]["role"],
            "system",
        )

        self.assertEqual(
            request_data["messages"][1]["role"],
            "user",
        )

        # Memastikan pertanyaan dan laporan diteruskan sebagai data.
        payload = json.loads(
            request_data["messages"][1]["content"]
        )

        self.assertEqual(
            payload["question"],
            question,
        )

        self.assertEqual(
            payload["analysis_result"],
            self.analysis_result,
        )

        # Follow-up hanya menerima laporan dan pertanyaan,
        # bukan gambar mentah.
        self.assertNotIn("image", payload)

        self.assertTrue(
            request_data["response_format"]["json_schema"]["strict"]
        )

    # Pertanyaan di luar konteks harus menghasilkan OUT_OF_CONTEXT.
    @patch("ai.providers.groq_client.OpenAI")
    def test_out_of_context_followup(self, mock_openai):
        output = make_valid_followup(
            status="OUT_OF_CONTEXT",
            basis_finding_ids=[],
        )

        configure_fake_chat_response(
            self.fake_client,
            json.dumps(output, ensure_ascii=False),
        )

        mock_openai.return_value = self.fake_client

        result = answer_followup(
            analysis_result=self.analysis_result,
            question="Ceritakan sejarah perkembangan komputer.",
            config=self.config,
        )

        self.assertEqual(
            result["status"],
            FollowUpStatus.OUT_OF_CONTEXT,
        )

        self.assertEqual(
            result["basis_finding_ids"],
            [],
        )

        self.assertIsNone(
            result["error"],
        )

    # Informasi yang tidak tersedia harus menghasilkan NEEDS_INFORMATION.
    @patch("ai.providers.groq_client.OpenAI")
    def test_needs_information_followup(self, mock_openai):
        output = make_valid_followup(
            status="NEEDS_INFORMATION",
            basis_finding_ids=[],
        )

        configure_fake_chat_response(
            self.fake_client,
            json.dumps(output, ensure_ascii=False),
        )

        mock_openai.return_value = self.fake_client

        result = answer_followup(
            analysis_result=self.analysis_result,
            question="Berapa kedalaman pasti lubang tersebut?",
            config=self.config,
        )

        self.assertEqual(
            result["status"],
            FollowUpStatus.NEEDS_INFORMATION,
        )

        self.assertEqual(
            result["basis_finding_ids"],
            [],
        )

        self.assertIsNone(
            result["error"],
        )

    # ID temuan palsu harus menghasilkan FAILED.
    @patch("ai.providers.groq_client.OpenAI")
    def test_unknown_followup_finding_id_is_rejected(self, mock_openai):
        output = make_valid_followup(
            status="ANSWERED",
            basis_finding_ids=["F99"],
        )

        configure_fake_chat_response(
            self.fake_client,
            json.dumps(output, ensure_ascii=False),
        )

        mock_openai.return_value = self.fake_client

        result = answer_followup(
            analysis_result=self.analysis_result,
            question="Apa kerusakan yang ditemukan?",
            config=self.config,
        )

        self.assertEqual(
            result["status"],
            FollowUpStatus.FAILED,
        )

        self.assertEqual(
            result["error"]["code"],
            "INVALID_FOLLOWUP_RESPONSE",
        )

    # Tanpa API key, follow-up harus mengembalikan FAILED.
    @patch("ai.providers.groq_client.OpenAI")
    def test_missing_api_key_returns_failed(self, mock_openai):
        config = make_config(api_key=None)

        result = answer_followup(
            analysis_result=self.analysis_result,
            question="Apa kondisi jalan?",
            config=config,
        )

        self.assertEqual(
            result["status"],
            FollowUpStatus.FAILED,
        )

        self.assertEqual(
            result["error"]["code"],
            "GROQ_REQUEST_FAILED",
        )

        mock_openai.assert_not_called()

    # Timeout pada Groq harus ditangani sebagai FAILED.
    @patch("ai.providers.groq_client.OpenAI")
    def test_groq_timeout_returns_failed(self, mock_openai):
        self.fake_client.chat.completions.create.side_effect = (
            APITimeoutError(
                request=httpx.Request(
                    "POST",
                    "https://api.groq.com/openai/v1/chat/completions",
                )
            )
        )

        mock_openai.return_value = self.fake_client

        result = answer_followup(
            analysis_result=self.analysis_result,
            question="Apa kondisi jalan?",
            config=self.config,
        )

        self.assertEqual(
            result["status"],
            FollowUpStatus.FAILED,
        )

        self.assertEqual(
            result["error"]["code"],
            "GROQ_REQUEST_FAILED",
        )

    # Pertanyaan kosong tidak perlu dikirim ke API.
    @patch("ai.providers.groq_client.OpenAI")
    def test_empty_question_does_not_call_groq(self, mock_openai):
        result = answer_followup(
            analysis_result=self.analysis_result,
            question="   ",
            config=self.config,
        )

        self.assertEqual(
            result["status"],
            FollowUpStatus.NEEDS_INFORMATION,
        )

        self.assertEqual(
            result["basis_finding_ids"],
            [],
        )

        self.assertIsNone(
            result["error"],
        )

        mock_openai.assert_not_called()


# ============================================================
# 7. MENJALANKAN SEMUA PENGUJIAN
# ============================================================

if __name__ == "__main__":
    unittest.main(verbosity=2)