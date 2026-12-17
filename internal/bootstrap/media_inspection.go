package bootstrap

import (
	"errors"
	"fmt"
	"log/slog"

	"FB/internal/media/secureimage"
	"FB/internal/platform/config"
	"FB/internal/platform/security/token"
	mediaHandler "FB/internal/transport/http/handler"
)

func NewMediaInspectionHandler(
	authConfig config.AuthConfig,
	logger *slog.Logger,
) (*mediaHandler.MediaInspectionHandler, error) {
	accessTokens, err := token.NewJWTManager(
		authConfig.JWTSigningKey,
		"fixback",
		"fixback-user-api",
	)
	if err != nil {
		return nil, fmt.Errorf("initialize media inspection access token verifier: %w", err)
	}

	handler, err := mediaHandler.NewMediaInspectionHandler(
		secureimage.NewProcessor(),
		accessTokens,
		logger,
	)
	if err != nil {
		return nil, errors.New("initialize media inspection handler: " + err.Error())
	}
	return handler, nil
}
