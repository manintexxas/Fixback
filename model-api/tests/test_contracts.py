import json
import unittest

from ai.contracts import (
    AIResponse,
    ProcessStatus,
    ScopeStatus,
    ObservationStatus,
    RecommendationStatus,
    UrgencyLevel,
)


class TestAIContracts(unittest.TestCase):

    def test_ai_response_json_serialization(self):
        response: AIResponse = {
            "status": ProcessStatus.COMPLETED,
            "scope_status": ScopeStatus.IN_SCOPE,
            "observation_status": ObservationStatus.FINDINGS_FOUND,

            "visual_analysis": {
                "summary": "Ditemukan retakan pada dinding.",
                "findings": [
                    {
                        "id": "F01",
                        "object": "Dinding",
                        "condition": "Retakan pada permukaan",
                        "description": "Terlihat garis retakan pada dinding.",
                        "dimensions": None,
                        "evidence": ["Garis retakan terlihat."],
                        "uncertainties": ["Kedalaman tidak diketahui."]
                    }
                ],
                "limitations": []
            },

            "recommendation_analysis": {
                "status": RecommendationStatus.COMPLETED,
                "urgency": {
                    "level": UrgencyLevel.UNDETERMINED,
                    "reason": "Bukti belum cukup.",
                    "basis_finding_ids": ["F01"]
                },
                "recommendations": [
                    {
                        "action": "Lakukan pemeriksaan langsung.",
                        "reason": "Kondisi lebih lanjut belum diketahui.",
                        "basis_finding_ids": ["F01"]
                    }
                ],
                "suggested_questions": [
                    "Apakah retakan bertambah panjang?"
                ]
            },

            "error": None
        }

        json_result = json.dumps(response)
        decoded = json.loads(json_result)

        self.assertEqual(
            decoded["status"],
            "COMPLETED"
        )

        self.assertEqual(
            decoded["visual_analysis"]["findings"][0]["id"],
            "F01"
        )


if __name__ == "__main__":
    unittest.main()