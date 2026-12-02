# AGENTS.md — gsync

> **Kit source:** playbooks v1.4.0 - adapted 2026-12-02 - re-apply with: make upgrade-kit
>
> This file is the project's own contract. The method lives in the playbooks kit
> (`docs/review-playbook.md`, `docs/test-discipline.md`); this file says what that
> method means here.

## The one question

> **If this broke on someone's phone at 3 AM, could you debug it without the AI?**

Everything below exists to make that answer "yes".

## What this project is

gsync syncs a local directory with any git remote. It was written for committing
Obsidian notes from a phone running Termux, so the offline path matters: `-c`
must commit without network, local (`path`, `file://`) remotes must sync without
internet, and network remotes must be probed with a timeout instead of hanging.
It is provider-agnostic (GitHub, GitLab, Codeberg, any git remote).

The repository is in a deliberate transition: `gsync` (the bash v2 script) is
tagged `v2.0.0` and remains the fallback; the Go implementation lives under
`cmd/` and `internal/` and is built to `bin/gsync`. Do not delete the bash
script until the Go binary reaches parity and a release tag exists.

## The stack

| Thing | Choice |
|---|---|
| Language | Go 1.27 |
| CLI | `github.com/alecthomas/kong` |
| Prompts | `charm.land/huh/v2` (bubbletea/lipgloss) |
| Git | the `git` CLI via `internal/gitx` — no libgit2, no shell |
| Tests | `go test -race`, plus `tests/run.sh` as the offline acceptance suite |
| Build | `make build` → `bin/gsync` |

## Tracking

- **One conventional commit = one reviewable change.** Use `feat(scope):`,
  `fix(scope):`, `test:`, `docs:`, `build:`, `refactor:`, `chore:`.
- Keep commits atomic: each one builds and passes the gates that apply to it.
- There is no issue tracker yet; the commit message and `docs/plan.md` are the
  record. If one is added, this section changes.

## The agent's rules

1. **One change = one small diff** (< ~400 lines). Split anything larger.
2. **State the plan before writing**: files touched, behaviour, the test.
3. **Every new rule gets a test that was seen failing first.** Show the failure.
4. **Every Go test is claimed by a row** in `docs/ownership-matrix.md`.
5. **Ask before creating a package.** The current package budget is the tree below.
6. **No decision lives only in a conversation.** Record it in `docs/decisions.md`.
7. **Preserve the bash behaviour** unless a change is deliberate and documented:
   exit codes `0`/`1`/`2`, logs on stderr, `-y`/`-n`/`-q` never prompt.
8. **Never make the network path hang.** Context timeouts are not optional.
9. **Deletion is a delivery.** Remove dead helpers instead of keeping them "just in case".
10. **Do not commit `bin/`** or any build output.

## The reading budget

| Tier | Where | How you read it |
|---|---|---|
| 🔴 | `internal/gsync/`, `internal/gitx/` | read every line — data safety, process and network |
| 🟡 | `internal/remote/`, `internal/cli/`, `internal/ui/` | read the diff |
| 🟢 | `internal/commitmsg/`, `internal/logx/`, `cmd/` | skip — pure or wiring |

`make size` prints the per-package LOC against this budget. It is a signal to
discuss, not a gate.

## The gates

- `make check` — `go vet`, `staticcheck`, `golangci-lint`, `go test -race`, and
  the ownership gate. The fast gate.
- `make check-all` — the above plus `tests/run.sh` against `bin/gsync`.
- `make test-bash` — the same acceptance suite against the legacy bash script.

All must be green before a commit that claims parity. **You never fix a gate
yourself** — you send it back with the failure output.

## Layout

```
cmd/gsync/            entrypoint; wires config, logger, prompts, app
internal/cli/         kong grammar, mode detection, version
internal/commitmsg/   commit message composition (pure)
internal/gitx/        git CLI wrapper; errors, timeouts, context
internal/gsync/       orchestration: commit, pull, push, providers
internal/logx/        leveled stderr logger
internal/remote/      local/network classification and reachability
internal/ui/          huh prompts; disabled when non-interactive
tests/run.sh          offline acceptance suite (bash + Go binaries)
gsync                 legacy bash v2 (tag v2.0.0)
docs/                 plan, decisions, map, playbook copies, ownership matrix
```

## Where to look first

- `docs/codebase-map.md` — the map, with the risk table
- `docs/decisions.md` — why the rewrite, kong, huh, and the commit-message rules
- `docs/plan.md` — the phased rewrite plan and what remains
- `docs/ownership-matrix.md` — rule → test → implementation → your column
