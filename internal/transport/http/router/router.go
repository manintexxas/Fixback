package router

import (
	"context"
	"net/http"
	"time"

	"github.com/gin-gonic/gin"
)

// DBPinger defines the database capability required by readiness checks.
type DBPinger interface {
	Ping(context.Context) error
}

// New creates the main HTTP API router.
//
// Existing net/http handlers are delegated through legacyHandler.
// New API endpoints should be registered directly on the Gin engine.
func New(
	environment string,
	legacyHandler http.Handler,
	db DBPinger,
) *gin.Engine {
	setMode(environment)

	engine := gin.New()
	engine.Use(gin.Recovery())

	// Prevent Gin from rewriting unmatched legacy routes.
	engine.RedirectTrailingSlash = false
	engine.RedirectFixedPath = false

	engine.GET("/healthz", func(c *gin.Context) {
		c.JSON(http.StatusOK, gin.H{
			"status": "ok",
		})
	})

	engine.GET("/readyz", func(c *gin.Context) {
		if db == nil {
			c.JSON(http.StatusServiceUnavailable, gin.H{
				"status": "unavailable",
			})
			return
		}

		ctx, cancel := context.WithTimeout(
			c.Request.Context(),
			2*time.Second,
		)
		defer cancel()

		if err := db.Ping(ctx); err != nil {
			c.JSON(http.StatusServiceUnavailable, gin.H{
				"status": "unavailable",
			})
			return
		}

		c.JSON(http.StatusOK, gin.H{
			"status": "ready",
		})
	})

	engine.NoRoute(func(c *gin.Context) {
		if legacyHandler != nil {
			legacyHandler.ServeHTTP(c.Writer, c.Request)
			return
		}

		c.JSON(http.StatusNotFound, gin.H{
			"error": "not_found",
		})
	})

	return engine
}

func setMode(environment string) {
	switch environment {
	case "production":
		gin.SetMode(gin.ReleaseMode)

	case "test":
		gin.SetMode(gin.TestMode)

	default:
		gin.SetMode(gin.DebugMode)
	}
}
