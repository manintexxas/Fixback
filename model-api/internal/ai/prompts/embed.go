package prompts

import (
	_ "embed"
	"fmt"
)

//go:embed model1.txt
var model1 string

//go:embed model2.txt
var model2 string

func Model1() string { return model1 }
func Model2() string { return model2 }

func Validate() error {
	if model1 == "" || model2 == "" {
		return fmt.Errorf("AI system prompt is empty")
	}
	return nil
}
