package gsync

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"
)

var repoNamePattern = regexp.MustCompile(`^[A-Za-z0-9._-]+$`)

func sanitizeRepoName(name string) string { return strings.TrimSpace(name) }

func validRepoName(name string) bool { return repoNamePattern.MatchString(name) }

type glabRepo struct {
	SSHURLToRepo string `json:"ssh_url_to_repo"`
}

// createRemotes creates provider repositories and attaches them as remotes.
func (a *App) createRemotes(ctx context.Context, branch string) error {
	if a.Cfg.Offline {
		a.Log.Warnf("-C requested but --offline given; skipping remote creation (needs network).")
		return errPartial
	}
	if a.Cfg.DryRun {
		a.Log.Infof("[dry-run] would create remotes (provider=%s, visibility=%s).", a.Cfg.Provider, a.Cfg.Visibility)
		return nil
	}

	repoName := a.Cfg.RepoName
	if repoName == "" {
		if !a.UI.Enabled {
			a.Log.Errorf("Non-interactive shell: pass --repo-name NAME with -C (or run interactively).")
			return errPartial
		}
		defaultName := filepath.Base(a.Repo.Dir)
		value, ok := a.UI.Input(fmt.Sprintf("Repository name (default: %s)", defaultName), defaultName)
		if !ok || strings.TrimSpace(value) == "" {
			value = defaultName
		}
		repoName = value
	}
	repoName = sanitizeRepoName(repoName)
	if !validRepoName(repoName) {
		a.Log.Errorf("Invalid repo name '%s' (allowed: A-Z a-z 0-9 . _ -).", repoName)
		return errPartial
	}

	hasGH := a.providerAuthed(ctx, "gh")
	hasGL := a.providerAuthed(ctx, "glab")
	if !hasGH && !hasGL {
		a.Log.Errorf("No authenticated gh/glab found. Run 'gh auth login' or 'glab auth login', or add remotes manually.")
		return errPartial
	}

	wantGH := a.Cfg.Provider == "github" || a.Cfg.Provider == "all"
	wantGL := a.Cfg.Provider == "gitlab" || a.Cfg.Provider == "all"
	if wantGH && !hasGH {
		a.Log.Warnf("GitHub requested but gh not authenticated; skipping GitHub.")
		wantGH = false
	}
	if wantGL && !hasGL {
		a.Log.Warnf("GitLab requested but glab not authenticated; skipping GitLab.")
		wantGL = false
	}
	if !wantGH && !wantGL {
		return errPartial
	}

	primary := a.choosePrimary(wantGH, wantGL)

	created := 0
	if wantGH {
		n, err := a.createGitHub(ctx, repoName, primary, branch)
		if err != nil {
			a.Log.Warnf("GitHub remote creation failed: %v", err)
		} else {
			created += n
		}
	}
	if wantGL {
		n, err := a.createGitLab(ctx, repoName, primary, branch)
		if err != nil {
			a.Log.Warnf("GitLab remote creation failed: %v", err)
		} else {
			created += n
		}
	}

	if created > 0 {
		if a.Repo.RemoteExists(ctx, "origin") && branch != "" {
			_, _, _ = a.Repo.Run(ctx, "branch", "--set-upstream-to=origin/"+branch, branch)
		}
		a.Log.OKf("Remote setup done (%d provider(s)).", created)
		return nil
	}
	a.Log.Warnf("No remotes were created.")
	return errPartial
}

func (a *App) choosePrimary(wantGH, wantGL bool) string {
	switch a.Cfg.Primary {
	case "github":
		return "github"
	case "gitlab":
		return "gitlab"
	case "origin":
		if wantGH {
			return "github"
		}
		if wantGL {
			return "gitlab"
		}
	case "":
		if wantGH && wantGL {
			if a.UI.Enabled {
				if choice, ok := a.UI.Select("Which provider should own 'origin' (primary)?", []string{"GitHub", "GitLab"}); ok && strings.EqualFold(choice, "GitLab") {
					return "gitlab"
				}
			}
			return "github"
		}
		if wantGH {
			return "github"
		}
		return "gitlab"
	default:
		a.Log.Warnf("Unknown --primary '%s'; ignoring.", a.Cfg.Primary)
	}
	if wantGH {
		return "github"
	}
	return "gitlab"
}

func (a *App) providerAuthed(ctx context.Context, name string) bool {
	if _, err := exec.LookPath(name); err != nil {
		return false
	}
	cmd := exec.CommandContext(ctx, name, "auth", "status")
	cmd.Dir = a.Repo.Dir
	return cmd.Run() == nil
}

func (a *App) runProvider(ctx context.Context, name string, args ...string) (string, error) {
	cmd := exec.CommandContext(ctx, name, args...)
	cmd.Dir = a.Repo.Dir
	cmd.Env = append(os.Environ(), "GITLAB_CLI_TERMINAL_PROMPT=0")
	out, err := cmd.CombinedOutput()
	return string(out), err
}

func (a *App) remoteMatches(ctx context.Context, name, needle string) bool {
	url, err := a.Repo.RemoteURL(ctx, name)
	return err == nil && strings.Contains(url, needle)
}

