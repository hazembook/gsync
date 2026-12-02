package gsync

import (
	"context"
	"fmt"
	"regexp"
	"time"

	"github.com/hazembook/gsync/internal/remote"
)

var (
	reNoRemoteRef = regexp.MustCompile(`(?i)couldn't find remote ref|no such remote ref|remote ref .* does not exist|unknown revision|does not exist.*remote|empty.*remote|There is no tracking information|no tracking information`)
	reUntracked   = regexp.MustCompile(`(?i)untracked working tree files would be overwritten|would be overwritten by (merge|checkout)|untracked files`)
	reNetworkAuth = regexp.MustCompile(`(?i)could not resolve|connection timed out|network is unreachable|no route to host|could not read from remote|connection refused|authentication failed|permission denied|invalid username|terminal prompts disabled|could not connect`)
	reDiverged    = regexp.MustCompile(`(?i)non-fast-forward|fetch first|failed to push some refs|rejected.*fetch first|stale info|behind`)
	reNoUpstream  = regexp.MustCompile(`(?i)no upstream branch|has no upstream|set-upstream|use --set-upstream`)
)

// stepPull pulls the primary remote with rebase and autostash.
func (a *App) stepPull(ctx context.Context, remoteName, branch string) error {
	a.Log.Infof("--- Step: Pull (primary: %s/%s) ---", remoteName, branch)

	if a.Cfg.DryRun {
		a.Log.Infof("[dry-run] would: git pull --rebase --autostash %s %s", remoteName, branch)
		return nil
	}

	ok, url := a.reachable(ctx, remoteName)
	if !ok {
		if (remote.Classifier{BaseDir: a.Repo.Dir}).IsLocalURL(url) {
			a.Log.Warnf("Local remote '%s' unreachable (missing path?). Skipping pull.", remoteName)
		} else {
			a.Log.Warnf("Remote '%s' unreachable (offline or no network). Skipping pull.", remoteName)
			a.Log.Warnf("Your local commit is safe; retry with network or use -c for local-only.")
		}
		return errPartial
	}

	stdout, stderr, err := a.Repo.RunNet(ctx, netOpTimeout, "pull", "--rebase", "--autostash", remoteName, branch)
	a.writeGitOutput(stdout, stderr)
	if err == nil {
		a.Log.OKf("Pull successful.")
		return nil
	}
	out := stdout + stderr

	if reNoRemoteRef.MatchString(out) {
		a.Log.Infof("Remote branch '%s/%s' doesn't exist yet; nothing to pull (first push).", remoteName, branch)
		return nil
	}

	if reUntracked.MatchString(out) {
		a.Log.Warnf("Untracked files would be overwritten by pull; retrying with stash -u...")
		stashMsg := "gsync-autostash " + time.Now().Format("2006-01-02_15:04:05")
		if _, stashErr, sErr := a.Repo.RunNet(ctx, netOpTimeout, "stash", "push", "-u", "-m", stashMsg); sErr != nil {
			a.writeGitOutput("", stashErr)
			a.Log.Warnf("Nothing to stash or stash failed; cannot auto-fix.")
			a.Log.Errorf("Pull failed. Resolve manually.")
			return err
		}
		stdout2, stderr2, err2 := a.Repo.RunNet(ctx, netOpTimeout, "pull", "--rebase", "--autostash", remoteName, branch)
		if err2 == nil {
			a.writeGitOutput(stdout2, stderr2)
			popOut, popErr, pErr := a.Repo.RunNet(ctx, netOpTimeout, "stash", "pop")
			if pErr != nil {
				a.writeGitOutput(popOut, popErr)
				a.Log.Errorf("Pull succeeded but 'git stash pop' has conflicts. Resolve manually, then 'git rebase --continue' if needed.")
				return pErr
			}
			a.writeGitOutput(popOut, popErr)
			a.Log.OKf("Auto-fixed untracked-file collision.")
			return nil
		}
		a.writeGitOutput(stdout2, stderr2)
		_, _, _ = a.Repo.RunNet(ctx, netOpTimeout, "stash", "pop")
		a.Log.Errorf("Pull still failing after stash. Restored stash; resolve manually.")
		return err2
	}

	if a.Repo.RebaseInProgress(ctx) {
		a.Log.Errorf("Rebase conflicts detected. Resolve, then 'git rebase --continue' (or '--abort').")
	} else {
		a.Log.Errorf("Pull failed. Resolve manually (network/auth or conflict).")
	}
	return err
}

