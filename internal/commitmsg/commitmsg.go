// Package commitmsg builds gsync's commit messages.
package commitmsg

import (
	"fmt"
	"strings"
	"time"
)

// TimeLayout is the timestamp format used in generated subjects.
const TimeLayout = "2006-01-02 15:04:05"

// DefaultSubject returns "Sync: YYYY-MM-DD HH:MM:SS" for now.
func DefaultSubject(now time.Time) string {
	return "Sync: " + now.Format(TimeLayout)
}

// Build returns the full commit message. A custom subject replaces the
// generated one; the file list is always appended so syncs remain traceable.
func Build(subject string, files []string) string {
	if strings.TrimSpace(subject) == "" {
		subject = DefaultSubject(time.Now())
	}
	return fmt.Sprintf("%s\n\nChanges:\n%s", subject, strings.Join(files, "\n"))
}
