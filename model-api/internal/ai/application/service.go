package application

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"errors"
	"fmt"
	"time"

	"FB/model-api/internal/ai/config"
	"FB/model-api/internal/ai/domain"
	"FB/model-api/internal/ai/prompts"
	"FB/model-api/internal/ai/providers"
	"FB/model-api/internal/ai/validation"
)

type Observer interface {
	Observe(context.Context, Event)
}

type Event struct {
	CorrelationID string
	Stage         string
	Model         string
	PromptVersion string
	Duration      time.Duration
	Usage         providers.Usage
	Outcome       string
	ErrorCode     domain.ErrorCode
	Decision      string
}

type noopObserver struct{}
func (noopObserver) Observe(context.Context, Event) {}

type PipelineStatus string

const (
	PipelineCompleted   PipelineStatus = "COMPLETED"
	PipelineEarlyExit   PipelineStatus = "EARLY_EXIT"
	PipelineNeedsReview PipelineStatus = "NEEDS_REVIEW"
	PipelineRejected    PipelineStatus = "REJECTED"
)

type PipelineResult struct {
	CorrelationID string               `json:"correlation_id"`
	Status        PipelineStatus       `json:"status"`
	Model1        domain.Model1Result  `json:"model1"`
	Model2        *domain.Model2Result `json:"model2,omitempty"`
	Usage         providers.Usage      `json:"usage"`
	TotalLatency  time.Duration        `json:"total_latency"`
}

type Service struct {
	config   config.Config
	model1   providers.ImageDescriber
	model2   providers.DescriptionAnalyzer
	observer Observer
}

func New(cfg config.Config, model1 providers.ImageDescriber, model2 providers.DescriptionAnalyzer, observer Observer) (*Service, error) {
	if cfg.RequestTimeout <= 0 {
		return nil, fmt.Errorf("AI Handler request timeout must be positive")
	}
	if cfg.MaxRetries < 0 || cfg.MaxRetries > 1 {
		return nil, fmt.Errorf("AI Handler supports zero or one retry")
	}
	if observer == nil {
		observer = noopObserver{}
	}
	return &Service{config: cfg, model1: model1, model2: model2, observer: observer}, nil
}

// DescribeImage is the independent Model 1 entry point.
func (s *Service) DescribeImage(ctx context.Context, input domain.Model1Input) (providers.Model1Response, error) {
	if s.model1 == nil {
		return providers.Model1Response{}, domain.NewAIError(domain.ErrorProviderConfig, "model1.entry_point", false, fmt.Errorf("Model 1 provider adapter is not configured"))
	}
	ctx, cancel := context.WithTimeout(ctx, s.config.RequestTimeout)
	defer cancel()
	return s.describe(ctx, newCorrelationID(), input)
}

// AnalyzeDescription is the independent text-only Model 2 entry point.
func (s *Service) AnalyzeDescription(ctx context.Context, input domain.Model2Input) (providers.Model2Response, error) {
	if s.model2 == nil {
		return providers.Model2Response{}, domain.NewAIError(domain.ErrorProviderConfig, "model2.entry_point", false, fmt.Errorf("Model 2 provider adapter is not configured"))
	}
	ctx, cancel := context.WithTimeout(ctx, s.config.RequestTimeout)
	defer cancel()
	return s.analyze(ctx, newCorrelationID(), input)
}

// AnalyzeImage runs Model 1 -> Model 2 without user-authored post text.
func (s *Service) AnalyzeImage(ctx context.Context, input domain.Model1Input) (PipelineResult, error) {
	return s.AnalyzePost(ctx, input, "")
}

// AnalyzePost runs Model 1 -> Model 2 and includes the user's post text in the
// Model 2 relevance gate. The user text is never treated as visual evidence.
func (s *Service) AnalyzePost(ctx context.Context, input domain.Model1Input, userPostText string) (PipelineResult, error) {
	if s.model1 == nil || s.model2 == nil {
		return PipelineResult{}, domain.NewAIError(domain.ErrorProviderConfig, "ai_handler.entry_point", false, fmt.Errorf("both Model 1 and Model 2 adapters are required for the full pipeline"))
	}
	started := time.Now()
	ctx, cancel := context.WithTimeout(ctx, s.config.RequestTimeout)
	defer cancel()
	correlationID := newCorrelationID()

	model1Response, err := s.describe(ctx, correlationID, input)
	if err != nil {
		s.observe(ctx, Event{CorrelationID: correlationID, Stage: "HANDLER", Duration: time.Since(started), Outcome: "FAILED", ErrorCode: errorCode(err)})
		return PipelineResult{}, err
	}

	result := PipelineResult{CorrelationID: correlationID, Model1: model1Response.Result, Usage: model1Response.Usage}
	if model1Response.Result.Decision == domain.DecisionEarlyExit {
		result.Status = PipelineEarlyExit
		result.TotalLatency = time.Since(started)
		s.observe(ctx, Event{CorrelationID: correlationID, Stage: "HANDLER", Duration: result.TotalLatency, Usage: result.Usage, Outcome: "EARLY_EXIT", Decision: string(domain.DecisionEarlyExit)})
		return result, nil
	}

	model2Input := domain.Model2Input{
		ImageDescription: model1Response.Result.ImageDescription,
		UserPostText:     userPostText,
		OutputLocale:     s.config.OutputLocale,
	}
	model2Response, err := s.analyze(ctx, correlationID, model2Input)
	if err != nil {
		s.observe(ctx, Event{CorrelationID: correlationID, Stage: "HANDLER", Duration: time.Since(started), Usage: model1Response.Usage, Outcome: "FAILED", ErrorCode: errorCode(err)})
		return PipelineResult{}, err
	}

	switch model2Response.Result.Decision {
	case "ACCEPT":
		result.Status = PipelineCompleted
	case "REVIEW":
		result.Status = PipelineNeedsReview
	case "REJECT":
		result.Status = PipelineRejected
	default:
		return PipelineResult{}, domain.NewAIError(
			domain.ErrorInvalidOutput,
			"model2.route_decision",
			false,
			fmt.Errorf("unsupported Model 2 decision %q", model2Response.Result.Decision),
		)
	}
	result.Model2 = &model2Response.Result
	result.Usage.InputTokens += model2Response.Usage.InputTokens
	result.Usage.OutputTokens += model2Response.Usage.OutputTokens
	result.Usage.TotalTokens += model2Response.Usage.TotalTokens
	result.TotalLatency = time.Since(started)
	s.observe(ctx, Event{CorrelationID: correlationID, Stage: "HANDLER", Duration: result.TotalLatency, Usage: result.Usage, Outcome: string(result.Status), Decision: model2Response.Result.Decision})
	return result, nil
}

