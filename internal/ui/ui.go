// Package ui provides interactive prompts backed by huh.
package ui

import (
	"os"

	"charm.land/huh/v2"
)

// Prompter wraps huh. Enabled must be false for non-interactive runs.
type Prompter struct {
	Enabled bool
}

// New returns a Prompter that only prompts when enabled.
func New(enabled bool) *Prompter { return &Prompter{Enabled: enabled} }

// CanPrompt reports whether both stdin and stdout are terminals.
func CanPrompt() bool { return isTerminal(os.Stdin) && isTerminal(os.Stdout) }

func isTerminal(f *os.File) bool {
	fi, err := f.Stat()
	if err != nil {
		return false
	}
	return fi.Mode()&os.ModeCharDevice != 0
}

// Confirm asks a yes/no question. Aborts and non-interactive runs return the
// safe default (false unless defaultYes is set).
func (p *Prompter) Confirm(title string, defaultYes bool) bool {
	if !p.Enabled {
		return defaultYes
	}
	value := defaultYes
	if err := huh.NewConfirm().Title(title).Value(&value).Run(); err != nil {
		return defaultYes
	}
	return value
}

// Input asks for a single line, pre-filled with value. The bool is false when
// the prompt was skipped or aborted.
func (p *Prompter) Input(title, value string) (string, bool) {
	if !p.Enabled {
		return "", false
	}
	result := value
	if err := huh.NewInput().Title(title).Value(&result).Run(); err != nil {
		return "", false
	}
	return result, true
}

// Select asks the user to pick one option. The bool is false when skipped.
func (p *Prompter) Select(title string, options []string) (string, bool) {
	if !p.Enabled || len(options) == 0 {
		return "", false
	}
	value := options[0]
	if err := huh.NewSelect[string]().
		Title(title).
		Options(huh.NewOptions(options...)...).
		Value(&value).
		Run(); err != nil {
		return "", false
	}
	return value, true
}
