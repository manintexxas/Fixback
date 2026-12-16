package experience

import "testing"

func TestPolicyFor(t *testing.T) {
	tests := []struct {
		activity ActivityType
		reward   int64
		cap      int
	}{
		{ActivityPhotoPost, 5, 2},
		{ActivityConnectPoint, 2, 3},
		{ActivityMapContributor, 8, 1},
	}

	for _, test := range tests {
		t.Run(string(test.activity), func(t *testing.T) {
			policy, err := PolicyFor(test.activity)
			if err != nil {
				t.Fatalf("PolicyFor() error = %v", err)
			}
			if policy.RewardExp != test.reward || policy.DailyCap != test.cap {
				t.Fatalf("policy = %+v, want reward=%d cap=%d", policy, test.reward, test.cap)
			}
		})
	}
}

func TestSocialInteractionsDoNotProduceEXP(t *testing.T) {
	for _, activity := range []ActivityType{"LIKE", "COMMENT", "SHARE"} {
		if _, err := PolicyFor(activity); err != ErrUnsupportedActivity {
			t.Fatalf("PolicyFor(%q) error = %v, want ErrUnsupportedActivity", activity, err)
		}
	}
}

func TestLevelForTotalEXP(t *testing.T) {
	tests := []struct {
		total int64
		level int64
	}{
		{0, 1},
		{9, 1},
		{10, 2},
		{29, 2},
		{30, 3},
		{59, 3},
		{60, 4},
		{99, 4},
		{100, 5},
	}

	for _, test := range tests {
		if got := LevelForTotalEXP(test.total); got != test.level {
			t.Errorf("LevelForTotalEXP(%d) = %d, want %d", test.total, got, test.level)
		}
	}
}

func TestRequiredEXPForNextLevel(t *testing.T) {
	tests := []struct {
		level int64
		want  int64
	}{
		{0, 10},
		{1, 10},
		{2, 20},
		{3, 30},
		{5, 50},
	}
	for _, test := range tests {
		if got := RequiredEXPForNextLevel(test.level); got != test.want {
			t.Errorf("RequiredEXPForNextLevel(%d) = %d, want %d", test.level, got, test.want)
		}
	}
}

func TestSnapshotForTotalEXP(t *testing.T) {
	tests := []struct { total, level, progress, required, next int64 }{
		{0, 1, 0, 10, 10},
		{45, 3, 15, 30, 60},
		{120, 5, 20, 50, 150},
		{49500, 100, 0, 1000, 50500},
	}
	for _, test := range tests {
		got := SnapshotForTotalEXP(test.total)
		if got.Level != test.level || got.ProgressEXP != test.progress ||
			got.RequiredEXP != test.required || got.NextLevelTotalEXP != test.next {
			t.Errorf("SnapshotForTotalEXP(%d) = %+v", test.total, got)
		}
		if got.TotalEXP != test.total { t.Errorf("total EXP = %d, want %d", got.TotalEXP, test.total) }
	}
}
func TestTotalEXPRequiredForLevel100(t *testing.T) {
	got, ok := TotalEXPRequiredForLevel(100)
	if !ok || got != 49500 { t.Fatalf("TotalEXPRequiredForLevel(100) = %d, %v; want 49500, true", got, ok) }
}
