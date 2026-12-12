# ============================================================
# 1. IMPORT LIBRARY
# ============================================================

import unittest

from unittest.mock import patch

from ai.ai_response import ai_response
from ai.ai_followup import ai_followup

from ai.config import AIConfig

from ai.contracts import (
    FollowUpStatus,
    ObservationStatus,
    ProcessStatus,
    RecommendationStatus,
    ScopeStatus,
    SiteContext,
)


# ============================================================
# 2. DATA PEMBANTU PENGUJIAN
# ============================================================

def make_config():
    """
    Membuat konfigurasi palsu untuk pengujian orchestrator.
    Tidak menggunakan API sungguhan.
    """

    return AIConfig(
        gemini_api_key="fake-gemini-key",
        gemini_model="fake-gemini-model",
        gemini_timeout_seconds=90,
        groq_api_key="fake-groq-key",
        groq_model="fake-groq-model",
        groq_timeout_seconds=30,
    )


def make_visual_analysis():
    """
    Membuat laporan visual Gemini dengan satu temuan valid.
    """

    return {
        "summary": "Terdapat kerusakan pada permukaan jalan.",
        "findings": [
            {
                "id": "F01",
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
        ],
        "limitations": [
            "Kedalaman kerusakan tidak dapat dipastikan."
        ],
    }


def make_gemini_result(
    scope_status=ScopeStatus.IN_SCOPE,
    observation_status=ObservationStatus.FINDINGS_FOUND,
):
    """
    Membuat hasil Gemini sesuai status yang sedang diuji.
    """

    if scope_status != ScopeStatus.IN_SCOPE:
        visual_analysis = None

    elif observation_status == ObservationStatus.FINDINGS_FOUND:
        visual_analysis = make_visual_analysis()

    else:
        visual_analysis = {
            "summary": "Tidak ditemukan kondisi abnormal yang terlihat.",
            "findings": [],
            "limitations": [],
        }

    return {
        "scope_status": scope_status,
        "observation_status": observation_status,
        "visual_analysis": visual_analysis,
    }


def make_recommendation():
    """
    Membuat hasil rekomendasi Groq yang valid.
    """

    return {
        "status": RecommendationStatus.COMPLETED,
        "urgency": {
            "level": "MEDIUM",
            "reason": "Kerusakan memerlukan pemeriksaan lebih lanjut.",
            "basis_finding_ids": ["F01"],
        },
        "recommendations": [
            {
                "action": "Lakukan pemeriksaan langsung pada jalan.",
                "reason": "Kedalaman kerusakan belum diketahui.",
                "basis_finding_ids": ["F01"],
            }
        ],
        "suggested_questions": [
            "Sejak kapan kerusakan mulai terlihat?"
        ],
    }


def make_ai_report():
    """
    Membuat laporan lengkap yang dapat digunakan untuk follow-up.
    """

    return {
        "status": ProcessStatus.COMPLETED,
        "scope_status": ScopeStatus.IN_SCOPE,
        "observation_status": ObservationStatus.FINDINGS_FOUND,
        "visual_analysis": make_visual_analysis(),
        "recommendation_analysis": make_recommendation(),
        "error": None,
    }


def make_followup_result():
    """
    Membuat contoh jawaban follow-up yang valid.
    """

    return {
        "status": FollowUpStatus.ANSWERED,
        "answer": (
            "Laporan menunjukkan adanya lubang pada permukaan jalan. "
            "Kedalamannya belum dapat dipastikan."
        ),
        "basis_finding_ids": ["F01"],
        "error": None,
    }


# ============================================================
# 3. DAY 6: PENGUJIAN AI RESPONSE
# ============================================================

class TestAIResponse(unittest.TestCase):

    def setUp(self):
        """
        Menyiapkan konfigurasi dan data pengujian.
        """

        self.config = make_config()
        self.gemini_result = make_gemini_result()
        self.recommendation = make_recommendation()

        self.image_bytes = b"fake-image-data"
        self.mime_type = "image/jpeg"

    # --------------------------------------------------------
    # A. VALIDASI INPUT
    # --------------------------------------------------------

    def test_invalid_inputs_are_rejected_before_model_calls(self):
        """
        Input tidak valid harus dihentikan sebelum memanggil model.
        """

        test_cases = [
            (
                b"",
                "image/jpeg",
                SiteContext.SCHOOL,
                "EMPTY_IMAGE",
            ),
            (
                self.image_bytes,
                "application/json",
                SiteContext.SCHOOL,
                "INVALID_MIME_TYPE",
            ),
            (
                self.image_bytes,
                "image/jpeg",
                "UNKNOWN_LOCATION",
                "INVALID_SITE_CONTEXT",
            ),
        ]

        for image, mime, context, expected_code in test_cases:

            with self.subTest(expected_code=expected_code):

                with patch(
                    "ai.ai_response.load_config"
                ) as mock_config, patch(
                    "ai.ai_response.analyze_image"
                ) as mock_gemini, patch(
                    "ai.ai_response.generate_recommendation"
                ) as mock_groq:

                    result = ai_response(
                        image_bytes=image,
                        mime_type=mime,
                        site_context=context,
                    )

                    self.assertEqual(
                        result["status"],
                        ProcessStatus.FAILED,
                    )

                    self.assertEqual(
                        result["error"]["code"],
                        expected_code,
                    )

                    # Tidak boleh ada provider yang dipanggil.
                    mock_config.assert_not_called()
                    mock_gemini.assert_not_called()
                    mock_groq.assert_not_called()

    # --------------------------------------------------------
    # B. VALIDASI KONFIGURASI
    # --------------------------------------------------------

    @patch("ai.ai_response.load_config")
    def test_configuration_failure_returns_failed(self, mock_config):
        """
        Kegagalan membaca konfigurasi harus menghasilkan FAILED.
        """

        mock_config.side_effect = RuntimeError(
            "Configuration unavailable"
        )

        result = ai_response(
            image_bytes=self.image_bytes,
            mime_type=self.mime_type,
            site_context=SiteContext.SCHOOL,
        )

        self.assertEqual(
            result["status"],
            ProcessStatus.FAILED,
        )

        self.assertEqual(
            result["error"]["code"],
            "CONFIGURATION_ERROR",
        )

    # --------------------------------------------------------
    # C. VALIDASI GEMINI
    # --------------------------------------------------------

    @patch("ai.ai_response.load_config")
    @patch("ai.ai_response.analyze_image")
    def test_gemini_failure_returns_failed(
        self,
        mock_gemini,
        mock_config,
    ):
        """
        Kegagalan Gemini harus menghentikan seluruh proses.
        """

        mock_config.return_value = self.config

        mock_gemini.side_effect = RuntimeError(
            "Gemini connection failed"
        )

        with patch(
            "ai.ai_response.generate_recommendation"
        ) as mock_groq:

            result = ai_response(
                image_bytes=self.image_bytes,
                mime_type=self.mime_type,
                site_context=SiteContext.SCHOOL,
            )

            self.assertEqual(
                result["status"],
                ProcessStatus.FAILED,
            )

            self.assertEqual(
                result["error"]["code"],
                "GEMINI_ANALYSIS_FAILED",
            )

            mock_groq.assert_not_called()

    @patch("ai.ai_response.load_config")
    @patch("ai.ai_response.analyze_image")
    def test_invalid_gemini_result_returns_failed(
        self,
        mock_gemini,
        mock_config,
    ):
        """
        Hasil Gemini yang gagal validasi tidak boleh diteruskan.
        """

        mock_config.return_value = self.config

        mock_gemini.side_effect = ValueError(
            "Invalid Gemini schema"
        )

        with patch(
            "ai.ai_response.generate_recommendation"
        ) as mock_groq:

            result = ai_response(
                image_bytes=self.image_bytes,
                mime_type=self.mime_type,
                site_context=SiteContext.SCHOOL,
            )

            self.assertEqual(
                result["status"],
                ProcessStatus.FAILED,
            )

            self.assertEqual(
                result["error"]["code"],
                "INVALID_GEMINI_RESULT",
            )

            mock_groq.assert_not_called()

    # --------------------------------------------------------
    # D. EARLY RETURN
    # --------------------------------------------------------

    def test_early_return_branches_do_not_call_groq(self):
        """
        Semua status yang tidak membutuhkan rekomendasi
        harus berhenti tanpa memanggil Groq.
        """

        test_cases = [
            (
                make_gemini_result(
                    scope_status=ScopeStatus.OUT_OF_SCOPE,
                    observation_status=None,
                ),
                ProcessStatus.SKIPPED,
            ),
            (
                make_gemini_result(
                    scope_status=ScopeStatus.UNCERTAIN,
                    observation_status=None,
                ),
                ProcessStatus.NEEDS_REVIEW,
            ),
            (
                make_gemini_result(
                    observation_status=(
                        ObservationStatus.INSUFFICIENT_IMAGE_QUALITY
                    ),
                ),
                ProcessStatus.NEEDS_REVIEW,
            ),
            (
                make_gemini_result(
                    observation_status=(
                        ObservationStatus.NO_VISIBLE_FINDINGS
                    ),
                ),
                ProcessStatus.SKIPPED,
            ),
        ]

        for gemini_data, expected_status in test_cases:

            with self.subTest(expected_status=expected_status):

                with patch(
                    "ai.ai_response.load_config",
                    return_value=self.config,
                ), patch(
                    "ai.ai_response.analyze_image",
                    return_value=gemini_data,
                ) as mock_gemini, patch(
                    "ai.ai_response.generate_recommendation"
                ) as mock_groq:

                    result = ai_response(
                        image_bytes=self.image_bytes,
                        mime_type=self.mime_type,
                        site_context=SiteContext.SCHOOL,
                    )

                    self.assertEqual(
                        result["status"],
                        expected_status,
                    )

                    self.assertIsNone(
                        result["recommendation_analysis"]
                    )

                    self.assertIsNone(
                        result["error"]
                    )

                    mock_gemini.assert_called_once()
                    mock_groq.assert_not_called()

    # --------------------------------------------------------
    # E. ALUR NORMAL
    # --------------------------------------------------------

    @patch("ai.ai_response.load_config")
    @patch("ai.ai_response.analyze_image")
    @patch("ai.ai_response.generate_recommendation")
    def test_successful_ai_response_flow(
        self,
        mock_groq,
        mock_gemini,
        mock_config,
    ):
        """
        Gemini dan Groq berhasil menghasilkan laporan lengkap.
        """

        mock_config.return_value = self.config
        mock_gemini.return_value = self.gemini_result
        mock_groq.return_value = self.recommendation

        result = ai_response(
            image_bytes=self.image_bytes,
            mime_type=self.mime_type,
            site_context="SCHOOL",
        )

        # Memastikan proses selesai.
        self.assertEqual(
            result["status"],
            ProcessStatus.COMPLETED,
        )

        # Memastikan hasil visual Gemini dipertahankan.
        self.assertEqual(
            result["visual_analysis"],
            self.gemini_result["visual_analysis"],
        )

        # Memastikan hasil rekomendasi Groq tersedia.
        self.assertEqual(
            result["recommendation_analysis"],
            self.recommendation,
        )

        self.assertIsNone(result["error"])

        # Memastikan setiap provider dipanggil satu kali.
        mock_gemini.assert_called_once()
        mock_groq.assert_called_once()

        # Memastikan konteks string diubah menjadi enum.
        self.assertEqual(
            mock_gemini.call_args.kwargs["site_context"],
            SiteContext.SCHOOL,
        )

        # Memastikan provider menerima konfigurasi yang sama.
        self.assertIs(
            mock_gemini.call_args.kwargs["config"],
            self.config,
        )

        self.assertIs(
            mock_groq.call_args.kwargs["config"],
            self.config,
        )

        # Memastikan Groq hanya menerima hasil visual,
        # bukan gambar mentah.
        self.assertEqual(
            mock_groq.call_args.kwargs["visual_analysis"],
            self.gemini_result["visual_analysis"],
        )

    # --------------------------------------------------------
    # F. PARTIAL FAILURE
    # --------------------------------------------------------

    @patch("ai.ai_response.load_config")
    @patch("ai.ai_response.analyze_image")
    @patch("ai.ai_response.generate_recommendation")
    def test_groq_failure_returns_partial(
        self,
        mock_groq,
        mock_gemini,
        mock_config,
    ):
        """
        Jika Groq gagal, hasil Gemini tidak boleh hilang.
        """

        mock_config.return_value = self.config
        mock_gemini.return_value = self.gemini_result

        mock_groq.side_effect = RuntimeError(
            "Groq request failed"
        )

        result = ai_response(
            image_bytes=self.image_bytes,
            mime_type=self.mime_type,
            site_context=SiteContext.SCHOOL,
        )

        # Proses harus menghasilkan PARTIAL.
        self.assertEqual(
            result["status"],
            ProcessStatus.PARTIAL,
        )

        # Hasil Gemini wajib tetap tersedia.
        self.assertEqual(
            result["visual_analysis"],
            self.gemini_result["visual_analysis"],
        )

        # Rekomendasi harus ditandai unavailable.
        self.assertEqual(
            result["recommendation_analysis"]["status"],
            RecommendationStatus.UNAVAILABLE,
        )

        self.assertEqual(
            result["error"]["code"],
            "GROQ_RECOMMENDATION_FAILED",
        )

        mock_gemini.assert_called_once()
        mock_groq.assert_called_once()


# ============================================================
# 4. DAY 6: PENGUJIAN AI FOLLOW-UP WRAPPER
# ============================================================

class TestAIFollowUp(unittest.TestCase):

    def setUp(self):
        """
        Menyiapkan laporan valid dan konfigurasi palsu.
        """

        self.config = make_config()
        self.report = make_ai_report()
        self.question = "Apa kondisi kerusakan yang ditemukan?"

    # Memastikan wrapper meneruskan laporan dan pertanyaan ke Groq.
    @patch("ai.ai_followup.load_config")
    @patch("ai.ai_followup.answer_followup")
    def test_followup_delegates_to_groq(
        self,
        mock_provider,
        mock_config,
    ):
        mock_config.return_value = self.config

        expected_result = make_followup_result()
        mock_provider.return_value = expected_result

        result = ai_followup(
            analysis_result=self.report,
            question=self.question,
        )

        self.assertEqual(
            result,
            expected_result,
        )

        mock_provider.assert_called_once_with(
            analysis_result=self.report,
            question=self.question,
            config=self.config,
        )

    # Laporan yang tidak lengkap harus ditolak.
    @patch("ai.ai_followup.load_config")
    @patch("ai.ai_followup.answer_followup")
    def test_invalid_analysis_returns_failed(
        self,
        mock_provider,
        mock_config,
    ):
        invalid_report = {
            "status": ProcessStatus.COMPLETED,
        }

        result = ai_followup(
            analysis_result=invalid_report,
            question=self.question,
        )

        self.assertEqual(
            result["status"],
            FollowUpStatus.FAILED,
        )

        self.assertEqual(
            result["error"]["code"],
            "INVALID_ANALYSIS_RESULT",
        )

        mock_config.assert_not_called()
        mock_provider.assert_not_called()

    # Kegagalan konfigurasi harus ditangani.
    @patch("ai.ai_followup.load_config")
    def test_followup_configuration_failure(
        self,
        mock_config,
    ):
        mock_config.side_effect = RuntimeError(
            "Configuration unavailable"
        )

        result = ai_followup(
            analysis_result=self.report,
            question=self.question,
        )

        self.assertEqual(
            result["status"],
            FollowUpStatus.FAILED,
        )

        self.assertEqual(
            result["error"]["code"],
            "CONFIGURATION_ERROR",
        )

    # Error provider tidak boleh menyebabkan exception keluar.
    @patch("ai.ai_followup.load_config")
    @patch("ai.ai_followup.answer_followup")
    def test_followup_provider_failure(
        self,
        mock_provider,
        mock_config,
    ):
        mock_config.return_value = self.config

        mock_provider.side_effect = RuntimeError(
            "Groq unavailable"
        )

        result = ai_followup(
            analysis_result=self.report,
            question=self.question,
        )

        self.assertEqual(
            result["status"],
            FollowUpStatus.FAILED,
        )

        self.assertEqual(
            result["error"]["code"],
            "FOLLOWUP_PROCESSING_FAILED",
        )


# ============================================================
# 5. MENJALANKAN PENGUJIAN
# ============================================================

if __name__ == "__main__":
    unittest.main(verbosity=2)