# ============================================================
# GEMINI RESULT SCHEMA
# ============================================================

# Schema untuk memastikan keluaran Gemini memiliki struktur
# yang konsisten ketika melakukan analisis gambar.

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
# RECOMMENDATION SCHEMA
# ============================================================

# Schema untuk keluaran model rekomendasi.
# Schema ini tidak terikat pada OpenAI maupun Groq.

RECOMMENDATION_SCHEMA = {
    "type": "object",
    "properties": {

        # Menandakan bahwa pembuatan rekomendasi berhasil.
        "status": {
            "type": "string",
            "enum": ["COMPLETED"]
        },

        # Penilaian tingkat urgensi berdasarkan temuan Gemini.
        "urgency": {
            "type": "object",
            "properties": {

                # Tingkat urgensi operasional.
                "level": {
                    "type": "string",
                    "enum": [
                        "LOW",
                        "MEDIUM",
                        "HIGH",
                        "UNDETERMINED"
                    ]
                },

                # Alasan pemilihan tingkat urgensi.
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
            "required": [
                "level",
                "reason",
                "basis_finding_ids"
            ],
            "additionalProperties": False
        },

        # Daftar tindakan pembenahan yang disarankan.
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

        # Pertanyaan tambahan untuk administrator.
        "suggested_questions": {
            "type": "array",
            "items": {
                "type": "string"
            }
        }
    },

    # Semua properti wajib tersedia dalam strict mode.
    "required": [
        "status",
        "urgency",
        "recommendations",
        "suggested_questions"
    ],

    "additionalProperties": False
}


# ============================================================
# FOLLOW-UP SCHEMA
# ============================================================

# Schema untuk menjawab pertanyaan berdasarkan hasil analisis
# yang sudah tersedia. Model tidak menerima gambar baru.

FOLLOWUP_SCHEMA = {
    "type": "object",
    "properties": {

        # Kategori hasil jawaban follow-up.
        "status": {
            "type": "string",
            "enum": [
                "ANSWERED",
                "OUT_OF_CONTEXT",
                "NEEDS_INFORMATION"
            ]
        },

        # Isi jawaban atau penjelasan mengapa pertanyaan
        # tidak dapat dijawab berdasarkan laporan.
        "answer": {
            "type": "string"
        },

        # ID temuan yang benar-benar menjadi dasar jawaban.
        # Kosong jika tidak ada temuan yang relevan.
        "basis_finding_ids": {
            "type": "array",
            "items": {
                "type": "string"
            }
        }
    },

    "required": [
        "status",
        "answer",
        "basis_finding_ids"
    ],

    "additionalProperties": False
}