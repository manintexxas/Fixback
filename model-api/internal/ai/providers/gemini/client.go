package gemini

import (
	"bytes"
	"context"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strings"
	"time"

	"FB/model-api/internal/ai/config"
	"FB/model-api/internal/ai/domain"
	"FB/model-api/internal/ai/prompts"
	"FB/model-api/internal/ai/providers"
	"FB/model-api/internal/ai/schema"
	"FB/model-api/internal/ai/validation"
)

const defaultBaseURL = "https://generativelanguage.googleapis.com/v1beta"

type Client struct {
	config  config.ProviderConfig
	prompt  string
	schema  json.RawMessage
	http    *http.Client
	baseURL string
}

type request struct {
	SystemInstruction content          `json:"systemInstruction"`
	Contents          []content        `json:"contents"`
	GenerationConfig  generationConfig `json:"generationConfig"`
}
type content struct {
	Role  string `json:"role,omitempty"`
	Parts []part `json:"parts"`
}
type part struct {
	Text       string `json:"text,omitempty"`
	InlineData *blob  `json:"inlineData,omitempty"`
}
type blob struct {
	MIMEType string `json:"mimeType"`
	Data     string `json:"data"`
}
type generationConfig struct {
	ResponseMIMEType   string          `json:"responseMimeType"`
	ResponseJSONSchema json.RawMessage `json:"responseJsonSchema"`
	Temperature        float64         `json:"temperature"`
	MaxOutputTokens    int             `json:"maxOutputTokens"`
}
type response struct {
	Candidates []struct {
		Content struct {
			Parts []struct {
				Text string `json:"text"`
			} `json:"parts"`
		} `json:"content"`
		FinishReason string `json:"finishReason"`
	} `json:"candidates"`
	UsageMetadata struct {
		PromptTokenCount     int `json:"promptTokenCount"`
		CandidatesTokenCount int `json:"candidatesTokenCount"`
		TotalTokenCount      int `json:"totalTokenCount"`
	} `json:"usageMetadata"`
}

func New(cfg config.ProviderConfig, httpClient *http.Client, baseURL string) (*Client, error) {
	if cfg.Provider != "" && strings.ToLower(strings.TrimSpace(cfg.Provider)) != "gemini" {
		return nil, domain.NewAIError(domain.ErrorProviderConfig, "model1.init", false, fmt.Errorf("configured provider does not match gemini adapter"))
	}
	if strings.TrimSpace(cfg.APIKey) == "" || strings.TrimSpace(cfg.Model) == "" {
		return nil, domain.NewAIError(domain.ErrorProviderConfig, "model1.init", false, fmt.Errorf("model 1 provider configuration is incomplete"))
	}
	if cfg.Timeout <= 0 {
		return nil, domain.NewAIError(domain.ErrorProviderConfig, "model1.init", false, fmt.Errorf("model 1 timeout must be positive"))
	}
	if httpClient == nil {
		httpClient = &http.Client{Timeout: cfg.Timeout}
	}
	if strings.TrimSpace(baseURL) == "" {
		baseURL = defaultBaseURL
	}
	return &Client{config: cfg, prompt: prompts.Model1(), schema: schema.Model1(), http: httpClient, baseURL: strings.TrimRight(baseURL, "/")}, nil
}