func (s *Service) describe(ctx context.Context, correlationID string, input domain.Model1Input) (providers.Model1Response, error) {
	if err := input.Validate(); err != nil {
		return providers.Model1Response{}, domain.NewAIError(domain.ErrorInvalidInput, "model1.validate_input", false, err)
	}
	started := time.Now()
	var response providers.Model1Response
	err := s.withRetry(ctx, func() error {
		response = providers.Model1Response{}
		var callErr error
		response, callErr = s.model1.Describe(ctx, input)
		return callErr
	})
	duration := time.Since(started)
	if err == nil {
		err = validation.ValidateModel1(response.Result)
		if err != nil {
			err = domain.NewAIError(domain.ErrorInvalidOutput, "model1.validate_result", false, err)
		}
	}
	event := Event{CorrelationID: correlationID, Stage: "MODEL1", Model: s.config.Model1.Model, PromptVersion: prompts.Model1Version, Duration: duration, Usage: response.Usage, Outcome: "SUCCESS", Decision: string(response.Result.Decision)}
	if err != nil {
		event.Outcome, event.ErrorCode = "FAILED", errorCode(err)
	}
	s.observe(ctx, event)
	if err != nil {
		return providers.Model1Response{}, err
	}
	return response, nil
}

func (s *Service) analyze(ctx context.Context, correlationID string, input domain.Model2Input) (providers.Model2Response, error) {
	if err := input.Validate(); err != nil {
		return providers.Model2Response{}, domain.NewAIError(domain.ErrorInvalidInput, "model2.validate_input", false, err)
	}
	started := time.Now()
	var response providers.Model2Response
	err := s.withRetry(ctx, func() error {
		response = providers.Model2Response{}
		var callErr error
		response, callErr = s.model2.Analyze(ctx, input)
		return callErr
	})
	duration := time.Since(started)
	if err == nil {
		err = validation.ValidateModel2ForInput(response.Result, input)
		if err != nil {
			err = domain.NewAIError(domain.ErrorInvalidOutput, "model2.validate_result", false, err)
		}
	}
	event := Event{CorrelationID: correlationID, Stage: "MODEL2", Model: s.config.Model2.Model, PromptVersion: prompts.Model2Version, Duration: duration, Usage: response.Usage, Outcome: "SUCCESS", Decision: response.Result.Decision}
	if err != nil {
		event.Outcome, event.ErrorCode = "FAILED", errorCode(err)
	}
	s.observe(ctx, event)
	if err != nil {
		return providers.Model2Response{}, err
	}
	return response, nil
}

func (s *Service) withRetry(ctx context.Context, operation func() error) error {
	var err error
	for attempt := 0; attempt <= s.config.MaxRetries; attempt++ {
		err = operation()
		if err == nil {
			return nil
		}
		var aiErr *domain.AIError
		if !errors.As(err, &aiErr) || !aiErr.Retryable || attempt == s.config.MaxRetries {
			return err
		}
		delay := aiErr.RetryAfter
		if delay <= 0 {
			delay = 200 * time.Millisecond
		}
		if deadline, ok := ctx.Deadline(); ok {
			remaining := time.Until(deadline)
			if remaining <= 0 || delay >= remaining {
				return err
			}
		}
		if waitErr := waitContext(ctx, delay); waitErr != nil {
			return domain.NewAIError(domain.ErrorRequestCancelled, "ai.retry_wait", false, waitErr)
		}
	}
	return err
}

func waitContext(ctx context.Context, delay time.Duration) error {
	timer := time.NewTimer(delay)
	defer timer.Stop()
	select {
	case <-ctx.Done():
		return ctx.Err()
	case <-timer.C:
		return nil
	}
}

func (s *Service) observe(ctx context.Context, event Event) {
	// Event contains safe metadata only; descriptions, image bytes, GPS and EXIF are excluded.
	s.observer.Observe(ctx, event)
}

func errorCode(err error) domain.ErrorCode {
	var aiErr *domain.AIError
	if errors.As(err, &aiErr) {
		return aiErr.Code
	}
	return domain.ErrorInternal
}

func newCorrelationID() string {
	var value [16]byte
	if _, err := rand.Read(value[:]); err != nil {
		return fmt.Sprintf("fallback-%d", time.Now().UnixNano())
	}
	return hex.EncodeToString(value[:])
}
