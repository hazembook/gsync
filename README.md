# gsync

A provider-agnostic bash script to sync a local directory with any git remote repository.

## Origin

This script was created out of necessity. I wanted a direct script to manually commit notes I take on my phone using Obsidian with Termux. I was originally inspired by [nvim-notes](https://github.com/adibhanna/nvim-notes) by adibhanna, but needed a standalone script to use outside of the nvim-notes setup.

The main reason for creating this was issues with the git plugin on Obsidian for Android - it wasn't working reliably, so I needed a manual script I could run directly in Termux.

## Features

- Provider-agnostic: works with GitHub, GitLab, Bitbucket, or any git remote
- Multiple sync modes: commit-only, push-only, update-only, commit-push
- Push to all remotes
- Arabic/UTF-8 filename support
- Force-with-lease for safe force pushing
- Auto-detect current branch
- Smart untracked file collision handling
- Optional repo creation via `gh` (GitHub) or `glab` (GitLab)

## Usage

```bash
# Full sync (commit -> pull -> push)
./gsync [directory_path]

# Commit only
./gsync -c [directory_path]

# Push only
./gsync -p [directory_path]

# Update/pull only
./gsync -u [directory_path]

# Commit and push (skip pull)
./gsync -cp [directory_path]

# Specify remote for pull
./gsync -r origin [directory_path]
```

## Requirements

- `git` - required
- SSH key configured for your git provider (GitHub, GitLab, etc.)
  - Test GitHub: `ssh -T git@github.com`
  - Test GitLab: `ssh -T git@gitlab.com`

### Optional (for new repo setup)

- `gh` (GitHub CLI) - for creating GitHub repositories
- `glab` (GitLab CLI) - for creating GitLab repositories

If neither `gh` nor `glab` is available, you must add a remote manually before running the script.

## License

See [LICENSE](LICENSE) file.
