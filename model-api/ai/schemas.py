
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
