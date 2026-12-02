package commitmsg

import (
	"strings"
	"testing"
	"time"
)

func TestDefaultSubject(t *testing.T) {
	now := time.Date(2026, 12, 1, 8, 9, 10, 0, time.UTC)
	got := DefaultSubject(now)
	want := "Sync: 2026-12-01 08:09:10"
	if got != want {
		t.Fatalf("DefaultSubject = %q, want %q", got, want)
	}
}

func TestBuildCustomSubjectKeepsFileList(t *testing.T) {
	got := Build("Add meeting notes", []string{"a.md", "b.md"})
	want := "Add meeting notes\n\nChanges:\na.md\nb.md"
	if got != want {
		t.Fatalf("Build = %q, want %q", got, want)
	}
}

func TestBuildEmptySubjectUsesTimestamp(t *testing.T) {
	got := Build("   ", []string{"a.md"})
	if !strings.HasPrefix(got, "Sync: ") {
		t.Fatalf("Build did not generate a Sync subject: %q", got)
	}
	if !strings.Contains(got, "Changes:\na.md") {
		t.Fatalf("Build did not append the file list: %q", got)
	}
}
