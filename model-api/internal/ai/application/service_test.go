package application

import (
	"context"
	"errors"
	"strings"
	"testing"
	"time"

	"FB/model-api/internal/ai/config"
	"FB/model-api/internal/ai/domain"
	"FB/model-api/internal/ai/providers"
)

type fakeModel1 struct {
	response providers.Model1Response
	err      error
	calls    int
}
func (f *fakeModel1) Describe(_ context.Context, _ domain.Model1Input) (providers.Model1Response, error) {
	f.calls++
	return f.response, f.err
}

type fakeModel2 struct {
	response providers.Model2Response
	err      error
	calls    int
	last     domain.Model2Input
}
func (f *fakeModel2) Analyze(_ context.Context, input domain.Model2Input) (providers.Model2Response, error) {
	f.calls++
	f.last = input
	return f.response, f.err
}

type fakeObserver struct{ events []Event }
func (f *fakeObserver) Observe(_ context.Context, event Event) { f.events = append(f.events, event) }

func testConfig() config.Config {
	return config.Config{
		Model1: config.ProviderConfig{Provider: "gemini", Model: "gemini-test"},
		Model2: config.ProviderConfig{Provider: "groq", Model: "groq-test"},
		RequestTimeout: time.Second, MaxRetries: 0, OutputLocale: "id-ID",
	}
}

func earlyExitModel1() providers.Model1Response {
	reason := "NON_CIVIC_CONTENT"
	return providers.Model1Response{Result: domain.Model1Result{
		Decision: domain.DecisionEarlyExit, CivicRelevance: domain.CivicRelevanceIrrelevant,
		CivicDomain: "UNKNOWN", ImageType: "PHOTOGRAPH", ImageDescription: "", ReasonCode: &reason,
	}}
}

func continueModel1() providers.Model1Response {
	return providers.Model1Response{Result: domain.Model1Result{
		Decision: domain.DecisionContinue, CivicRelevance: domain.CivicRelevanceRelevant,
		CivicDomain: "ROAD_TRANSPORT", ImageType: "PHOTOGRAPH",
		ImageDescription: "A road surface shows a pothole with cracked asphalt edges near the curb.",
	}}
}

func validModel2Response() providers.Model2Response {
	return providers.Model2Response{Result: domain.Model2Result{
		Decision: "ACCEPT", UserPostRelevance: "NOT_PROVIDED", DescriptionConsistency: "CONSISTENT", CivicCategory: "ROAD_DAMAGE",
		PrimaryObject: domain.PrimaryObject{ObjectClass: "ROAD", ObjectType: "POTHOLE", EventType: "DAMAGE", ObjectCondition: "DAMAGED", Material: "ASPHALT"},
		VisualCharacteristics: domain.VisualCharacteristics{VisualFeatures: []string{"CRACKED_EDGE"}, DistinctiveFeatures: []string{"uneven edge"}},
		VisualContext: domain.VisualContext{VisualReferenceObjects: []string{"ROAD_CURB"}, VisualRelationships: []domain.VisualRelationship{}, SceneContext: "URBAN_ROAD"},
		Content: domain.ReportContent{
			Title: "Kerusakan jalan",
			Description: "Aspal jalan menunjukkan lubang dengan tepi retak.",
			TitleDisplay: "Lubang pada permukaan jalan",
			DescDisplay: "Permukaan jalan berlubang dengan tepi aspal yang retak.",
		},
		Limitations: []string{},
	}}
}

func TestAnalyzeImageEarlyExitSkipsModel2(t *testing.T) {
	m1, m2 := &fakeModel1{response: earlyExitModel1()}, &fakeModel2{}
	observer := &fakeObserver{}
	service, err := New(testConfig(), m1, m2, observer)
	if err != nil { t.Fatal(err) }
	result, err := service.AnalyzeImage(context.Background(), domain.Model1Input{ImageBytes: []byte("img"), MIMEType: "image/jpeg"})
	if err != nil { t.Fatal(err) }
	if result.Status != PipelineEarlyExit || result.Model1.ImageDescription != "" || result.Model2 != nil {
		t.Fatalf("unexpected early exit result: %#v", result)
	}
	if m2.calls != 0 { t.Fatalf("Model 2 should not be called, got %d calls", m2.calls) }
}

func TestAnalyzeImagePassesOnlyModel1DescriptionToModel2(t *testing.T) {
	m1, m2 := &fakeModel1{response: continueModel1()}, &fakeModel2{response: validModel2Response()}
	service, err := New(testConfig(), m1, m2, nil)
	if err != nil { t.Fatal(err) }
	result, err := service.AnalyzeImage(context.Background(), domain.Model1Input{ImageBytes: []byte("raw-image"), MIMEType: "image/jpeg"})
	if err != nil { t.Fatal(err) }
	if result.Status != PipelineCompleted || result.Model2 == nil || m2.calls != 1 { t.Fatalf("unexpected pipeline: %#v", result) }
	if m2.last.ImageDescription != continueModel1().Result.ImageDescription || m2.last.UserPostText != "" || m2.last.OutputLocale != "id-ID" { t.Fatalf("unexpected Model 2 input: %#v", m2.last) }
	if strings.Contains(m2.last.ImageDescription, "raw-image") { t.Fatal("raw image leaked into Model 2 input") }
}

