package bootstrap

import (
	"context"
	"log/slog"

	"FB/internal/media/secureimage"
	"FB/internal/platform/config"
	"FB/internal/platform/security/token"
	"FB/internal/transport/http/handler"
	"FB/model-api/entrypoints"
)

type postAIObserver struct {
	logger *slog.Logger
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

func NewPostAnalysisHandler(
	authConfig config.AuthConfig,
	logger *slog.Logger,
) (*handler.PostAnalysisHandler, error) {
	if logger == nil {
		logger = slog.Default()
	}

	accessTokens, err := token.NewJWTManager(
		authConfig.JWTSigningKey,
		"fixback",
		"fixback-user-api",
	)
	if err != nil {
		return nil, err
	}

	analyzer, aiErr := entrypoints.NewHandlerFromEnv(postAIObserver{logger: logger})
	if aiErr != nil {
		// Keep the API online even when AI credentials are not configured.
		// The analysis endpoint will return ai_unavailable until configuration
		// is supplied; normal post and authentication routes remain available.
		logger.Warn("posts.issue_analysis.disabled",
			"component", "post_analysis",
			"reason_code", "AI_CONFIGURATION_UNAVAILABLE",
		)
		analyzer = nil
	}

	postHandler, err := handler.NewPostAnalysisHandler(
		secureimage.NewProcessor(),
		analyzer,
		accessTokens,
		logger,
	)
	if err != nil {
		return nil, err
	}
	return postHandler, nil
}
