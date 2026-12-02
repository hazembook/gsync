package remote

import (
	"os"
	"path/filepath"
	"testing"
)

func TestIsLocalURL(t *testing.T) {
	base := t.TempDir()
	existing := filepath.Join(base, "backup.git")
	if err := os.Mkdir(existing, 0o755); err != nil {
		t.Fatal(err)
	}

	c := Classifier{BaseDir: base}
	tests := []struct {
		name string
		url  string
		want bool
	}{
		{"file scheme", "file:///tmp/repo.git", true},
		{"absolute path", "/tmp/repo.git", true},
		{"relative dot", "./backup.git", true},
		{"relative parent", "../backup.git", true},
		{"home", "~/backup.git", true},
		{"existing relative path", "backup.git", true},
		{"bare name", "backup", true},
		{"scp syntax", "git@github.com:hazembook/gsync.git", false},
		{"ssh scheme", "ssh://git@github.com/hazembook/gsync.git", false},
		{"https scheme", "https://github.com/hazembook/gsync.git", false},
		{"http scheme", "http://example.com/repo.git", false},
		{"git scheme", "git://example.com/repo.git", false},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			if got := c.IsLocalURL(tt.url); got != tt.want {
				t.Errorf("IsLocalURL(%q) = %v, want %v", tt.url, got, tt.want)
			}
		})
	}
}
