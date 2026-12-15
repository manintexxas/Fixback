package sanitizer

import (
	"FB/internal/domain/credential"
	"FB/internal/domain/identity"
)

type ProfileName string

const (
	ProfileAlphaNumericCode6 ProfileName = "alphanumeric_code_6"
	ProfileUsername          ProfileName = "username"
	ProfileEmail             ProfileName = "email"
	ProfilePasswordInput     ProfileName = "password_input"
	ProfilePassword          ProfileName = "password_creation"
)

type CharacterSet uint8

const (
	CharacterUppercase CharacterSet = 1 << iota
	CharacterLowercase
	CharacterNumbers
	CharacterWhitespace
	CharacterSymbols
)

const allCharacterSets = CharacterUppercase |
	CharacterLowercase |
	CharacterNumbers |
	CharacterWhitespace |
	CharacterSymbols

type Rules struct {
	MinLength int
	MaxLength int

	MaxLetter     int
	MaxUpper      int
	MaxLower      int
	MaxNumbers    int
	MaxSymbols    int
	MaxWhiteSpace int

	ReqLetter     int
	ReqUpper      int
	ReqLower      int
	ReqNumbers    int
	ReqSymbols    int
	ReqWhiteSpace int
}

type Profile struct {
	Characters      CharacterSet
	Rules           Rules
	BlockedKeywords []string
	Whitelist       []string
}

func DefaultRules() Rules {
	return Rules{
		MaxLetter:     -1,
		MaxUpper:      -1,
		MaxLower:      -1,
		MaxNumbers:    -1,
		MaxSymbols:    -1,
		MaxWhiteSpace: -1,
	}
}

func NewProfile(characters CharacterSet) Profile {
	return Profile{
		Characters: characters,
		Rules:      DefaultRules(),
	}
}

func DefaultProfiles() map[ProfileName]Profile {
	code := NewProfile(
		CharacterUppercase | CharacterNumbers,
	)

	code.Rules.MinLength = 6
	code.Rules.MaxLength = 6

	username := NewProfile(
		CharacterLowercase |
			CharacterNumbers |
			CharacterSymbols,
	)

	username.Rules.MinLength = identity.UsernameMinLength
	username.Rules.MaxLength = identity.UsernameMaxLength

	email := NewProfile(
		CharacterUppercase |
			CharacterLowercase |
			CharacterNumbers |
			CharacterSymbols,
	)

	email.Rules.MinLength = 3
	email.Rules.MaxLength = identity.EmailMaxLength

	passwordCharacters := CharacterUppercase |
		CharacterLowercase |
		CharacterNumbers |
		CharacterWhitespace |
		CharacterSymbols

	passwordInput := NewProfile(passwordCharacters)
	passwordInput.Rules.MinLength = 1
	passwordInput.Rules.MaxLength = credential.PasswordMaxBytes

	password := NewProfile(passwordCharacters)
	password.Rules.MinLength = credential.PasswordMinLength
	password.Rules.MaxLength = credential.PasswordMaxBytes

	password.Rules.ReqUpper = credential.PasswordRequiredUppercase
	password.Rules.ReqLower = credential.PasswordRequiredLowercase
	password.Rules.ReqNumbers = credential.PasswordRequiredNumber
	password.Rules.ReqSymbols = credential.PasswordRequiredSymbol

	return map[ProfileName]Profile{
		ProfileAlphaNumericCode6: code,
		ProfileUsername:          username,
		ProfileEmail:             email,
		ProfilePasswordInput:     passwordInput,
		ProfilePassword:          password,
	}
}