func TestAnalyzePostPassesUserTextAndRoutesModel2Decision(t *testing.T) {
	for _, test := range []struct {
		name     string
		decision string
		status   PipelineStatus
	}{
		{name: "accept", decision: "ACCEPT", status: PipelineCompleted},
		{name: "review", decision: "REVIEW", status: PipelineNeedsReview},
		{name: "reject", decision: "REJECT", status: PipelineRejected},
	} {
		t.Run(test.name, func(t *testing.T) {
			response := validModel2Response()
			response.Result.Decision = test.decision
			response.Result.UserPostRelevance = "RELEVANT"
			m1 := &fakeModel1{response: continueModel1()}
			m2 := &fakeModel2{response: response}
			service, err := New(testConfig(), m1, m2, nil)
			if err != nil { t.Fatal(err) }

			result, err := service.AnalyzePost(
				context.Background(),
				domain.Model1Input{ImageBytes: []byte("img"), MIMEType: "image/jpeg"},
				"Permukaan jalan berlubang di dekat halte.",
			)
			if err != nil { t.Fatal(err) }
			if result.Status != test.status {
				t.Fatalf("pipeline status = %q, want %q", result.Status, test.status)
			}
			if m2.calls != 1 || m2.last.UserPostText != "Permukaan jalan berlubang di dekat halte." {
				t.Fatalf("Model 2 did not receive the user post text: %#v", m2)
			}
			if result.Model2 == nil || result.Model2.Decision != test.decision {
				t.Fatalf("Model 2 verdict was not retained: %#v", result.Model2)
			}
		})
	}
}

func TestAnalyzeImageDoesNotReturnModel1AsCompletedResultWhenModel2Fails(t *testing.T) {
	m1 := &fakeModel1{response: continueModel1()}
	m2 := &fakeModel2{err: domain.NewAIError(domain.ErrorProviderUnavailable, "model2.generate", false, errors.New("offline"))}
	service, err := New(testConfig(), m1, m2, nil)
	if err != nil { t.Fatal(err) }
	result, err := service.AnalyzeImage(context.Background(), domain.Model1Input{ImageBytes: []byte("img"), MIMEType: "image/jpeg"})
	if err == nil { t.Fatal("expected Model 2 failure") }
	if result.Status != "" || result.Model1.ImageDescription != "" || result.Model2 != nil {
		t.Fatalf("partial Model 1 result must not escape as pipeline output: %#v", result)
	}
}

func TestIndependentEntryPoints(t *testing.T) {
	m1, m2 := &fakeModel1{response: continueModel1()}, &fakeModel2{response: validModel2Response()}
	service, err := New(testConfig(), m1, m2, nil)
	if err != nil { t.Fatal(err) }
	if _, err := service.DescribeImage(context.Background(), domain.Model1Input{ImageBytes: []byte("img"), MIMEType: "image/jpeg"}); err != nil { t.Fatal(err) }
	if _, err := service.AnalyzeDescription(context.Background(), domain.Model2Input{ImageDescription: "A detailed road description.", OutputLocale: "id-ID"}); err != nil { t.Fatal(err) }
	if m1.calls != 1 || m2.calls != 1 { t.Fatalf("unexpected call counts: model1=%d model2=%d", m1.calls, m2.calls) }
}

func TestRetryableProviderErrorIsRetriedOnce(t *testing.T) {
	m2 := &fakeModel2{response: validModel2Response()}
	seq := &sequenceModel1{results: []error{domain.NewAIError(domain.ErrorProviderUnavailable, "model1.generate", true, errors.New("temporary")), nil}, response: continueModel1()}
	cfg := testConfig(); cfg.MaxRetries = 1
	service, err := New(cfg, seq, m2, nil)
	if err != nil { t.Fatal(err) }
	if _, err := service.AnalyzeImage(context.Background(), domain.Model1Input{ImageBytes: []byte("img"), MIMEType: "image/jpeg"}); err != nil { t.Fatal(err) }
	if seq.calls != 2 { t.Fatalf("expected one retry, got %d calls", seq.calls) }
}

type sequenceModel1 struct { results []error; response providers.Model1Response; calls int }
func (s *sequenceModel1) Describe(_ context.Context, _ domain.Model1Input) (providers.Model1Response, error) {
	index := s.calls; s.calls++
	if index < len(s.results) && s.results[index] != nil { return providers.Model1Response{}, s.results[index] }
	return s.response, nil
}

func TestNewRejectsMoreThanOneRetry(t *testing.T) {
	cfg := testConfig(); cfg.MaxRetries = 2
	_, err := New(cfg, &fakeModel1{}, &fakeModel2{}, nil)
	if err == nil { t.Fatal("expected more than one retry to be rejected") }
}
