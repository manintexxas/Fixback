package main

import (
	"net/http"

	httpmiddleware "FB/internal/transport/http/middleware"
)

func withDevelopmentCORS(next http.Handler) http.Handler {
	return httpmiddleware.DevelopmentCORS(next)
}
