// Package remote classifies git remote URLs and probes reachability.
package remote

import (
	"context"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"time"

	"github.com/hazembook/gsync/internal/gitx"
)

var (
	scpLike       = regexp.MustCompile(`^[A-Za-z0-9._-]+@[^:]+:.*`)
	networkScheme = regexp.MustCompile(`^(ssh|https?|git|ftp|ftps)://`)
)

// Classifier resolves relative remote paths against a repository root.
type Classifier struct {
	BaseDir string
}

// IsLocalURL reports whether a remote URL needs no network.
func (c Classifier) IsLocalURL(url string) bool {
	switch {
	case strings.HasPrefix(url, "file://"):
		return true
	case scpLike.MatchString(url):
		return false
	case networkScheme.MatchString(url):
		return false
	case strings.HasPrefix(url, "/"),
		strings.HasPrefix(url, "./"),
		strings.HasPrefix(url, "../"),
		strings.HasPrefix(url, "~"):
		return true
	case c.exists(url), c.exists(url + ".git"):
		return true
	case !strings.Contains(url, ":"):
		return true
	}
	return false
}

func (c Classifier) exists(path string) bool {
	if strings.HasPrefix(path, "~") {
		home, err := os.UserHomeDir()
		if err != nil {
			return false
		}
		path = filepath.Join(home, strings.TrimPrefix(path, "~"))
	}
	if !filepath.IsAbs(path) {
		path = filepath.Join(c.BaseDir, path)
	}
	_, err := os.Stat(path)
	return err == nil
}

// Reachable probes a remote. Local remotes always succeed; network remotes
// are checked with git ls-remote under timeout. Offline treats them as down.
func Reachable(ctx context.Context, repo *gitx.Repo, name string, timeout time.Duration, offline bool) (bool, string) {
	url, err := repo.RemoteURL(ctx, name)
	if err != nil {
		return false, ""
	}
	c := Classifier{BaseDir: repo.Dir}
	if c.IsLocalURL(url) {
		return true, url
	}
	if offline {
		return false, url
	}
	cctx, cancel := context.WithTimeout(ctx, timeout)
	defer cancel()
	_, _, err = repo.Run(cctx, "ls-remote", "--heads", name, "HEAD")
	return err == nil, url
}
