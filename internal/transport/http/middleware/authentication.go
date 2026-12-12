package middleware

import (
	"net/http"
	"strings"

	"FB/internal/platform/security/token"

	"github.com/gin-gonic/gin"
)

type AccessTokenVerifier interface {
	Verify(raw string) (token.Claims, error)
}

type Principal struct {
	UserID          string
	SessionFamilyID string
}

const principalContextKey = "fixback.auth.principal"

func Authentication(verifier AccessTokenVerifier) gin.HandlerFunc {
	return func(c *gin.Context) {
		if verifier == nil {
			c.AbortWithStatusJSON(
				http.StatusUnauthorized,
				gin.H{"error": "unauthorized"},
			)
			return
		}

		parts := strings.Fields(c.GetHeader("Authorization"))
		if len(parts) != 2 || !strings.EqualFold(parts[0], "Bearer") {
			c.AbortWithStatusJSON(
				http.StatusUnauthorized,
				gin.H{"error": "unauthorized"},
			)
			return
		}

		claims, err := verifier.Verify(parts[1])
		if err != nil {
			c.AbortWithStatusJSON(
				http.StatusUnauthorized,
				gin.H{"error": "unauthorized"},
			)
			return
		}

		c.Set(principalContextKey, Principal{
			UserID:          claims.Subject,
			SessionFamilyID: claims.SessionFamilyID,
		})

		c.Next()
	}
}

func PrincipalFromContext(c *gin.Context) (Principal, bool) {
	if c == nil {
		return Principal{}, false
	}

	value, exists := c.Get(principalContextKey)
	if !exists {
		return Principal{}, false
	}

	principal, ok := value.(Principal)
	return principal, ok && principal.UserID != ""
}
