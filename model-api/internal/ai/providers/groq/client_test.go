package groq

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"FB/model-api/internal/ai/config"
	"FB/model-api/internal/ai/domain"
)

func validOutput() string {
	return `{"decision":"ACCEPT","user_post_relevance":"RELEVANT","description_consistency":"CONSISTENT","civic_category":"ROAD_DAMAGE","primary_object":{"object_class":"ROAD","object_type":"POTHOLE","event_type":"DAMAGE","object_condition":"DAMAGED","material":"ASPHALT"},"visual_characteristics":{"visual_features":["IRREGULAR_BOUNDARY","CRACKED_EDGE"],"distinctive_features":["uneven edge near curb"]},"visual_context":{"visual_reference_objects":["ROAD_CURB"],"visual_relationships":[{"subject":"POTHOLE","relation":"ADJACENT_TO","reference":"ROAD_CURB"}],"scene_context":"URBAN_ROAD"},"content":{"title":"Kerusakan permukaan jalan","description":"Permukaan aspal memperlihatkan lubang dengan tepi tidak beraturan di dekat trotoar.","titleDisplay":"Lubang pada permukaan jalan","descDisplay":"Permukaan jalan berlubang dengan tepi aspal yang retak di dekat trotoar."},"limitations":[]}`
}

func TestAnalyzeSendsDescriptionAndUserPostTextWithoutImageAndParsesOutput(t *testing.T) {
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost || r.URL.Path != "/chat/completions" {
			t.Fatalf("unexpected endpoint: %s %s", r.Method, r.URL.Path)
		}
		if r.Header.Get("Authorization") != "Bearer test-key" {
			t.Fatal("missing Groq authorization")
		}
		var body map[string]any
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			t.Fatal(err)
		}
		messages := body["messages"].([]any)
		user := messages[1].(map[string]any)["content"].(string)
		if strings.Contains(user, "image_bytes") || strings.Contains(user, "image_url") ||
			!strings.Contains(user, "detailed road description") ||
			!strings.Contains(user, "A pothole near the bus stop") {
			t.Fatalf("Model 2 user content must contain text description and post text only: %s", user)
		}
		format := body["response_format"].(map[string]any)
		if format["type"] != "json_schema" || format["json_schema"].(map[string]any)["strict"] != true {
			t.Fatal("Groq strict JSON schema mode is required")
		}
		_ = json.NewEncoder(w).Encode(map[string]any{
			"choices": []any{map[string]any{"finish_reason": "stop", "message": map[string]any{"content": validOutput(), "refusal": ""}}},
			"usage": map[string]any{"prompt_tokens": 50, "completion_tokens": 80, "total_tokens": 130},
		})
	}))
	defer server.Close()
	client, err := New(config.ProviderConfig{Provider: "groq", Model: "openai/gpt-oss-20b", APIKey: "test-key", Timeout: time.Second}, server.Client(), server.URL)
	if err != nil {
		t.Fatal(err)
	}
	got, err := client.Analyze(context.Background(), domain.Model2Input{ImageDescription: "A detailed road description with a visible pothole and cracked asphalt edge.", UserPostText: "A pothole near the bus stop", OutputLocale: "id-ID"})
	if err != nil {
		t.Fatal(err)
	}
	if got.Result.Decision != "ACCEPT" || got.Result.Content.TitleDisplay != "Lubang pada permukaan jalan" || got.Result.Content.DescDisplay == "" || got.Usage.TotalTokens != 130 {
		t.Fatalf("unexpected response: %#v", got)
	}
}

func TestAnalyzeClassifiesRateLimitAndRetryAfter(t *testing.T) {
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Retry-After", "3")
		w.WriteHeader(http.StatusTooManyRequests)
	}))
	defer server.Close()
	client, err := New(config.ProviderConfig{Model: "model", APIKey: "key", Timeout: time.Second}, server.Client(), server.URL)
	if err != nil {
		t.Fatal(err)
	}
	_, err = client.Analyze(context.Background(), domain.Model2Input{ImageDescription: "description", OutputLocale: "id-ID"})
	aiErr, ok := err.(*domain.AIError)
	if !ok || aiErr.Code != domain.ErrorProviderRateLimit || !aiErr.Retryable || aiErr.RetryAfter != 3*time.Second {
		t.Fatalf("unexpected rate limit error: %#v", err)
	}
}

func TestAnalyzeRejectsDescriptionOverLimitBeforeRequest(t *testing.T) {
	client, err := New(config.ProviderConfig{Model: "model", APIKey: "key", Timeout: time.Second}, http.DefaultClient, "http://127.0.0.1:1")
	if err != nil {
		t.Fatal(err)
	}
	_, err = client.Analyze(context.Background(), domain.Model2Input{ImageDescription: strings.Repeat("x", 501), OutputLocale: "id-ID"})
	if err == nil {
		t.Fatal("expected overlong description to be rejected")
	}
}
