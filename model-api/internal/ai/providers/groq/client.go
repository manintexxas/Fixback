package groq

import (
	"bytes"
	"context"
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

const defaultBaseURL = "https://api.groq.com/openai/v1"

type Client struct {
	config  config.ProviderConfig
	prompt  string
	schema  json.RawMessage
	http    *http.Client
	baseURL string
}

type request struct {
	Model          string         `json:"model"`
	Messages       []message      `json:"messages"`
	ResponseFormat responseFormat `json:"response_format"`
	Temperature    float64        `json:"temperature"`
}
type message struct {
	Role    string `json:"role"`
	Content string `json:"content"`
}
type responseFormat struct {
	Type       string         `json:"type"`
	JSONSchema responseSchema `json:"json_schema"`
}
type responseSchema struct {
	Name   string          `json:"name"`
	Strict bool            `json:"strict"`
	Schema json.RawMessage `json:"schema"`
}
type response struct {
	Choices []struct {
		FinishReason string `json:"finish_reason"`
		Message      struct {
			Content any    `json:"content"`
			Refusal string `json:"refusal"`
		} `json:"message"`
	} `json:"choices"`
	Usage struct {
		PromptTokens     int `json:"prompt_tokens"`
		CompletionTokens int `json:"completion_tokens"`
		TotalTokens      int `json:"total_tokens"`
	} `json:"usage"`
}

func New(cfg config.ProviderConfig, httpClient *http.Client, baseURL string) (*Client, error) {
	if cfg.Provider != "" && strings.ToLower(strings.TrimSpace(cfg.Provider)) != "groq" {
		return nil, domain.NewAIError(domain.ErrorProviderConfig, "model2.init", false, fmt.Errorf("configured provider does not match groq adapter"))
	}
	if strings.TrimSpace(cfg.APIKey) == "" || strings.TrimSpace(cfg.Model) == "" {
		return nil, domain.NewAIError(domain.ErrorProviderConfig, "model2.init", false, fmt.Errorf("model 2 provider configuration is incomplete"))
	}
	if cfg.Timeout <= 0 {
		return nil, domain.NewAIError(domain.ErrorProviderConfig, "model2.init", false, fmt.Errorf("model 2 timeout must be positive"))
	}
	if httpClient == nil {
		httpClient = &http.Client{Timeout: cfg.Timeout}
	}
	if strings.TrimSpace(baseURL) == "" {
		baseURL = defaultBaseURL
	}
	return &Client{config: cfg, prompt: prompts.Model2(), schema: schema.Model2(), http: httpClient, baseURL: strings.TrimRight(baseURL, "/")}, nil
}

func (c *Client) Analyze(ctx context.Context, input domain.Model2Input) (providers.Model2Response, error) {
	if err := input.Validate(); err != nil {
		return providers.Model2Response{}, domain.NewAIError(domain.ErrorInvalidInput, "model2.validate_input", false, err)
	}
	ctx, cancel := context.WithTimeout(ctx, c.config.Timeout)
	defer cancel()

	inputJSON, err := json.Marshal(input)
	if err != nil {
		return providers.Model2Response{}, domain.NewAIError(domain.ErrorInternal, "model2.encode_input", false, err)
	}
	payload := request{
		Model: c.config.Model,
		Messages: []message{
			{Role: "system", Content: c.prompt},
			{Role: "user", Content: string(inputJSON)},
		},
		ResponseFormat: responseFormat{
			Type: "json_schema",
			JSONSchema: responseSchema{Name: "fixback_model2_output", Strict: true, Schema: c.schema},
		},
		Temperature: 0,
	}
	body, err := json.Marshal(payload)
	if err != nil {
		return providers.Model2Response{}, domain.NewAIError(domain.ErrorInternal, "model2.encode_request", false, err)
	}
	endpoint := c.baseURL + "/chat/completions"
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, endpoint, bytes.NewReader(body))
	if err != nil {
		return providers.Model2Response{}, domain.NewAIError(domain.ErrorInternal, "model2.build_request", false, err)
	}
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Authorization", "Bearer "+c.config.APIKey)

	resp, err := c.http.Do(req)
	if err != nil {
		return providers.Model2Response{}, requestError(err, ctx)
	}
	responseBody, err := readResponse(resp)
	if err != nil {
		return providers.Model2Response{}, err
	}
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return providers.Model2Response{}, statusError(resp)
	}

	var decoded response
	if err := json.Unmarshal(responseBody, &decoded); err != nil {
		return providers.Model2Response{}, domain.NewAIError(domain.ErrorInvalidOutput, "model2.decode_provider_response", false, err)
	}
	if len(decoded.Choices) == 0 {
		return providers.Model2Response{}, domain.NewAIError(domain.ErrorInvalidOutput, "model2.empty_choice", false, fmt.Errorf("Groq returned no choices"))
	}
	choice := decoded.Choices[0]
	if choice.FinishReason == "length" {
		return providers.Model2Response{}, domain.NewAIError(domain.ErrorInvalidOutput, "model2.truncated_output", false, fmt.Errorf("Groq response reached output token limit"))
	}
	if choice.Message.Refusal != "" {
		return providers.Model2Response{}, domain.NewAIError(domain.ErrorInvalidOutput, "model2.refusal", false, fmt.Errorf("Groq refused the request"))
	}
	output, ok := choice.Message.Content.(string)
	if !ok || strings.TrimSpace(output) == "" {
		return providers.Model2Response{}, domain.NewAIError(domain.ErrorInvalidOutput, "model2.empty_output", false, fmt.Errorf("Groq returned an empty or non-text message"))
	}
	result, err := validation.DecodeModel2Strict([]byte(output))
	if err != nil {
		return providers.Model2Response{}, domain.NewAIError(domain.ErrorInvalidOutput, "model2.validate_output", false, err)
	}
	return providers.Model2Response{
		Result: result,
		Usage: providers.Usage{InputTokens: decoded.Usage.PromptTokens, OutputTokens: decoded.Usage.CompletionTokens, TotalTokens: decoded.Usage.TotalTokens},
	}, nil
}

