// Package gsync orchestrates gsync's sync steps.
package gsync

import (
	"context"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"strings"
	"time"

	"github.com/hazembook/gsync/internal/cli"
	"github.com/hazembook/gsync/internal/commitmsg"
	"github.com/hazembook/gsync/internal/gitx"
	"github.com/hazembook/gsync/internal/logx"
	"github.com/hazembook/gsync/internal/remote"
	"github.com/hazembook/gsync/internal/ui"
)

const (
	netCheckTimeout = 10 * time.Second
	netOpTimeout    = 60 * time.Second
)

var errPartial = errors.New("partial failure")

// App holds the resolved configuration and dependencies for one run.
type App struct {
	Cfg    cli.Config
	Log    *logx.Logger
	UI     *ui.Prompter
	Repo   *gitx.Repo
	Stdout *os.File
	Stderr *os.File
}

// New builds an App.
func New(cfg cli.Config, log *logx.Logger, prompter *ui.Prompter) *App {
	return &App{Cfg: cfg, Log: log, UI: prompter, Stdout: os.Stdout, Stderr: os.Stderr}
}

// Run executes the requested mode and returns the process exit code.
func (a *App) Run(ctx context.Context) int {
	if _, err := exec.LookPath("git"); err != nil {
		a.Log.Errorf("git is not installed.")
		return 2
	}

	dir := a.Cfg.Directory
	fi, err := os.Stat(dir)
	if err != nil || !fi.IsDir() {
		a.Log.Errorf("Directory '%s' not found.", dir)
		return 2
	}

	a.Repo = gitx.New(dir)
	isNew := false
	if a.Repo.IsWorkTree(ctx) {
		top, err := a.Repo.TopLevel(ctx)
		if err != nil {
			a.Log.Errorf("Cannot find repo top level.")
			return 1
		}
		a.Repo.Dir = top
	} else {
		isNew = true
	}

	if a.Cfg.Offline && (a.Cfg.Mode.DoPull() || a.Cfg.Mode.DoPush()) {
		a.Log.Infof("--offline: network steps will be skipped; local commit still runs.")
	}

	createFailed := false
	if isNew {
		if a.initNewRepo(ctx) {
			createFailed = true
		}
	}

	branch, err := a.Repo.CurrentBranch(ctx)
	if err != nil {
		a.Log.Errorf("Detached HEAD. Checkout a branch first (git checkout <branch>).")
		return 1
	}
	a.Log.Debugf("branch=%s mode=%s dir=%s", branch, a.Cfg.Mode, a.Repo.Dir)

	if a.Cfg.CreateRemotes && !isNew {
		if err := a.createRemotes(ctx, branch); err != nil {
			a.Log.Warnf("Remote creation incomplete.")
			createFailed = true
		}
	}

	primary := ""
	if a.Cfg.Remote != "" {
		if !a.Repo.RemoteExists(ctx, a.Cfg.Remote) {
			a.Log.Errorf("Remote '%s' not found.", a.Cfg.Remote)
			return 2
		}
		primary = a.Cfg.Remote
	} else if a.Repo.RemoteExists(ctx, "origin") {
		primary = "origin"
	} else if remotes, err := a.Repo.Remotes(ctx); err == nil && len(remotes) > 0 {
		primary = remotes[0]
	}

	if primary == "" && (a.Cfg.Mode.DoPull() || a.Cfg.Mode.DoPush()) {
		a.Log.Infof("No remotes configured; pull/push skipped (commit still works offline).")
	}

	rc := 0
	if createFailed {
		rc = 1
	}
	if a.Cfg.Mode.DoCommit() {
		if err := a.stepCommit(ctx); err != nil {
			rc = 1
		}
	}
	if a.Cfg.Mode.DoPull() && primary != "" {
		if err := a.stepPull(ctx, primary, branch); err != nil {
			rc = 1
		}
	}
	if a.Cfg.Mode.DoPush() {
		if err := a.stepPush(ctx, branch); err != nil {
			rc = 1
		}
	}

	if rc == 0 {
		a.Log.OKf("Done.")
	} else {
		a.Log.Warnf("Done with warnings/failures (local work is safe). See messages above.")
	}
	return rc
}

