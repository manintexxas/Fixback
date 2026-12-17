package prompts

import (
	_ "embed"
	"fmt"
)

//go:embed model1.txt
var model1 string

//go:embed model2.txt
var model2 string

const Model1Version = "model1-v1.1.0"
const Model2Version = "model2-v1.2.0"

func Model1() string { return model1 }
func Model2() string { return model2 }

func Validate() error {
	if model1 == "" || model2 == "" {
		return fmt.Errorf("AI system prompt is empty")
	}
	return nil
}
