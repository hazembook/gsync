# Plan — the Go rewrite

> The plan lives in git, not in an agent's head. Update the status column in the
> commit that changes it.

## Phases

| Phase | Scope | Status |
|---|---|---|
| 0 | Merge the bash v2 rewrite to `main`, tag `v2.0.0`, archive the `rewrite/v2` trial, branch `rewrite/go`. | done |
| 1 | Go module, kong CLI, leveled logger, git wrapper, unit tests. | done |
| 2 | Sync core: commit, pull (rebase/autostash), push (all remotes), remote classification, reachability timeouts, dry-run/quiet/verbose, offline. | done |
| 3 | Provider creation (`-C`): gh/glab auth checks, repo name/visibility/provider/primary, attach or create, initial push. | done |
| 4 | Prompts and commit messages: huh confirm/input/select, `-m`, `--prompt-message`, non-interactive fallback. | done |
| 5 | Playbook alignment: Makefile interface, Go adapter, review/test discipline, ownership gate, docs. | done |
| 6 | Parity review and release: live provider check, interactive prompt check, replace the bash entry point, tag `v3.0.0`. | **next** |

## Phase 6 checklist

- [ ] Run `make check-all` (fast gate + 63 acceptance tests against `bin/gsync`).
- [ ] Exercise `-C` against a real authenticated `gh`/`glab` in a scratch repo.
- [ ] Exercise `--prompt-message` and the force-push confirm in a real TTY.
- [ ] Update `README.md` for the Go build and the new flags.
- [ ] Decide the entry point: keep `gsync` (bash) until the release, then install
      `bin/gsync` as `gsync` and move the script to `legacy/` (or delete it).
- [ ] Tag `v3.0.0`; push to `origin`, `github`, and `gitlab`.

## Known gaps

- Provider creation is covered by the offline guard tests, not by a live API
  run. Do that manually before the release.
- The huh prompts are not covered by an automated TTY test; the non-TTY fallback
  is covered by the acceptance suite.
- No CI yet. The local gates are `make check` and `make check-all`.
