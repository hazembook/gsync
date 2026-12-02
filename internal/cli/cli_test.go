package cli

import "testing"

func TestModeLastFlagWins(t *testing.T) {
	tests := []struct {
		args []string
		want Mode
	}{
		{[]string{}, ModeFull},
		{[]string{"-c"}, ModeCommit},
		{[]string{"-p"}, ModePush},
		{[]string{"-u"}, ModeUpdate},
		{[]string{"-cp"}, ModeCommitPush},
		{[]string{"-c", "-p"}, ModePush},
		{[]string{"--commit-only", "--commit-push"}, ModeCommitPush},
		{[]string{"--", "-c"}, ModeFull},
	}
	for _, tt := range tests {
		cfg, code, err := Parse(tt.args)
		if err != nil {
			t.Fatalf("Parse(%v) error: %v", tt.args, err)
		}
		if code != 0 {
			t.Fatalf("Parse(%v) code = %d, want 0", tt.args, code)
		}
		if cfg.Mode != tt.want {
			t.Errorf("Parse(%v).Mode = %v, want %v", tt.args, cfg.Mode, tt.want)
		}
	}
}

func TestDefaults(t *testing.T) {
	cfg, _, err := Parse(nil)
	if err != nil {
		t.Fatal(err)
	}
	if cfg.Directory != "." {
		t.Errorf("Directory = %q, want .", cfg.Directory)
	}
	if cfg.Visibility != "private" {
		t.Errorf("Visibility = %q, want private", cfg.Visibility)
	}
	if cfg.Provider != "all" {
		t.Errorf("Provider = %q, want all", cfg.Provider)
	}
}

func TestCustomMessageFlag(t *testing.T) {
	cfg, _, err := Parse([]string{"-m", "notes: weekly sync"})
	if err != nil {
		t.Fatal(err)
	}
	if cfg.Message != "notes: weekly sync" {
		t.Errorf("Message = %q", cfg.Message)
	}
}

func TestUsageErrors(t *testing.T) {
	for _, args := range [][]string{
		{"--bogus"},
		{"-r"},
		{"--visibility", "secret"},
		{"--provider", "sourcehut"},
	} {
		if _, _, err := Parse(args); err == nil {
			t.Errorf("Parse(%v) = nil error, want usage error", args)
		}
	}
}