func readResponse(resp *http.Response) ([]byte, error) {
	defer resp.Body.Close()
	data, err := io.ReadAll(io.LimitReader(resp.Body, (2<<20)+1))
	if err != nil {
		return nil, domain.NewAIError(domain.ErrorProviderUnavailable, "model2.read_response", true, err)
	}
	if len(data) > 2<<20 {
		return nil, domain.NewAIError(domain.ErrorInvalidOutput, "model2.read_response", false, fmt.Errorf("provider response exceeds size limit"))
	}
	return data, nil
}

func requestError(err error, ctx context.Context) error {
	if ctx.Err() == context.DeadlineExceeded {
		return domain.NewAIError(domain.ErrorProviderTimeout, "model2.generate", true, err)
	}
	if ctx.Err() == context.Canceled {
		return domain.NewAIError(domain.ErrorRequestCancelled, "model2.generate", false, err)
	}
	return domain.NewAIError(domain.ErrorProviderUnavailable, "model2.generate", true, err)
}

func statusError(resp *http.Response) error {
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
	return &domain.AIError{Code: code, Operation: "model2.generate", Retryable: retryable, HTTPStatus: status, RetryAfter: parseRetryAfter(resp.Header.Get("Retry-After"))}
}

func parseRetryAfter(value string) time.Duration {
	value = strings.TrimSpace(value)
	if seconds, err := time.ParseDuration(value + "s"); err == nil && value != "" && seconds >= 0 {
		return seconds
	}
	if retryAt, err := http.ParseTime(value); err == nil {
		if delay := time.Until(retryAt); delay > 0 {
			return delay
		}
	}
	return 0
}

// Endpoint returns the normalized provider endpoint and never includes the API key.
func (c *Client) Endpoint() string {
	parsed, err := url.Parse(c.baseURL + "/chat/completions")
	if err != nil {
		return ""
	}
	return parsed.String()
}
