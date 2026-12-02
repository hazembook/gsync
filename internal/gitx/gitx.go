// Package gitx wraps the git CLI for gsync.
package gitx

import (
	"bytes"
	"context"
	"fmt"
	"os"
	"os/exec"
	"strings"
	"time"
)

// DefaultSSHCommand keeps ssh from prompting when the network is unavailable.
const DefaultSSHCommand = "ssh -o BatchMode=yes -o ConnectTimeout=10 -o StrictHostKeyChecking=accept-new"

// Repo runs git commands against a working directory.
type Repo struct {
	Dir string
}

// New returns a Repo rooted at dir.
func New(dir string) *Repo { return &Repo{Dir: dir} }

// Error carries the git invocation and its stderr.
type Error struct {
	Args   []string
	Stderr string
	Err    error
}

func (e *Error) Error() string {
	if e.Stderr != "" {
		return fmt.Sprintf("git %s: %v: %s", strings.Join(e.Args, " "), e.Err, strings.TrimSpace(e.Stderr))
	}
	return fmt.Sprintf("git %s: %v", strings.Join(e.Args, " "), e.Err)
}

func (e *Error) Unwrap() error { return e.Err }

func (r *Repo) env() []string {
	env := append(os.Environ(), "GIT_TERMINAL_PROMPT=0")
	if os.Getenv("GIT_SSH_COMMAND") == "" {
		env = append(env, "GIT_SSH_COMMAND="+DefaultSSHCommand)
	}
	return env
}

func (r *Repo) command(ctx context.Context, args ...string) *exec.Cmd {
	full := append([]string{"-C", r.Dir}, args...)
	cmd := exec.CommandContext(ctx, "git", full...)
	cmd.Env = r.env()
	return cmd
}

// Run executes git and returns captured stdout and stderr.
func (r *Repo) Run(ctx context.Context, args ...string) (string, string, error) {
	cmd := r.command(ctx, args...)
	var stdout, stderr bytes.Buffer
	cmd.Stdout = &stdout
	cmd.Stderr = &stderr
	err := cmd.Run()
	if err != nil {
		return stdout.String(), stderr.String(), &Error{Args: args, Stderr: stderr.String(), Err: err}
	}
	return stdout.String(), stderr.String(), nil
}

// Output executes git and returns stdout, failing on a non-zero exit.
func (r *Repo) Output(ctx context.Context, args ...string) (string, error) {
	out, _, err := r.Run(ctx, args...)
	return out, err
}

// RunNet executes a network git command under a timeout.
func (r *Repo) RunNet(ctx context.Context, timeout time.Duration, args ...string) (string, string, error) {
	cctx, cancel := context.WithTimeout(ctx, timeout)
	defer cancel()
	return r.Run(cctx, args...)
}

// IsWorkTree reports whether Dir is inside a git work tree.
func (r *Repo) IsWorkTree(ctx context.Context) bool {
	out, err := r.Output(ctx, "rev-parse", "--is-inside-work-tree")
	return err == nil && strings.TrimSpace(out) == "true"
}

// TopLevel returns the repository root.
func (r *Repo) TopLevel(ctx context.Context) (string, error) {
	out, err := r.Output(ctx, "rev-parse", "--show-toplevel")
	if err != nil {
		return "", err
	}
	return strings.TrimSpace(out), nil
}

// CurrentBranch returns the checked-out branch, or an error when detached.
func (r *Repo) CurrentBranch(ctx context.Context) (string, error) {
	if out, err := r.Output(ctx, "symbolic-ref", "--short", "-q", "HEAD"); err == nil {
		if b := strings.TrimSpace(out); b != "" {
			return b, nil
		}
	}
	if out, err := r.Output(ctx, "branch", "--show-current"); err == nil {
		if b := strings.TrimSpace(out); b != "" {
			return b, nil
		}
	}
	return "", fmt.Errorf("detached HEAD")
}

// HasHead reports whether the repository has at least one commit.
func (r *Repo) HasHead(ctx context.Context) bool {
	_, err := r.Output(ctx, "rev-parse", "--verify", "--quiet", "HEAD")
	return err == nil
}

// Init creates a repository with the requested initial branch.
func (r *Repo) Init(ctx context.Context, branch string) error {
	if _, _, err := r.Run(ctx, "init", "-b", branch); err == nil {
		return nil
	}
	if _, _, err := r.Run(ctx, "init"); err != nil {
		return err
	}
	_, _, _ = r.Run(ctx, "symbolic-ref", "HEAD", "refs/heads/"+branch)
	return nil
}

// SetQuotePathFalse keeps UTF-8 file names unescaped in git output.
func (r *Repo) SetQuotePathFalse(ctx context.Context) {
	_, _, _ = r.Run(ctx, "config", "core.quotePath", "false")
}

// AddAll stages every change.
func (r *Repo) AddAll(ctx context.Context) error {
	_, _, err := r.Run(ctx, "add", "-A")
	return err
}

// StatusPorcelain returns the short status output.
func (r *Repo) StatusPorcelain(ctx context.Context) (string, error) {
	return r.Output(ctx, "status", "--porcelain")
}

// StagedFiles lists the files staged for the next commit.
func (r *Repo) StagedFiles(ctx context.Context) ([]string, error) {
	out, err := r.Output(ctx, "diff", "--cached", "--name-only")
	if err != nil {
		return nil, err
	}
	return splitLines(out), nil
}

// Commit creates a commit with the given message.
func (r *Repo) Commit(ctx context.Context, message string) error {
	_, _, err := r.Run(ctx, "commit", "-m", message)
	return err
}

// Remotes lists configured remotes.
func (r *Repo) Remotes(ctx context.Context) ([]string, error) {
	out, err := r.Output(ctx, "remote")
	if err != nil {
		return nil, err
	}
	return splitLines(out), nil
}

// RemoteURL returns a remote's URL.
func (r *Repo) RemoteURL(ctx context.Context, name string) (string, error) {
	out, err := r.Output(ctx, "remote", "get-url", name)
	if err != nil {
		return "", err
	}
	return strings.TrimSpace(out), nil
}

// RemoteExists reports whether a remote is configured.
func (r *Repo) RemoteExists(ctx context.Context, name string) bool {
	_, err := r.Output(ctx, "remote", "get-url", name)
	return err == nil
}

// AddRemote adds a remote.
func (r *Repo) AddRemote(ctx context.Context, name, url string) error {
	_, _, err := r.Run(ctx, "remote", "add", name, url)
	return err
}

// RebaseInProgress reports whether a rebase is mid-flight.
func (r *Repo) RebaseInProgress(ctx context.Context) bool {
	out, err := r.Output(ctx, "rev-parse", "--git-dir")
	if err != nil {
		return false
	}
	gitDir := strings.TrimSpace(out)
	for _, name := range []string{"rebase-merge", "rebase-apply"} {
		if fi, err := os.Stat(gitDir + "/" + name); err == nil && fi.IsDir() {
			return true
		}
	}
	return false
}

func splitLines(s string) []string {
	var out []string
	for _, line := range strings.Split(s, "\n") {
		line = strings.TrimSpace(line)
		if line != "" {
			out = append(out, line)
		}
	}
	return out
}
