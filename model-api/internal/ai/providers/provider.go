// Package providers defines provider-neutral AI adapter contracts.
package providers

import (
	"context"
	"time"

	"FB/model-api/internal/ai/domain"
)

type Usage struct {
	InputTokens  int
	OutputTokens int
	TotalTokens  int
}

type Model1Response struct {
	Result domain.Model1Result
	Usage  Usage
}

type Model2Response struct {
	Result domain.Model2Result
	Usage  Usage
}

type ImageDescriber interface {
	Describe(context.Context, domain.Model1Input) (Model1Response, error)
}

type DescriptionAnalyzer interface {
	Analyze(context.Context, domain.Model2Input) (Model2Response, error)
}

// RetryDelay returns the provider-requested delay, capped by the remaining
// request budget. The orchestrator owns retry count and policy.
func RetryDelay(retryAfter time.Duration, remaining time.Duration) time.Duration {
	if retryAfter <= 0 {
		return 0
	}
	if remaining > 0 && retryAfter > remaining {
		return remaining
	}
	return retryAfter
}
