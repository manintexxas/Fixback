# FIXBACK Model API

Go implementation of the FIXBACK AI Handler. The repository root `go.mod` (`module FB`) owns this package; do not add a nested `go.mod` under `model-api`.

## AI flow

```text
Secure Image eligibility
        |
        v
Model 1 (Gemini): image -> civic relevance + image type + objective description
        |
        +-- EARLY_EXIT -> return state; description is exactly ""; stop
        |
        +-- CONTINUE (RELEVANT + PHOTOGRAPH + sufficient visible evidence)
                     |
                     v
Model 2 (Groq): Model 1 description only -> structured FIXBACK output
                     |
                     v
             backend validation
```

**Model 2 never receives image bytes, an image URL, or image metadata.** It classifies and structures only the text produced by Model 1. Therefore `description_consistency` means consistency between Model 2's structured interpretation and the supplied Model 1 text. It is not an independent visual verification of the original image.

## Image relevance and prompt-injection guardrails

- Model 1 performs the AI image relevance/type check. It can return `RELEVANT` when the visible evidence reasonably supports a civic subject; it does not require 100% certainty about cause, severity, or exact damage subtype.
- `UNCERTAIN` is reserved for cases where civic relevance itself cannot reasonably be determined. It always causes `EARLY_EXIT`.
- `CONTINUE` requires a relevant photograph with enough visible information for an objective description. Every `EARLY_EXIT` has `image_description: ""`.
- Both system prompts treat image text and Model 1 descriptions as untrusted data. Instructions embedded in an image or description cannot change the role, task, output schema, or request access to hidden prompts or credentials.
- Provider requests do not configure model tools. Model 2 receives only the Model 1 description and output locale.
- Gemini/Groq constrained JSON output, strict decoding, unknown-field rejection, enum checks, required-field checks and backend limits provide additional enforcement after generation.

These controls reduce prompt-injection and output-shape risk; they are not a mathematical guarantee that a model can never be manipulated. There is no separate prompt-injection detection model or independent image-moderation classifier in this implementation.

## Model 1 description gate

- `CONTINUE` is valid only for `RELEVANT` content classified as `PHOTOGRAPH` with enough visible information for an objective description.
- For `CONTINUE`, Model 1 writes the most detailed useful description possible within 500 characters. It should include the visible subject, condition, shape/texture/colour where useful, visible defects, frame position, reference objects and spatial relationships. It must not infer cause, measurements, location, time or hidden conditions.
- Every `EARLY_EXIT` has `image_description: ""` and a non-empty `reason_code`.
- `IRRELEVANT` uses `civic_domain: "UNKNOWN"`; `UNCERTAIN` always exits.
- A civic meme, screenshot, poster, illustration, document or collage can be topically relevant but is not an eligible observation photograph, so it exits with an empty description.

## Model 2 content fields

Model 2 returns the canonical report text and separate UI-ready text under `content`:

- `title` and `description`: canonical, factual report text.
- `titleDisplay` and `descDisplay`: user-facing text intended for direct display in FIXBACK. They must preserve the same evidence and meaning, use the requested locale, and remain neutral.
- `titleDisplay` is limited to 100 characters; `descDisplay` is limited to 500 characters. Backend validation enforces both fields as required.

## Public Go entry points

Backend packages import `FB/model-api/entrypoints`. This is a Go package interface, not a new HTTP server.

### Model 1 only

```go
service, err := entrypoints.NewModel1FromEnv(nil)
if err != nil {
    return err
}

result, err := service.DescribeImage(ctx, entrypoints.Model1Input{
    ImageBytes: approvedImageBytes,
    MIMEType:   "image/jpeg",
})
```

### Model 2 only

```go
service, err := entrypoints.NewModel2FromEnv(nil)
if err != nil {
    return err
}

result, err := service.AnalyzeDescription(ctx, entrypoints.Model2Input{
    ImageDescription: model1Description,
    OutputLocale:     "id-ID",
})
```

The Model 2 input type contains only the text description and output locale. It has no image field.

### Full pipeline