func (c *Client) Describe(ctx context.Context, input domain.Model1Input) (providers.Model1Response, error) {
	if err := input.Validate(); err != nil {
		return providers.Model1Response{}, domain.NewAIError(domain.ErrorInvalidInput, "model1.validate_input", false, err)
	}
	ctx, cancel := context.WithTimeout(ctx, c.config.Timeout)
	defer cancel()

	payload := request{
		SystemInstruction: content{Parts: []part{{Text: c.prompt}}},
		Contents: []content{{Role: "user", Parts: []part{
			{Text: "Classify this image and follow the required JSON output contract."},
			{InlineData: &blob{MIMEType: input.MIMEType, Data: base64.StdEncoding.EncodeToString(input.ImageBytes)}},
		}}},
		GenerationConfig: generationConfig{
			ResponseMIMEType: "application/json", ResponseJSONSchema: c.schema,
			Temperature: 0.1, MaxOutputTokens: 2048,
		},
	}
	body, err := json.Marshal(payload)
	if err != nil {
		return providers.Model1Response{}, domain.NewAIError(domain.ErrorInternal, "model1.encode_request", false, err)
	}
	endpoint := c.baseURL + "/models/" + url.PathEscape(c.config.Model) + ":generateContent"
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, endpoint, bytes.NewReader(body))
	if err != nil {
		return providers.Model1Response{}, domain.NewAIError(domain.ErrorInternal, "model1.build_request", false, err)
	}
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("x-goog-api-key", c.config.APIKey)

	resp, err := c.http.Do(req)
	if err != nil {
		return providers.Model1Response{}, providersRequestError(err, ctx)
	}
	responseBody, err := readBody(resp)
	if err != nil {
		return providers.Model1Response{}, err
	}
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return providers.Model1Response{}, providersStatusError(resp, "model1.generate")
	}

	var decoded response
	if err := json.Unmarshal(responseBody, &decoded); err != nil {
		return providers.Model1Response{}, domain.NewAIError(domain.ErrorInvalidOutput, "model1.decode_provider_response", false, err)
	}
	if len(decoded.Candidates) == 0 {
		return providers.Model1Response{}, domain.NewAIError(domain.ErrorInvalidOutput, "model1.empty_candidate", false, fmt.Errorf("Gemini returned no candidates"))
	}
	if decoded.Candidates[0].FinishReason != "STOP" && decoded.Candidates[0].FinishReason != "" {
		return providers.Model1Response{}, domain.NewAIError(domain.ErrorInvalidOutput, "model1.incomplete_candidate", false, fmt.Errorf("Gemini candidate did not finish normally"))
	}
	var output strings.Builder
	for _, p := range decoded.Candidates[0].Content.Parts {
		output.WriteString(p.Text)
	}
	if strings.TrimSpace(output.String()) == "" {
		return providers.Model1Response{}, domain.NewAIError(domain.ErrorInvalidOutput, "model1.empty_output", false, fmt.Errorf("Gemini returned empty text"))
	}
	result, err := validation.DecodeModel1Strict([]byte(output.String()))
	if err != nil {
		return providers.Model1Response{}, domain.NewAIError(domain.ErrorInvalidOutput, "model1.validate_output", false, err)
	}
	return providers.Model1Response{
		Result: result,
		Usage: providers.Usage{InputTokens: decoded.UsageMetadata.PromptTokenCount, OutputTokens: decoded.UsageMetadata.CandidatesTokenCount, TotalTokens: decoded.UsageMetadata.TotalTokenCount},
	}, nil
}

func readBody(resp *http.Response) ([]byte, error) {
	defer resp.Body.Close()
	data, err := io.ReadAll(io.LimitReader(resp.Body, (2<<20)+1))
	if err != nil {
		return nil, domain.NewAIError(domain.ErrorProviderUnavailable, "model1.read_response", true, err)
	}
	if len(data) > 2<<20 {
		return nil, domain.NewAIError(domain.ErrorInvalidOutput, "model1.read_response", false, fmt.Errorf("provider response exceeds size limit"))
	}
	return data, nil
}

func providersRequestError(err error, ctx context.Context) error {
	if ctx.Err() == context.DeadlineExceeded {
		return domain.NewAIError(domain.ErrorProviderTimeout, "model1.generate", true, err)
	}
	if ctx.Err() == context.Canceled {
		return domain.NewAIError(domain.ErrorRequestCancelled, "model1.generate", false, err)
	}
	return domain.NewAIError(domain.ErrorProviderUnavailable, "model1.generate", true, err)
}

func providersStatusError(resp *http.Response, operation string) error {
	status := resp.StatusCode
	code := domain.ErrorProviderUnavailable
	retryable := false
	switch {
	case status == http.StatusUnauthorized || status == http.StatusForbidden:
		code = domain.ErrorProviderConfig
	case status == http.StatusTooManyRequests:
		code, retryable = domain.ErrorProviderRateLimit, true
	case status >= 500:
		code, retryable = domain.ErrorProviderUnavailable, true
	case status >= 400:
		code = domain.ErrorInvalidInput
	}
	return &domain.AIError{Code: code, Operation: operation, Retryable: retryable, HTTPStatus: status, RetryAfter: retryAfter(resp.Header.Get("Retry-After"))}
}

func retryAfter(value string) time.Duration {
	if seconds, err := time.ParseDuration(strings.TrimSpace(value) + "s"); err == nil && seconds >= 0 {
		return seconds
	}
	if when, err := http.ParseTime(value); err == nil {
		if delay := time.Until(when); delay > 0 {
			return delay
		}
	}
	return 0
}
