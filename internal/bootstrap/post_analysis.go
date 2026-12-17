package bootstrap

import (
	"context"
	"errors"
	"fmt"
	"log/slog"

	appPost "FB/internal/application/post"
	"FB/internal/media/secureimage"
	"FB/internal/platform/config"
	"FB/internal/platform/security/token"
	"FB/internal/transport/http/handler"
	"FB/model-api/entrypoints"
)

type postAIObserver struct {
	logger *slog.Logger
}

type postIssueAnalyzer interface {
	AnalyzePost(ctx context.Context, input entrypoints.Model1Input, userPostText string) (entrypoints.PipelineResult, error)
}

func (o postAIObserver) Observe(ctx context.Context, event entrypoints.Event) {
	o.logger.InfoContext(ctx, "ai.pipeline.observed",
		"correlation_id", event.CorrelationID,
		"stage", event.Stage,
		"model", event.Model,
		"prompt_version", event.PromptVersion,
		"duration_ms", event.Duration.Milliseconds(),
		"input_tokens", event.Usage.InputTokens,
		"output_tokens", event.Usage.OutputTokens,
		"total_tokens", event.Usage.TotalTokens,
		"outcome", event.Outcome,
		"decision", event.Decision,
		"reason_code", string(event.ErrorCode),
	)
}

func NewPostAnalysisHandler(authConfig config.AuthConfig, logger *slog.Logger, workflow *appPost.Service, postsConfig ...config.PostsConfig) (*handler.PostAnalysisHandler, error) {
	if logger == nil {
		logger = slog.Default()
	}
	if workflow == nil {
		return nil, errors.New("post workflow service is required")
	}
	if len(postsConfig) > 1 {
		return nil, errors.New("only one Posts configuration may be provided")
	}

	mode := config.PostsModeLive
	scenario := config.PostsMockAccept
	if len(postsConfig) == 1 {
		if postsConfig[0].Mode != "" {
			mode = postsConfig[0].Mode
		}
		if postsConfig[0].MockScenario != "" {
			scenario = postsConfig[0].MockScenario
		}
	}

	accessTokens, err := token.NewJWTManager(authConfig.JWTSigningKey, "fixback", "fixback-user-api")
	if err != nil {
		return nil, err
	}

	observer := postAIObserver{logger: logger}
	var analyzer postIssueAnalyzer
	switch mode {
	case config.PostsModeMock:
		analyzer, err = entrypoints.NewMockHandler(string(scenario), observer)
		if err != nil {
			return nil, fmt.Errorf("initialize mock Posts analyzer: %w", err)
		}
		logger.Warn("posts.mock_mode.enabled",
			"component", "post_analysis",
			"scenario", string(scenario),
			"persistence", "memory_only",
			"media_storage", "memory_only",
		)
	case config.PostsModeLive:
		analyzer, err = entrypoints.NewHandlerFromEnv(observer)
		if err != nil {
			logger.Warn("posts.issue_analysis.disabled",
				"component", "post_analysis",
				"reason_code", "AI_CONFIGURATION_UNAVAILABLE",
			)
			analyzer = nil
		}
	default:
		return nil, fmt.Errorf("unsupported Posts mode %q", mode)
	}

	postHandler, err := handler.NewPostAnalysisHandler(
		secureimage.NewProcessor(),
		analyzer,
		accessTokens,
		logger,
		handler.PostAnalysisOptions{
			Workflow: workflow,
			Mode:     string(mode),
		},
	)
	if err != nil {
		return nil, err
	}
	return postHandler, nil
}