// stepPush pushes the current branch to every configured remote.
func (a *App) stepPush(ctx context.Context, branch string) error {
	a.Log.Infof("--- Step: Push (all remotes) ---")
	remotes, err := a.Repo.Remotes(ctx)
	if err != nil {
		a.Log.Errorf("Could not list remotes.")
		return err
	}
	if len(remotes) == 0 {
		a.Log.Infof("No remotes configured; skipping push (works offline).")
		return nil
	}

	ok, fail := 0, 0
	for _, name := range remotes {
		if a.pushOne(ctx, name, branch) {
			ok++
		} else {
			fail++
		}
	}
	a.Log.Infof("Push summary: %d ok, %d failed/skipped.", ok, fail)
	if fail > 0 {
		return errPartial
	}
	return nil
}

func (a *App) pushOne(ctx context.Context, remoteName, branch string) bool {
	if _, err := a.Repo.RemoteURL(ctx, remoteName); err != nil {
		a.Log.Warnf("Cannot get URL for remote '%s'; skipping.", remoteName)
		return false
	}

	if a.Cfg.DryRun {
		a.Log.Infof("[dry-run] would: git push %s %s", remoteName, branch)
		return true
	}

	ok, url := a.reachable(ctx, remoteName)
	if !ok {
		if (remote.Classifier{BaseDir: a.Repo.Dir}).IsLocalURL(url) {
			a.Log.Warnf("Local remote '%s' unreachable (%s); skipping.", remoteName, url)
		} else {
			a.Log.Warnf("Remote '%s' unreachable (offline?). Skipping push to it.", remoteName)
		}
		return false
	}

	a.Log.Infof("Pushing to '%s' / '%s'...", remoteName, branch)
	stdout, stderr, err := a.Repo.RunNet(ctx, netOpTimeout, "push", remoteName, branch)
	a.writeGitOutput(stdout, stderr)
	if err == nil {
		a.Log.OKf("Pushed to '%s'.", remoteName)
		return true
	}
	out := stdout + stderr

	if reNoUpstream.MatchString(out) {
		a.Log.Infof("No upstream for '%s'; retrying with -u...", remoteName)
		stdout, stderr, err = a.Repo.RunNet(ctx, netOpTimeout, "push", "-u", remoteName, branch)
		a.writeGitOutput(stdout, stderr)
		if err == nil {
			a.Log.OKf("Pushed to '%s' (upstream set).", remoteName)
			return true
		}
		out = stdout + stderr
	}

	if reNetworkAuth.MatchString(out) {
		a.Log.Warnf("Push to '%s' failed (network/auth). Skipping; will retry when online.", remoteName)
		return false
	}

	if reDiverged.MatchString(out) {
		a.Log.Warnf("Push to '%s' rejected (diverged).", remoteName)
		force := a.Cfg.Force
		if !force && a.UI.Enabled {
			force = a.UI.Confirm(fmt.Sprintf("Force-push to '%s' with --force-with-lease?", remoteName), false)
		}
		if force {
			a.Log.Warnf("Force-pushing to '%s' (--force-with-lease)...", remoteName)
			if err := a.forceWithLease(ctx, remoteName, branch); err != nil {
				a.Log.Errorf("Force-push to '%s' failed (remote has newer work).", remoteName)
				return false
			}
			a.Log.OKf("Force-push to '%s' complete.", remoteName)
			return true
		}
		a.Log.Infof("Skipping '%s' (use -f to force-with-lease).", remoteName)
		return false
	}

	a.Log.Warnf("Push to '%s' failed (see output above); skipping.", remoteName)
	return false
}

func (a *App) forceWithLease(ctx context.Context, remoteName, branch string) error {
	// Refresh the tracking ref first so --force-with-lease compares against
	// the remote's current state instead of failing with "stale info".
	_, _, _ = a.Repo.RunNet(ctx, netOpTimeout, "fetch", remoteName, branch)
	stdout, stderr, err := a.Repo.RunNet(ctx, netOpTimeout, "push", "--force-with-lease", remoteName, branch)
	a.writeGitOutput(stdout, stderr)
	return err
}

func (a *App) writeGitOutput(stdout, stderr string) {
	if stdout != "" {
		_, _ = fmt.Fprint(a.Stderr, stdout)
	}
	if stderr != "" {
		_, _ = fmt.Fprint(a.Stderr, stderr)
	}
}