// initNewRepo initializes a repository and creates the initial commit. It
// returns true when a failure occurred.
func (a *App) initNewRepo(ctx context.Context) bool {
	a.Log.Infof("Initializing new git repository...")
	if a.Cfg.DryRun {
		a.Log.Infof("[dry-run] would: git init -b main && git add -A && git commit")
		return false
	}
	if err := a.Repo.Init(ctx, "main"); err != nil {
		a.Log.Errorf("git init failed.")
		return true
	}
	a.Repo.SetQuotePathFalse(ctx)

	entries, err := os.ReadDir(a.Repo.Dir)
	if err == nil && len(entries) == 0 {
		a.Log.Infof("Empty directory: initialized with no commits yet (works offline).")
	} else {
		if err := a.Repo.AddAll(ctx); err != nil {
			a.Log.Errorf("git add failed.")
			return true
		}
		status, err := a.Repo.StatusPorcelain(ctx)
		if err != nil {
			a.Log.Errorf("git status failed.")
			return true
		}
		if strings.TrimSpace(status) != "" {
			if err := a.Repo.Commit(ctx, "Initial commit"); err != nil {
				a.Log.Errorf("Initial commit failed. Set identity first:")
				a.Log.Errorf("  git config user.name 'Your Name' && git config user.email 'you@example.com'")
				return true
			}
			a.Log.OKf("Initial commit created.")
		} else {
			a.Log.Infof("Nothing to commit after init.")
		}
	}

	if !a.Cfg.CreateRemotes && !a.Cfg.DryRun && !a.Cfg.Offline && a.UI.Enabled && hasProviderCLI() {
		a.Log.Infof("No remotes yet. Create remote repositories on GitHub/GitLab?")
		if a.UI.Confirm("Create remotes now?", false) {
			a.Cfg.CreateRemotes = true
		}
	}
	if a.Cfg.CreateRemotes {
		if err := a.createRemotes(ctx, "main"); err != nil {
			return true
		}
	}
	if remotes, err := a.Repo.Remotes(ctx); err == nil && len(remotes) == 0 {
		a.Log.Infof("No remotes configured; continuing local-only (offline OK).")
	}
	return false
}

// stepCommit stages and commits local changes.
func (a *App) stepCommit(ctx context.Context) error {
	a.Log.Infof("--- Step: Commit ---")
	a.Repo.SetQuotePathFalse(ctx)

	if a.Cfg.DryRun {
		a.Log.Infof("[dry-run] would: git add -A && git commit (if changes)")
		if out, err := a.Repo.Output(ctx, "status", "--short", "--branch"); err == nil {
			_, _ = fmt.Fprint(a.Stderr, out)
		}
		return nil
	}

	if err := a.Repo.AddAll(ctx); err != nil {
		a.Log.Errorf("git add failed.")
		return err
	}
	status, err := a.Repo.StatusPorcelain(ctx)
	if err != nil {
		a.Log.Errorf("git status failed.")
		return err
	}
	if strings.TrimSpace(status) == "" {
		a.Log.Infof("No local changes to commit.")
		return nil
	}

	files, err := a.Repo.StagedFiles(ctx)
	if err != nil {
		a.Log.Warnf("Could not list staged files; committing without a file list.")
	}

	subject := a.Cfg.Message
	if a.Cfg.PromptMessage {
		if a.UI.Enabled {
			generated := commitmsg.DefaultSubject(time.Now())
			if value, ok := a.UI.Input("Commit message", generated); ok && strings.TrimSpace(value) != "" {
				subject = value
			}
		} else {
			a.Log.Warnf("--prompt-message ignored: no interactive terminal.")
		}
	}

	message := commitmsg.Build(subject, files)
	if err := a.Repo.Commit(ctx, message); err != nil {
		a.Log.Errorf("git commit failed. Check user.name/user.email (git config user.name ...).")
		return err
	}
	a.Log.OKf("Local changes committed.")
	return nil
}

// createRemotes is implemented in providers.go.

func hasProviderCLI() bool {
	if _, err := exec.LookPath("gh"); err == nil {
		return true
	}
	if _, err := exec.LookPath("glab"); err == nil {
		return true
	}
	return false
}

// reachable reports whether a remote can be contacted, logging the reason.
func (a *App) reachable(ctx context.Context, name string) (bool, string) {
	ok, url := remote.Reachable(ctx, a.Repo, name, netCheckTimeout, a.Cfg.Offline)
	return ok, url
}
