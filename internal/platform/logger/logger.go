package logger

import (
	"log/slog"
	"os"
	"strings"
)

func New(environment string) *slog.Logger {
	options := &slog.HandlerOptions{
		Level: slog.LevelInfo,
	}

	var handler slog.Handler

	switch strings.ToLower(environment) {
	case "development", "test":
		handler = slog.NewTextHandler(os.Stdout, options)
	default:
		handler = slog.NewJSONHandler(os.Stdout, options)
	}

	return slog.New(handler).With(
		"service", "fixback",
	)
}