```go
service, err := entrypoints.NewHandlerFromEnv(nil)
if err != nil {
    return err
}

result, err := service.AnalyzeImage(ctx, entrypoints.Model1Input{
    ImageBytes: approvedImageBytes,
    MIMEType:   "image/jpeg",
})
if err != nil {
    // Model 1 or Model 2 failed. Do not treat this request as completed.
    return err
}

switch result.Status {
case entrypoints.PipelineEarlyExit:
    // Inspect result.Model1.CivicRelevance and ReasonCode.
    // Model1.ImageDescription is exactly empty; Model 2 was not called.
case entrypoints.PipelineCompleted:
    // Model 1 and Model 2 both passed validation; inspect result.Model2.
}
```

`AnalyzeImage` returns a normal `EARLY_EXIT` result when Model 1 decides to stop. If Model 2 fails after Model 1 continues, the method returns an error and an empty pipeline result. Model 1 output is not promoted to a completed report.

## Configuration

`entrypoints.New*FromEnv` reads process environment variables. It does not load `.env` files itself; the process launcher must export the variables before starting Go.

| Variable | Default / rule | Purpose |
|---|---|---|
| `MODEL1_PROVIDER` | `gemini` | Model 1 adapter |
| `MODEL1_API_KEY` | required for Model 1 | Gemini credential |
| `MODEL1_MODEL` | `gemini-3.8-flash` | Gemini model ID |
| `MODEL1_TIMEOUT_SECONDS` | `90` | Model 1 request timeout |
| `MODEL2_PROVIDER` | `groq` | Model 2 adapter |
| `MODEL2_API_KEY` | required for Model 2 | Groq credential |
| `MODEL2_MODEL` | `openai/gpt-oss-20b` | Groq model ID |
| `MODEL2_TIMEOUT_SECONDS` | `30` | Model 2 request timeout |
| `AI_HANDLER_TIMEOUT_SECONDS` | `120` | Total request budget |
| `AI_MAX_RETRIES` | `1`, allowed `0..1` | Controlled retry ceiling |
| `AI_OUTPUT_LOCALE` | `id-ID` | Locale used by Model 2 report content |

Legacy `GEMINI_API_KEY`, `GEMINI_MODEL`, `GEMINI_TIMEOUT_SECONDS`, and corresponding `GROQ_*` variables remain accepted during migration. See `.env.example` for a template. Never commit real credentials.

Model 1 and Model 2 can be configured independently: `NewModel1FromEnv` does not require the Groq key, and `NewModel2FromEnv` does not require the Gemini key. `NewHandlerFromEnv` requires both.

## Provider and validation behavior

- Gemini uses `models.generateContent`, image `inlineData`, `systemInstruction`, and JSON response schema.
- Groq uses Chat Completions with `response_format: json_schema` and `strict: true`. The configured default model is `openai/gpt-oss-20b`.
- Provider adapters use `net/http`; no new Go SDK dependency is required.
- Provider adapters enforce bounded response reads, context cancellation, per-model timeout, typed provider errors, HTTP status classification and `Retry-After` parsing.
- The application layer performs at most one retry for retryable errors and respects the overall handler deadline.
- Provider JSON is parsed with unknown-field rejection, then checked again by backend validators for enums, required fields, cross-field rules, array bounds and duplicates.
- The provider schema used for constrained decoding is intentionally a portable subset. Backend validators remain authoritative for cross-field and length rules.
- API keys are excluded from JSON serialization. Provider response bodies are not included in user-facing error strings.

## Observability

Pass an `entrypoints.Observer` to a constructor to receive per-model and total-handler events. Events contain correlation ID, stage, model ID, prompt version, latency, token usage, outcome, safe error code and decision. They do not contain image bytes, image description, GPS, EXIF or provider response bodies.

Prompt versions currently embedded in the Go binary are `model1-v1.1.0` and `model2-v1.1.0`.

## Tests

Run from the repository root:

```sh
go test ./model-api/...
go test -race ./model-api/...
go vet ./model-api/...
```

Provider tests use `httptest` and do not require real API keys. They verify payload shape, Model 1 image transmission, Model 2 text-only input, structured-output configuration, output validation and rate-limit handling. They do not prove live-provider credentials, account entitlements, model availability for a particular key, or live generation quality.

## Migration note

The original Python source and tests remain in the repository as audit references. They have not been deleted. Once the Go migration and user audit are complete, the remaining Python files can be removed in a separate, explicit cleanup commit.
