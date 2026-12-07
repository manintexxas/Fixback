package domain

import "errors"

var (
	ErrNotFound  = errors.New("resource not found")
	ErrConflict  = errors.New("resource conflict")
	ErrInvalid   = errors.New("invalid input")
	ErrForbidden = errors.New("operation not permitted")
)
