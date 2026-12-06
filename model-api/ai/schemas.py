
GEMINI_RESULT_SCHEMA = {
    "type": "object",
    "properties": {
        "scope_status": {
            "type": "string",
            "enum": [
                "IN_SCOPE",
                "OUT_OF_SCOPE",
                "UNCERTAIN"
            ]
        },

        "observation_status": {
            "type": ["string", "null"],
            "enum": [
                "FINDINGS_FOUND",
                "NO_VISIBLE_FINDINGS",
                "INSUFFICIENT_IMAGE_QUALITY",
                None
            ]
        },

        "visual_analysis": {
            "type": ["object", "null"],
            "properties": {
                "summary": {
                    "type": "string"
                },

                "findings": {
                    "type": "array",
                    "items": {
                        "type": "object",
                        "properties": {
                            "id": {
                                "type": "string"
                            },
                            "object": {
                                "type": "string"
                            },
                            "condition": {
                                "type": "string"
                            },
                            "description": {
                                "type": "string"
                            },
                            "dimensions": {
                                "type": ["string", "null"]
                            },
                            "evidence": {
                                "type": "array",
                                "items": {
                                    "type": "string"
                                }
                            },
                            "uncertainties": {
                                "type": "array",
                                "items": {
                                    "type": "string"
                                }
                            }
                        },
                        "required": [
                            "id",
                            "object",
                            "condition",
                            "description",
                            "dimensions",
                            "evidence",
                            "uncertainties"
                        ],
                        "additionalProperties": False
                    }
                },

                "limitations": {
                    "type": "array",
                    "items": {
                        "type": "string"
                    }
                }
            },
            "required": [
                "summary",
                "findings",
                "limitations"
            ],
            "additionalProperties": False
        }
    },

    "required": [
        "scope_status",
        "observation_status",
        "visual_analysis"
    ],

    "additionalProperties": False
}


# ============================================================
# OPENAI RECOMMENDATION SCHEMA
# ============================================================

# Schema ini menentukan bentuk JSON yang harus dihasilkan GPT.
# Berbeda dari Gemini schema, schema ini khusus untuk rekomendasi.

OPENAI_RECOMMENDATION_SCHEMA = {
    "type": "object",
    "properties": {

        # Status bahwa proses pembuatan rekomendasi berhasil.
        # Jika GPT gagal, Python yang akan menangani status UNAVAILABLE.
        "status": {
            "type": "string",
            "enum": ["COMPLETED"]
        },

        # Penilaian urgensi operasional berdasarkan temuan Gemini.
        "urgency": {
            "type": "object",
            "properties": {

                # Tingkat urgensi yang diperbolehkan.
                "level": {
                    "type": "string",
                    "enum": [
                        "LOW",
                        "MEDIUM",
                        "HIGH",
                        "UNDETERMINED"
                    ]
                },

                # Alasan mengapa tingkat urgensi tersebut dipilih.
                "reason": {
                    "type": "string"
                },

                # ID temuan Gemini yang menjadi dasar penilaian.
                "basis_finding_ids": {
                    "type": "array",
                    "items": {
                        "type": "string"
                    }
                }
            },

            # Semua field wajib tersedia dalam structured output.
            "required": [
                "level",
                "reason",
                "basis_finding_ids"
            ],

            # Mencegah GPT menambahkan field yang tidak dikenal.
            "additionalProperties": False
        },

        # Daftar tindakan pembenahan yang disarankan GPT.
        "recommendations": {
            "type": "array",
            "items": {
                "type": "object",
                "properties": {

                    # Tindakan yang disarankan.
                    "action": {
                        "type": "string"
                    },

                    # Alasan tindakan tersebut disarankan.
                    "reason": {
                        "type": "string"
                    },

                    # Referensi ke temuan Gemini yang relevan.
                    "basis_finding_ids": {
                        "type": "array",
                        "items": {
                            "type": "string"
                        }
                    }
                },

                "required": [
                    "action",
                    "reason",
                    "basis_finding_ids"
                ],

                "additionalProperties": False
            }
        },

        # Pertanyaan yang dapat digunakan administrator
        # untuk memperoleh informasi tambahan.
        "suggested_questions": {
            "type": "array",
            "items": {
                "type": "string"
            }
        }
    },

    # OpenAI Structured Outputs mengharuskan seluruh properti
    # dinyatakan sebagai required ketika menggunakan strict mode.
    "required": [
        "status",
        "urgency",
        "recommendations",
        "suggested_questions"
    ],

    "additionalProperties": False
}
