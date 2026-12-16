package profile

// StatisticSnapshot separates the cumulative Profile number displayed to
// users from the current Season values used by the hidden NET calculation.
type StatisticSnapshot struct {
	DisplayCount   int64    `json:"display_count"`
	SeasonActual   int64    `json:"season_actual"`
	SeasonBaseline *float64 `json:"season_baseline"`
}

// Statistics contains the four existing Profile statistic cards.
type Statistics struct {
	SeasonComparisonVisible bool              `json:"season_comparison_visible"`
	Posts                    StatisticSnapshot `json:"posts"`
	Contributions            StatisticSnapshot `json:"contributions"`
	Connections              StatisticSnapshot `json:"connections"`
	Impact                   StatisticSnapshot `json:"impact"`
}

// CurrentProfile is the authenticated account identity and its statistics.
type CurrentProfile struct {
	UserID     string     `json:"user_id"`
	Username   string     `json:"username"`
	Statistics Statistics `json:"statistics"`
}
