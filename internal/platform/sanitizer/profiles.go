package sanitizer

type ProfileName string

const (
	ProfileAlphaNumericCode6 ProfileName = "alphanumeric_code_6"
	ProfileUsername          ProfileName = "username"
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
		CharacterUppercase |
			CharacterLowercase |
			CharacterNumbers |
			CharacterSymbols,
	)

	username.Rules.MinLength = 1
	username.Rules.MaxLength = 64

	return map[ProfileName]Profile{
		ProfileAlphaNumericCode6: code,
		ProfileUsername:          username,
	}
}
