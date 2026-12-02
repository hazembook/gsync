# Codebase map — gsync

> The map of the real code. Update it in the same commit that moves a package or
> changes an entry point.

## Entry point

```
cmd/gsync/main.go
  └─ cli.Parse(args)            internal/cli        kong grammar, mode, help/version
  └─ logx.New(stderr, ...)      internal/logx       leveled `[gsync] LEVEL:` lines
  └─ ui.New(canPrompt && ...)   internal/ui         huh prompts, disabled when piped
  └─ gsync.New(cfg, log, ui)    internal/gsync      orchestration
       └─ App.Run(ctx)          internal/gsync/app.go
```

## The run, in order

`App.Run` (`internal/gsync/app.go`):

1. Require `git`; resolve the target directory; if it is inside a work tree,
   move to the repository root (`git rev-parse --show-toplevel`).
2. New directory → `initNewRepo`: `git init -b main`, `core.quotePath=false`,
   initial commit, optional provider prompt, local-only notice.
3. Resolve the branch. Detached HEAD is an error (exit 1).
4. `-C` on an existing repo → `createRemotes` (`internal/gsync/providers.go`).
5. Resolve the primary remote: `-r`, else `origin`, else the first remote.
6. Run the mode's steps: commit → pull → push. `createFailed` starts the exit
   code at 1.
7. `Done.` or `Done with warnings/failures` (exit 0 or 1).

## Packages

| Package | Files | Responsibility | Tier |
|---|---|---|---|
| `cmd/gsync` | `main.go` | wiring only | 🟢 |
| `internal/cli` | `cli.go` | kong grammar, `-cp` normalisation, last-mode-wins, help/version | 🟡 |
| `internal/logx` | `logx.go` | one writer, levels, quiet/verbose, TTY colour | 🟢 |
| `internal/gitx` | `gitx.go` | `git -C` runner, env (`GIT_TERMINAL_PROMPT=0`, ssh BatchMode), captured stdout/stderr, context timeouts | 🔴 |
| `internal/remote` | `remote.go` | local vs network URL classification, `ls-remote` reachability | 🟡 |
| `internal/commitmsg` | `commitmsg.go` | subject + `Changes:` file list (pure) | 🟢 |
| `internal/ui` | `ui.go` | huh confirm/input/select; `Enabled` is false for `-y`/`-n`/pipes | 🟡 |
| `internal/gsync` | `app.go`, `steps.go`, `providers.go` | commit/pull/push, error classification, force-with-lease, gh/glab creation | 🔴 |

## Data flow: the three steps

**Commit** (`app.go: stepCommit`)
`git add -A` → `git status --porcelain` (nothing → return) → `git diff --cached
--name-only` → `commitmsg.Build(subject, files)` → `git commit -m`. The subject
is `-m`, else the `--prompt-message` answer, else `Sync: <timestamp>`.

**Pull** (`steps.go: stepPull`)
Reachability probe → `git pull --rebase --autostash <remote> <branch>`.
Output is classified: missing remote ref = first push (success); untracked
collision = `stash -u`, retry, `stash pop`; otherwise report the rebase/conflict
state. Every network call uses `netOpTimeout`.

**Push** (`steps.go: stepPush` → `pushOne`)
For every remote: probe → `git push <remote> <branch>`; retry `-u` on no
upstream; network/auth failures skip; divergence asks for
`--force-with-lease` (or uses `-f`) after a `fetch` to refresh the lease.

## Invariants to preserve

- Logs go to **stderr**; the tool never prints machine output to stdout.
- Exit codes: `0` all good, `1` partial/offline/rejected but local work safe,
  `2` usage/environment.
- `-y`, `-n`, `-q`, and non-TTY runs **never prompt**.
- Local remotes work with `--offline`; network remotes are skipped, not hung.
- Force is always `--force-with-lease`, never plain `--force`.

## The legacy path

`gsync` at the repo root is the bash v2 implementation, tagged `v2.0.0`. The
acceptance suite defaults to it; `GSYNC_BIN=... ./tests/run.sh` points the same
suite at `bin/gsync`. Keep both green until the Go binary replaces the script.

## Risk table

| Area | Risk | Why |
|---|---|---|
| `internal/gsync/steps.go` | 🔴 | decides whether local work is pushed, skipped, or force-overwritten |
| `internal/gitx/gitx.go` | 🔴 | every git call, timeout, and environment variable |
| `internal/remote/remote.go` | 🔴 | a wrong classification makes an offline run hit the network |
| `internal/gsync/providers.go` | 🟡 | creates remote repositories and pushes to them |
| `internal/ui/ui.go` | 🟡 | a prompt in a non-interactive run hangs automation |
| `internal/cli/cli.go` | 🟡 | exit codes and last-flag-wins |
| `internal/commitmsg`, `internal/logx`, `cmd/` | 🟢 | pure or wiring |
