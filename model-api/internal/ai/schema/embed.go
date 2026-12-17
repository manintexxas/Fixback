package schema

import (
	_ "embed"
	"encoding/json"
)

//go:embed model1.provider.schema.json
var model1 []byte

//go:embed model2.schema.json
var model2 []byte

func Model1() json.RawMessage { return append(json.RawMessage(nil), model1...) }
func Model2() json.RawMessage { return append(json.RawMessage(nil), model2...) }
