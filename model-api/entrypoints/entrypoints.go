// Package entrypoints is the public Go facade for FIXBACK's AI subsystem.
package entrypoints

import (
	"FB/model-api/internal/ai/application"
	"FB/model-api/internal/ai/config"
	"FB/model-api/internal/ai/domain"
	"FB/model-api/internal/ai/providers"
	"FB/model-api/internal/ai/providers/gemini"
	"FB/model-api/internal/ai/providers/groq"
)

type Config = config.Config
type ProviderConfig = config.ProviderConfig
type Service = application.Service
type Observer = application.Observer
type Event = application.Event
type PipelineResult = application.PipelineResult
type PipelineStatus = application.PipelineStatus
type Model1Input = domain.Model1Input
type Model1Result = domain.Model1Result
type Model2Input = domain.Model2Input
type Model2Result = domain.Model2Result
type Model1Response = providers.Model1Response
type Model2Response = providers.Model2Response
type AIError = domain.AIError
type AIErrorCode = domain.ErrorCode

const (
	PipelineCompleted   = application.PipelineCompleted
	PipelineEarlyExit   = application.PipelineEarlyExit
	PipelineNeedsReview = application.PipelineNeedsReview
	PipelineRejected    = application.PipelineRejected
	AIErrorInvalidInput = domain.ErrorInvalidInput
	AIErrorProviderConfig = domain.ErrorProviderConfig
	AIErrorProviderUnavailable = domain.ErrorProviderUnavailable
	AIErrorProviderTimeout = domain.ErrorProviderTimeout
	AIErrorProviderRateLimit = domain.ErrorProviderRateLimit
	AIErrorInvalidOutput = domain.ErrorInvalidOutput
	AIErrorRequestCancelled = domain.ErrorRequestCancelled
)

// NewModel1 wires only Gemini and exposes Service.DescribeImage.
func NewModel1(cfg Config, observer Observer) (*Service, error) {
	if err := cfg.ValidateModel1(); err != nil { return nil, err }
	model1, err := gemini.New(cfg.Model1, nil, "")
	if err != nil { return nil, err }
	return application.New(cfg, model1, nil, observer)
}

// NewModel2 wires only Groq and exposes Service.AnalyzeDescription.
func NewModel2(cfg Config, observer Observer) (*Service, error) {
	if err := cfg.ValidateModel2(); err != nil { return nil, err }
	model2, err := groq.New(cfg.Model2, nil, "")
	if err != nil { return nil, err }
	return application.New(cfg, nil, model2, observer)
}

// NewHandler wires both adapters and exposes the complete Model 1 -> Model 2 flow.
func NewHandler(cfg Config, observer Observer) (*Service, error) {
	if err := cfg.ValidateModel1(); err != nil { return nil, err }
	if err := cfg.ValidateModel2(); err != nil { return nil, err }
	model1, err := gemini.New(cfg.Model1, nil, "")
	if err != nil { return nil, err }
	model2, err := groq.New(cfg.Model2, nil, "")
	if err != nil { return nil, err }
	return application.New(cfg, model1, model2, observer)
}

func NewModel1FromEnv(observer Observer) (*Service, error) {
	cfg, err := config.Load()
	if err != nil { return nil, err }
	return NewModel1(cfg, observer)
}

func NewModel2FromEnv(observer Observer) (*Service, error) {
	cfg, err := config.Load()
	if err != nil { return nil, err }
	return NewModel2(cfg, observer)
}

func NewHandlerFromEnv(observer Observer) (*Service, error) {
	cfg, err := config.Load()
	if err != nil { return nil, err }
	return NewHandler(cfg, observer)
}
