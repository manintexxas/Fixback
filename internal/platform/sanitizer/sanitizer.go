package sanitizer

import (
	"fmt"
	"strings"

	gtsge "github.com/manintexxas/idiomatic-desain-pattern/02-Sanitized/app"
)

type Validator struct {
	engines map[ProfileName]*gtsge.API
}

type Violation struct {
	Cause    string `json:"cause"`
	Contains int    `json:"contains"`
}

type Result struct {
	Valid           bool        `json:"valid"`
	TotalViolations int         `json:"total_violations"`
	Violations      []Violation `json:"violations"`
}

func New(profiles map[ProfileName]Profile) (*Validator, error) {
	if len(profiles) == 0 {
		return nil, ErrNoProfiles
	}

	validator := &Validator{
		engines: make(map[ProfileName]*gtsge.API, len(profiles)),
	}

	for name, profile := range profiles {
		if strings.TrimSpace(string(name)) == "" {
			return nil, ErrInvalidProfileName
		}

		if err := validateProfile(profile); err != nil {
			return nil, fmt.Errorf("%w: %q: %v", ErrInvalidProfile, name, err)
		}

		api, err := gtsge.NewAPI(gtsge.APIOptions{
			CharacterFlags:       toGTSGEFlags(profile.Characters),
			Mode:                 gtsge.ModeFind,
			Rules:                toGTSGERules(profile.Rules),
			Keywords:             append([]string(nil), profile.BlockedKeywords...),
			Whitelist:            append([]string(nil), profile.Whitelist...),
			KeywordFilterEnabled: hasEntries(profile.BlockedKeywords),
		})
		if err != nil {
			return nil, fmt.Errorf("%w: %q: %v", ErrInvalidProfile, name, err)
		}

		validator.engines[name] = api
	}

	return validator, nil
}

func (v *Validator) Validate(name ProfileName, input string) (Result, error) {
	if v == nil {
		return Result{}, ErrValidatorUnavailable
	}

	engine, exists := v.engines[name]
	if !exists {
		return Result{}, fmt.Errorf("%w: %q", ErrUnknownProfile, name)
	}

	if len(input) > gtsge.MaxAllowedPayloadSize {
		return Result{
			Valid:           false,
			TotalViolations: 1,
			Violations: []Violation{
				{
					Cause:    gtsge.ErrPayloadTooLarge.Error(),
					Contains: 1,
				},
			},
		}, nil
	}

	processed := engine.ProcessString(input)
	if processed.Err != nil {
		return Result{}, fmt.Errorf("%w: %v", ErrEngineExecution, processed.Err)
	}

	details := processed.Report.GetErrorsDetail()

	violations := make([]Violation, 0, len(details.Violations))
	for _, violation := range details.Violations {
		violations = append(violations, Violation{
			Cause:    violation.Cause,
			Contains: violation.Contains,
		})
	}

	return Result{
		Valid:           processed.Valid(),
		TotalViolations: details.TotalViolations,
		Violations:      violations,
	}, nil
}

func validateProfile(profile Profile) error {
	if profile.Characters == 0 ||
		profile.Characters & ^allCharacterSets != 0 {
		return fmt.Errorf("invalid character set")
	}

	rules := profile.Rules

	if rules.MinLength < 0 || rules.MaxLength < 0 {
		return fmt.Errorf("length limits cannot be negative")
	}

	if rules.MinLength > gtsge.MaxAllowedPayloadSize ||
		rules.MaxLength > gtsge.MaxAllowedPayloadSize {
		return fmt.Errorf("length limit exceeds engine payload limit")
	}

	if rules.MaxLength > 0 && rules.MinLength > rules.MaxLength {
		return fmt.Errorf("minimum length exceeds maximum length")
	}

	maximums := [...]int{
		rules.MaxLetter,
		rules.MaxUpper,
		rules.MaxLower,
		rules.MaxNumbers,
		rules.MaxSymbols,
		rules.MaxWhiteSpace,
	}

	requirements := [...]int{
		rules.ReqLetter,
		rules.ReqUpper,
		rules.ReqLower,
		rules.ReqNumbers,
		rules.ReqSymbols,
		rules.ReqWhiteSpace,
	}

	for _, maximum := range maximums {
		if maximum < -1 {
			return fmt.Errorf("category maximum cannot be below -1")
		}
	}

	for _, requirement := range requirements {
		if requirement < 0 {
			return fmt.Errorf("category requirement cannot be negative")
		}
	}

	engineRules := toGTSGERules(rules)
	if err, invalid := engineRules.ValidateRulesConfig(); invalid {
		return err
	}

	return nil
}

func toGTSGERules(rules Rules) gtsge.CostumeRules {
	return gtsge.CostumeRules{
		MinLength:     rules.MinLength,
		MaxLength:     rules.MaxLength,
		MaxLetter:     rules.MaxLetter,
		MaxUpper:      rules.MaxUpper,
		MaxLower:      rules.MaxLower,
		MaxNumbers:    rules.MaxNumbers,
		MaxSymbols:    rules.MaxSymbols,
		MaxWhiteSpace: rules.MaxWhiteSpace,
		ReqLetter:     rules.ReqLetter,
		ReqUpper:      rules.ReqUpper,
		ReqLower:      rules.ReqLower,
		ReqNumbers:    rules.ReqNumbers,
		ReqSymbols:    rules.ReqSymbols,
		ReqWhiteSpace: rules.ReqWhiteSpace,
	}
}

func toGTSGEFlags(characters CharacterSet) gtsge.Flag {
	var flags gtsge.Flag

	if characters&CharacterUppercase != 0 {
		flags |= gtsge.FlagAllowUpperOnly
	}

	if characters&CharacterLowercase != 0 {
		flags |= gtsge.FlagAllowLowerOnly
	}

	if characters&CharacterNumbers != 0 {
		flags |= gtsge.FlagAllowNumbers
	}

	if characters&CharacterWhitespace != 0 {
		flags |= gtsge.FlagAllowWhitespace
	}

	if characters&CharacterSymbols != 0 {
		flags |= gtsge.FlagAllowSymbols
	}

	return flags
}

func hasEntries(values []string) bool {
	for _, value := range values {
		if value != "" {
			return true
		}
	}

	return false
}
