package handler

import (
	"bytes"
	"encoding/json"
	"errors"
	"strings"
)

var errDuplicateJSONKey = errors.New("request body contains duplicate JSON object keys")

// rejectDuplicateJSONKeys rejects duplicate object keys, including keys that
// differ only by case. encoding/json otherwise accepts duplicate keys and
// applies later values to the destination field.
func rejectDuplicateJSONKeys(raw []byte) error {
	decoder := json.NewDecoder(bytes.NewReader(raw))
	if err := scanJSONValue(decoder); err != nil {
		return err
	}

	return nil
}

func scanJSONValue(decoder *json.Decoder) error {
	token, err := decoder.Token()
	if err != nil {
		return err
	}

	delimiter, ok := token.(json.Delim)
	if !ok {
		return nil
	}

	switch delimiter {
	case '{':
		seenKeys := make([]string, 0, 4)

		for decoder.More() {
			keyToken, err := decoder.Token()
			if err != nil {
				return err
			}

			key, ok := keyToken.(string)
			if !ok {
				return errors.New("JSON object key must be a string")
			}

			for _, previous := range seenKeys {
				if strings.EqualFold(previous, key) {
					return errDuplicateJSONKey
				}
			}
			seenKeys = append(seenKeys, key)

			if err := scanJSONValue(decoder); err != nil {
				return err
			}
		}

		closing, err := decoder.Token()
		if err != nil {
			return err
		}
		if closing != json.Delim('}') {
			return errors.New("JSON object is not properly closed")
		}

	case '[':
		for decoder.More() {
			if err := scanJSONValue(decoder); err != nil {
				return err
			}
		}

		closing, err := decoder.Token()
		if err != nil {
			return err
		}
		if closing != json.Delim(']') {
			return errors.New("JSON array is not properly closed")
		}

	default:
		return errors.New("unexpected JSON delimiter")
	}

	return nil
}
