package entrypoints

import (
	"context"
	"testing"
)

func TestMockHandlerScenariosUseValidatedPipeline(t *testing.T) {
	tests := []struct {
		name           string
		wantStatus     PipelineStatus
		wantModel2     bool
	}{
		{name: MockScenarioAccept, wantStatus: PipelineCompleted, wantModel2: true},
		{name: MockScenarioReview, wantStatus: PipelineNeedsReview, wantModel2: true},
		{name: MockScenarioReject, wantStatus: PipelineRejected, wantModel2: true},
		{name: MockScenarioEarlyExit, wantStatus: PipelineEarlyExit, wantModel2: false},
	}

	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			service, err := NewMockHandler(test.name, nil)
			if err != nil {
				t.Fatal(err)
			}

			result, err := service.AnalyzePost(context.Background(), Model1Input{
				ImageBytes: []byte("sanitized-test-image"),
				MIMEType:   "image/jpeg",
			}, "Ada kerusakan jalan di depan rumah.")
			if err != nil {
				t.Fatalf("AnalyzePost() error = %v", err)
			}
			if result.Status != test.wantStatus {
				t.Fatalf("status = %q, want %q", result.Status, test.wantStatus)
			}
			if (result.Model2 != nil) != test.wantModel2 {
				t.Fatalf("Model2 present = %v, want %v", result.Model2 != nil, test.wantModel2)
			}
			if result.Model1.Decision == "" {
				t.Fatal("Model1 decision is empty")
			}
		})
	}
}

func TestNewMockHandlerRejectsUnknownScenario(t *testing.T) {
	if _, err := NewMockHandler("UNKNOWN", nil); err == nil {
		t.Fatal("expected unknown scenario to fail")
	}
}
