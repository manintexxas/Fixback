package domain

// Decision controls whether the AI Handler may continue to Model 2.
type Decision string

const (
	DecisionContinue  Decision = "CONTINUE"
	DecisionEarlyExit Decision = "EARLY_EXIT"
)

// CivicRelevance is the relevance state assigned by Model 1.
type CivicRelevance string

const (
	CivicRelevanceRelevant   CivicRelevance = "RELEVANT"
	CivicRelevanceIrrelevant CivicRelevance = "IRRELEVANT"
	CivicRelevanceUncertain  CivicRelevance = "UNCERTAIN"
)

// Model 1 deliberately keeps image type, civic domain, and reason code as
// strings until the complete MVP controlled-vocabulary registry is applied.
// This avoids silently inventing enum values during the migration.
