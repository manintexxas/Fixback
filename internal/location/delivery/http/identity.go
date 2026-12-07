package httpdelivery

import (
	"context"
	"net/http"
)

const developmentMockPrincipalID = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"

type principalContextKey struct{}

// WithPrincipal attaches an identity resolved by trusted backend middleware.
// Authentication middleware must never populate this value directly from
// an unverified request field.
func WithPrincipal(ctx context.Context, principalID string) context.Context {
	return context.WithValue(ctx, principalContextKey{}, principalID)
}

func principalFromContext(ctx context.Context) (string, bool) {
	principalID, ok := ctx.Value(principalContextKey{}).(string)
	return principalID, ok && principalID != ""
}

func withDevelopmentMockPrincipal(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		ctx := WithPrincipal(r.Context(), developmentMockPrincipalID)
		next.ServeHTTP(w, r.WithContext(ctx))
	})
}
