package gemini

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

func TestDescribeSendsImageAndParsesStrictModel1Result(t *testing.T) {
	const output = `{"decision":"CONTINUE","civic_relevance":"RELEVANT","civic_domain":"ROAD_TRANSPORT","image_type":"PHOTOGRAPH","image_description":"A section of asphalt road shows an irregular pothole near the curb with cracked edges and loose debris around it.","reason_code":null}`
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost || !strings.Contains(r.URL.Path, ":generateContent") {
			t.Fatalf("unexpected Gemini request: %s %s", r.Method, r.URL.Path)
		}
		if r.Header.Get("x-goog-api-key") != "test-key" {
			t.Fatal("missing Gemini API key header")
		}
		var body map[string]any
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			t.Fatal(err)
		}
		contents := body["contents"].([]any)
		parts := contents[0].(map[string]any)["parts"].([]any)
		imagePart := parts[1].(map[string]any)["inlineData"].(map[string]any)
		if imagePart["mimeType"] != "image/jpeg" || imagePart["data"] != "aW1hZ2U=" {
			t.Fatalf("unexpected inline image payload: %#v", imagePart)
		}
		generation := body["generationConfig"].(map[string]any)
		if generation["responseMimeType"] != "application/json" || generation["responseJsonSchema"] == nil {
			t.Fatal("Gemini structured output schema is missing")
		}
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(map[string]any{
			"candidates": []any{map[string]any{
				"finishReason": "STOP",
				"content": map[string]any{"parts": []any{map[string]any{"text": output}}},
			}},
			"usageMetadata": map[string]any{"promptTokenCount": 100, "candidatesTokenCount": 40, "totalTokenCount": 140},
		})
	}))
	defer server.Close()

	client, err := New(config.ProviderConfig{Provider: "gemini", Model: "gemini-test", APIKey: "test-key", Timeout: time.Second}, server.Client(), server.URL)
	if err != nil {
		t.Fatal(err)
	}
	got, err := client.Describe(context.Background(), domain.Model1Input{ImageBytes: []byte("image"), MIMEType: "image/jpeg"})
	if err != nil {
		t.Fatal(err)
	}
	if got.Result.Decision != domain.DecisionContinue || got.Usage.TotalTokens != 140 {
		t.Fatalf("unexpected response: %#v", got)
	}
}

func TestDescribeRejectsEarlyExitContainingDescription(t *testing.T) {
	const output = `{"decision":"EARLY_EXIT","civic_relevance":"IRRELEVANT","civic_domain":"UNKNOWN","image_type":"PHOTOGRAPH","image_description":"This should be blank.","reason_code":"NON_CIVIC_CONTENT"}`
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_ = json.NewEncoder(w).Encode(map[string]any{"candidates": []any{map[string]any{
			"finishReason": "STOP", "content": map[string]any{"parts": []any{map[string]any{"text": output}}},
		}}})
	}))
	defer server.Close()
	client, err := New(config.ProviderConfig{Model: "test", APIKey: "test", Timeout: time.Second}, server.Client(), server.URL)
	if err != nil {
		t.Fatal(err)
	}
	_, err = client.Describe(context.Background(), domain.Model1Input{ImageBytes: []byte("x"), MIMEType: "image/jpeg"})
	if err == nil {
		t.Fatal("expected invalid EARLY_EXIT description to be rejected")
	}
}
