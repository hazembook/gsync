// Package cli defines the gsync command-line interface.
package cli

import (
	"errors"
	"strings"

	"github.com/alecthomas/kong"
)

// Version is the gsync version reported by --version.
const Version = "3.0.0-dev"

// Mode is the sync mode selected on the command line. When several mode
// flags are given, the last one wins (matching the bash implementation).
type Mode int

const (
	ModeFull Mode = iota
	ModeCommit
	ModePush
	ModeUpdate
	ModeCommitPush
)

func (m Mode) String() string {
	switch m {
	case ModeCommit:
		return "commit"
	case ModePush:
		return "push"
	case ModeUpdate:
		return "update"
	case ModeCommitPush:
		return "commit-push"
	default:
		return "full"
	}
}

// DoCommit reports whether the mode commits local changes.
func (m Mode) DoCommit() bool {
	return m == ModeFull || m == ModeCommit || m == ModeCommitPush
}

// DoPull reports whether the mode pulls from the primary remote.
func (m Mode) DoPull() bool {
	return m == ModeFull || m == ModeUpdate
}

// DoPush reports whether the mode pushes to every remote.
func (m Mode) DoPush() bool {
	return m == ModeFull || m == ModePush || m == ModeCommitPush
}

// Config is the fully resolved runtime configuration.
type Config struct {
	Mode          Mode
	Directory     string
	Remote        string
	CreateRemotes bool
	RepoName      string
	Visibility    string
	Provider      string
	Primary       string
	Force         bool
	Yes           bool
	DryRun        bool
	Offline       bool
	Verbose       bool
	Quiet         bool
	NoColor       bool
	Message       string
	PromptMessage bool
}

// ErrHandled signals that kong already produced output (help/version) and the
// caller should exit with the returned code without printing anything else.
var ErrHandled = errors.New("command line handled")

// CLI is the kong grammar. Mode booleans are parsed for validation, but the
// effective mode is derived from the original argument order.
type CLI struct {
	CommitOnly bool `short:"c" help:"Only commit local changes (never uses network)."`
	PushOnly   bool `short:"p" help:"Push to all remotes (skip pull)."`
	UpdateOnly bool `short:"u" help:"Pull from primary remote only."`
	CommitPush bool `name:"commit-push" help:"Commit and push (skip pull)."`

	Remote        string `short:"r" help:"Remote to pull from (default: origin, else first)."`
	CreateRemotes bool   `short:"C" help:"Create remotes via gh/glab (requires network)."`
	RepoName      string `name:"repo-name" help:"Non-interactive repo name for -C."`
	Visibility    string `enum:"private,public" default:"private" help:"Visibility for -C."`
	Provider      string `enum:"github,gitlab,all" default:"all" help:"Provider for -C."`
	Primary       string `name:"primary" help:"Preferred primary remote for -C."`

	Force   bool `short:"f" help:"Force-push diverged remotes (--force-with-lease)."`
	Yes     bool `short:"y" help:"Non-interactive: never prompt (safe default: skip)."`
	DryRun  bool `short:"n" help:"Show what would happen, change nothing."`
	Offline bool `help:"Skip all network remotes; local work still runs."`
	Verbose bool `short:"v" help:"Debug output."`
	Quiet   bool `short:"q" help:"Only errors."`
	NoColor bool `name:"no-color" help:"Disable colors (output is plain by default)."`

	Message       string `short:"m" help:"Custom commit subject (file list is still appended)."`
	PromptMessage bool   `name:"prompt-message" help:"Prompt for a custom commit subject when committing."`

	Version kong.VersionFlag `help:"Print version."`

	Directory string `arg:"" optional:"" type:"path" help:"Optional directory inside (or as) the repo. Default: ."`
}

type exitSignal int

// normalize rewrites gsync's combined -cp shorthand into a long flag so kong
// can parse it. Everything after a bare -- is left untouched.
func normalize(args []string) []string {
	out := make([]string, 0, len(args))
	stopped := false
	for _, a := range args {
		if stopped {
			out = append(out, a)
			continue
		}
		if a == "--" {
			stopped = true
			out = append(out, a)
			continue
		}
		if a == "-cp" {
			out = append(out, "--commit-push")
			continue
		}
		out = append(out, a)
	}
	return out
}

// detectMode returns the last mode flag on the command line.
func detectMode(args []string) Mode {
	mode := ModeFull
	for _, a := range args {
		if a == "--" {
			break
		}
		switch a {
		case "-c", "--commit-only":
			mode = ModeCommit
		case "-p", "--push-only":
			mode = ModePush
		case "-u", "--update-only":
			mode = ModeUpdate
		case "-cp", "--commit-push":
			mode = ModeCommitPush
		}
	}
	return mode
}

// Parse parses args. When help or --version is requested, kong writes its
// output and Parse returns ErrHandled together with the exit code.
func Parse(args []string) (Config, int, error) {
	var c CLI

	parser, err := kong.New(&c,
		kong.Name("gsync"),
		kong.Description("A provider-agnostic git sync tool (offline-capable)."),
		kong.Vars{"version": "gsync " + Version},
		kong.Exit(func(code int) { panic(exitSignal(code)) }),
	)
	if err != nil {
		return Config{}, 0, err
	}

	handled := false
	exitCode := 0
	func() {
		defer func() {
			if r := recover(); r != nil {
				if sig, ok := r.(exitSignal); ok {
					exitCode = int(sig)
					handled = true
					return
				}
				panic(r)
			}
		}()
		_, err = parser.Parse(normalize(args))
	}()

	if handled {
		return Config{}, exitCode, ErrHandled
	}
	if err != nil {
		return Config{}, 0, err
	}

	cfg := Config{
		Mode:          detectMode(args),
		Directory:     c.Directory,
		Remote:        c.Remote,
		CreateRemotes: c.CreateRemotes,
		RepoName:      c.RepoName,
		Visibility:    c.Visibility,
		Provider:      c.Provider,
		Primary:       c.Primary,
		Force:         c.Force,
		Yes:           c.Yes,
		DryRun:        c.DryRun,
		Offline:       c.Offline,
		Verbose:       c.Verbose,
		Quiet:         c.Quiet,
		NoColor:       c.NoColor,
		Message:       c.Message,
		PromptMessage: c.PromptMessage,
	}
	if strings.TrimSpace(cfg.Directory) == "" {
		cfg.Directory = "."
	}
	return cfg, 0, nil
}
