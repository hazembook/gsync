# gsync

A provider-agnostic bash script to sync a local directory with any git remote repository. Works offline.

## Origin

This script was created out of necessity. I wanted a direct script to manually commit notes I take on my phone using Obsidian with Termux. I was originally inspired by [nvim-notes](https://github.com/adibhanna/nvim-notes) by adibhanna, but needed a standalone script to use outside of the nvim-notes setup.

The main reason for creating this was issues with the git plugin on Obsidian for Android - it wasn't working reliably, so I needed a manual script I could run directly in Termux.

## Features (v2)

- Provider-agnostic: works with GitHub, GitLab, Bitbucket, or any git remote
- Multiple sync modes: commit-only, push-only, update-only, commit-push
- Push to all remotes simultaneously
- Arabic/UTF-8 filename support (`core.quotePath=false`)
- Force-with-lease for safe force pushing (never plain `--force`)
- Auto-detect current branch (no hardcoded `main`)
- Untracked-file collision handling via `stash -u` (safe, no data loss)
- Optional repo creation via `gh` / `glab` (network only, validated)
- Offline-capable: commit-only and local (`path`, `file://`) remotes work without internet
- Network remotes probed with 10s timeout; unreachable remotes skipped with warning, never hang or prompt
- Non-interactive (`-y`), dry-run (`-n`), offline (`--offline`), verbose/quiet flags
- First push to empty remote handled (pull skipped, push proceeds)

## Go rewrite

The tool is being ported to Go. The bash v2 implementation remains at `./gsync`
(tagged `v2.0.0`) and the Go implementation builds to `bin/gsync`:

```bash
make build        # bin/gsync
make test         # unit tests
make check        # vet + staticcheck + golangci-lint + race tests + ownership
make check-all    # plus the offline acceptance suite
```

The same acceptance suite runs against either binary:

```bash
./tests/run.sh                              # bash v2
GSYNC_BIN=./bin/gsync ./tests/run.sh        # Go
```

The Go binary adds two commit-message options:

```bash
# Replace the generated subject; the file list is still appended
./bin/gsync -m "Add meeting notes"

# Prompt for the subject interactively (disabled by -y/-n/pipes)
./bin/gsync --prompt-message
```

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

The generated subject can be replaced with `-m "your subject"` or prompted with
`--prompt-message`; the `Changes:` file list is always appended so a sync remains
traceable.

## Usage

```bash
# Full sync (commit -> pull -> push) - uses current directory
./gsync

# Full sync with specific directory (resolves to repo root)
./gsync /path/to/repo

# Commit only (never uses network, offline-safe)
./gsync -c

# Push only
./gsync -p

# Update/pull only
./gsync -u

# Commit and push (skip pull)
./gsync -cp

# Specify remote for pull
./gsync -r origin

# Force push diverged remotes (uses --force-with-lease)
./gsync -f

# Create remotes on available providers (requires network)
./gsync -C
./gsync -C --repo-name myrepo --visibility private --provider all --primary github

# Automation / offline
./gsync -y                    # never prompt (safe: skip on diverge)
./gsync -n                    # dry-run, change nothing
./gsync --offline             # skip network remotes, local work still runs
./gsync -v                    # debug output
./gsync -q                    # quiet (errors only)
```

Exit codes: `0` all ok, `1` partial failure (conflict/offline/rejected, local work safe), `2` usage error.

## Offline behavior

- `-c` / local commits: no network calls, no `gh`/`glab`/`jq` required.
- Local remotes (`/path/to/bare.git`, `./backup.git`, `file://...`): work with and without `--offline`.
- Network remotes (`ssh://`, `https://`, `git@host:...`): probed via `git ls-remote` with 10s timeout (`GIT_TERMINAL_PROMPT=0`, SSH `BatchMode`). Unreachable → warning + skip, exit 1, local commit preserved.
- `-C` (create remotes): requires network + `gh`/`glab` auth. With `--offline` or `-y` without `--repo-name`, it fails fast with a clear message instead of hanging.

Typical offline flows:

```bash
# phone / Termux, no signal: still commits locally
./gsync -c

# local USB / backup bare repo, no internet: fully syncs
git remote add backup /mnt/usb/notes.git
./gsync --offline
```

## Requirements

- `git` (>= 2.22 recommended) - required at runtime
- SSH key configured for your git provider (GitHub, GitLab, etc.)
  - Test GitHub: `ssh -T git@github.com`
  - Test GitLab: `ssh -T git@gitlab.com`

### Building the Go binary

- Go 1.27 or newer - required only to build; the resulting binary has no Go
  toolchain dependency.
- `gum` is **not** required: prompts are built in with `huh`.

### Optional (for remote creation only)

- `gh` (GitHub CLI) - for creating GitHub repositories
- `glab` (GitLab CLI) - for creating GitLab repositories
- `jq` - required only for GitLab lookup

If neither `gh` nor `glab` is available, add remotes manually (`git remote add ...`); core sync works offline without them.

## Testing

Offline-only suite, no internet needed (uses local bare repos + `file://`, TEST-NET IPs for negative cases):

```bash
./tests/run.sh                              # bash v2
GSYNC_BIN=./bin/gsync ./tests/run.sh        # Go binary
```

Covers: help/version/usage errors, new-repo init (empty + with files), UTF-8 commit, subdir arg, full sync to local bare, multi-remote push, update-only pull, autostash pull, untracked collision (no data loss), diverged push + force-with-lease, unreachable/offline fast-skip, detached HEAD, dry-run, `-C` guards, non-main branch, file list in message, `--offline` local sync, `file://` sync, `-r` selection.

Go gates (see `AGENTS.md`):

```bash
make test        # go test -race ./...
make check       # vet + staticcheck + golangci-lint + race + ownership
make check-all   # plus the acceptance suite
```

The bash implementation is also gated on:

```bash
bash -n gsync && shellcheck -S warning gsync tests/run.sh
```

## License

This project is licensed under the [Waqf 2.0](LICENSE) license.
