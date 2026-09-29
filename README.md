# gsync

A provider-agnostic bash script to sync a local directory with any git remote repository.

## Origin

This script was created out of necessity. I wanted a direct script to manually commit notes I take on my phone using Obsidian with Termux. I was originally inspired by [nvim-notes](https://github.com/adibhanna/nvim-notes) by adibhanna, but needed a standalone script to use outside of the nvim-notes setup.

The main reason for creating this was issues with the git plugin on Obsidian for Android - it wasn't working reliably, so I needed a manual script I could run directly in Termux.

## Features

- Provider-agnostic: works with GitHub, GitLab, Bitbucket, or any git remote
- Multiple sync modes: commit-only, push-only, update-only, commit-push
- Push to all remotes simultaneously
- Arabic/UTF-8 filename support
- Force-with-lease for safe force pushing (only offered when the remote really diverged)
- Auto-detect current branch, including `master` repositories
- Smart untracked file collision handling: both versions are kept
- Optional repo creation via `gh` (GitHub) or `glab` (GitLab)
- Create remotes on both GitHub and GitLab simultaneously
- Choose which remote to use as primary (origin)
- Automatic commit messages with timestamp and changed files list
- Meaningful exit codes, safe to use from cron, CI, or other scripts

## Exit codes

| Code | Meaning                                                              |
| ---- | -------------------------------------------------------------------- |
| `0`  | Success — every requested step completed or was legitimately skipped  |
| `1`  | A git step (commit / pull / push) failed and needs your attention     |
| `2`  | Usage or environment error (bad option, no git, no remotes, ...)     |

`✅ Done.` is only printed when the whole sync succeeded; otherwise gsync prints
`❌ Done with errors.` and exits with `1`.

## What gsync does about the tricky cases

- **Diverged remotes**: a rejected push reports how many commits each side has.
  Force push (`-f` or an interactive confirmation) is offered only for a real
  divergence. If the remote is simply ahead of you, gsync tells you to run
  `gsync -u` instead — it will never rewind a remote you have not updated from.
- **Untracked file collisions**: if a file exists locally (untracked) and the
  remote adds it too, your copy is moved to `<file>.gsync-bak` and the pulled
  version takes its place, so nothing is lost.
- **Conflicts**: gsync refuses to run while a merge/rebase is in progress or
  while conflict markers are still in the worktree, and tells you exactly what
  to run (`git rebase --continue`, `git rebase --abort`, ...).
- **Pull before push**: a failed pull aborts the run — pushing on top of a
  broken pull is never attempted.
- **Uncommitted changes**: pulls use `--autostash`, and if git cannot re-apply
  your stashed changes afterwards (it exits 0 in that case!), gsync reports it
  instead of claiming success.

## Commit Message Format

When gsync commits changes, it uses this format:
```
Sync: YYYY-MM-DD HH:MM:SS

Changes:
<file1>
<file2>
...
```

The file list is capped at 100 entries (with an `... and N more file(s)` line)
for very large commits. This helps track when syncs happened and what files
changed.

## Usage

```bash
# Full sync (commit -> pull -> push) - uses current directory
./gsync

# Full sync with specific directory
./gsync /path/to/repo

# Commit only
./gsync -c

# Push only
./gsync -p

# Update/pull only
./gsync -u

# Commit and push (skip pull)
./gsync -cp

# Specify remote for pull
./gsync -r origin

# Force push to all remotes (uses --force-with-lease)
./gsync -f

# Create remotes on available providers (GitHub/GitLab)
./gsync -C
```

### Non-interactive use

When stdin is not a terminal (cron, CI, a pipe), gsync never prompts: it uses
safe defaults, skips optional questions such as creating remotes, and reports
what it skipped. Combine that with the exit codes above to get notified when a
sync did not fully succeed.

## Requirements

- `bash` 3.2 or newer (macOS' stock bash is fine)
- `git` 2.14 or newer - required
- SSH key configured for your git provider (GitHub, GitLab, etc.)
  - Test GitHub: `ssh -T git@github.com`
  - Test GitLab: `ssh -T git@gitlab.com`

### Optional (for remote creation)

- `gh` (GitHub CLI) - for creating GitHub repositories
- `glab` (GitLab CLI) - for creating GitLab repositories
- `jq` - only needed to read back the GitLab repository URL

If neither `gh` nor `glab` is available, you must add a remote manually before running the script.

## Tests

```bash
tests/run.sh             # run everything
tests/run.sh pull        # only tests whose name contains "pull"
```

The suite runs entirely offline against local temporary repositories (no
network, no `gh`/`glab`, no changes outside a temp directory) and finishes with
a `shellcheck` gate, so `tests/run.sh` failing means something is genuinely
broken.

## License

This project is licensed under the [Waqf 2.0](LICENSE) license.