func (a *App) hasProviderRemote(ctx context.Context, needle string) bool {
	remotes, err := a.Repo.Remotes(ctx)
	if err != nil {
		return false
	}
	for _, name := range remotes {
		if a.remoteMatches(ctx, name, needle) {
			return true
		}
	}
	return false
}

func (a *App) createGitHub(ctx context.Context, repoName, primary, branch string) (int, error) {
	remoteName := "github"
	if primary == "github" {
		remoteName = "origin"
	}
	if a.remoteMatches(ctx, remoteName, "github.com") {
		a.Log.Infof("GitHub remote '%s' already exists.", remoteName)
		return 1, nil
	}
	if a.Repo.RemoteExists(ctx, remoteName) {
		remoteName = "github"
		if a.remoteMatches(ctx, remoteName, "github.com") {
			a.Log.Infof("GitHub remote '%s' already exists.", remoteName)
			return 1, nil
		}
	}
	if a.hasProviderRemote(ctx, "github.com") {
		a.Log.Infof("GitHub remote already configured under another name.")
		return 1, nil
	}

	url := ""
	if out, err := a.runProvider(ctx, "gh", "api", "user", "--jq", ".login"); err == nil {
		owner := strings.TrimSpace(out)
		if owner != "" {
			full := owner + "/" + repoName
			if view, err := a.runProvider(ctx, "gh", "repo", "view", full, "--json", "sshUrl", "--jq", ".sshUrl"); err == nil {
				url = strings.TrimSpace(view)
				a.Log.Infof("GitHub repo %s already exists; attaching.", full)
			}
		}
	}

	if url == "" {
		visibility := "--private"
		if a.Cfg.Visibility == "public" {
			visibility = "--public"
		}
		a.Log.Infof("Creating GitHub repository '%s' (%s)...", repoName, a.Cfg.Visibility)
		if out, err := a.runProvider(ctx, "gh", "repo", "create", repoName, visibility, "--source=.", "--remote="+remoteName); err != nil {
			return 0, fmt.Errorf("%s", strings.TrimSpace(out))
		}
		url, _ = a.Repo.RemoteURL(ctx, remoteName)
	}

	if url == "" {
		return 0, fmt.Errorf("could not determine SSH URL")
	}
	if !a.Repo.RemoteExists(ctx, remoteName) {
		if err := a.Repo.AddRemote(ctx, remoteName, url); err != nil {
			return 0, err
		}
	}
	a.pushInitial(ctx, remoteName, branch)
	a.Log.OKf("GitHub remote '%s' ready.", remoteName)
	return 1, nil
}

func (a *App) createGitLab(ctx context.Context, repoName, primary, branch string) (int, error) {
	remoteName := "gitlab"
	if primary == "gitlab" {
		remoteName = "origin"
	}
	if a.remoteMatches(ctx, remoteName, "gitlab.com") {
		a.Log.Infof("GitLab remote '%s' already exists.", remoteName)
		return 1, nil
	}
	if a.Repo.RemoteExists(ctx, remoteName) {
		remoteName = "gitlab"
		if a.remoteMatches(ctx, remoteName, "gitlab.com") {
			a.Log.Infof("GitLab remote '%s' already exists.", remoteName)
			return 1, nil
		}
	}
	if a.hasProviderRemote(ctx, "gitlab.com") {
		a.Log.Infof("GitLab remote already configured under another name.")
		return 1, nil
	}

	url := a.glabView(ctx, repoName)
	if url != "" {
		a.Log.Infof("GitLab repo already exists; attaching.")
	} else {
		visibility := "--private"
		if a.Cfg.Visibility == "public" {
			visibility = "--public"
		}
		a.Log.Infof("Creating GitLab repository '%s'...", repoName)
		if out, err := a.runProvider(ctx, "glab", "repo", "create", repoName, visibility); err != nil {
			return 0, fmt.Errorf("%s", strings.TrimSpace(out))
		}
		url = a.glabView(ctx, repoName)
	}

	if url == "" {
		return 0, fmt.Errorf("could not determine GitLab SSH URL")
	}
	if !a.Repo.RemoteExists(ctx, remoteName) {
		if err := a.Repo.AddRemote(ctx, remoteName, url); err != nil {
			return 0, err
		}
	}
	a.pushInitial(ctx, remoteName, branch)
	a.Log.OKf("GitLab remote '%s' ready.", remoteName)
	return 1, nil
}

func (a *App) glabView(ctx context.Context, repoName string) string {
	out, err := a.runProvider(ctx, "glab", "repo", "view", repoName, "-F", "json")
	if err != nil {
		return ""
	}
	var repo glabRepo
	if json.Unmarshal([]byte(out), &repo) != nil {
		return ""
	}
	return repo.SSHURLToRepo
}

func (a *App) pushInitial(ctx context.Context, remoteName, branch string) {
	if branch == "" {
		return
	}
	if _, stderr, err := a.Repo.RunNet(ctx, netOpTimeout, "push", "-u", remoteName, branch); err != nil {
		a.writeGitOutput("", stderr)
		a.Log.Warnf("Initial push to '%s' failed (retry later with network).", remoteName)
	}
}
