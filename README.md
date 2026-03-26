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
- Force-with-lease for safe force pushing
- Auto-detect current branch
- Smart untracked file collision handling
- Optional repo creation via `gh` (GitHub) or `glab` (GitLab)
- Create remotes on both GitHub and GitLab simultaneously
- Choose which remote to use as primary (origin)
- Automatic commit messages with timestamp and changed files list

## Commit Message Format

When gsync commits changes, it uses this format:
```
Sync: YYYY-MM-DD HH:MM:SS

Changes:
<file1>
<file2>
...
```

This helps track when syncs happened and what files changed.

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

## Requirements

- `git` - required
- SSH key configured for your git provider (GitHub, GitLab, etc.)
  - Test GitHub: `ssh -T git@github.com`
  - Test GitLab: `ssh -T git@gitlab.com`

### Optional (for remote creation)

- `gh` (GitHub CLI) - for creating GitHub repositories
- `glab` (GitLab CLI) - for creating GitLab repositories

If neither `gh` nor `glab` is available, you must add a remote manually before running the script.

## License

This project is licensed under the [Waqf 2.0](LICENSE) license.