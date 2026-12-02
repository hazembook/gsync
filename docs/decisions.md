# Decisions — gsync

> No decision lives only in a conversation. Add a row when a choice changes the
> shape of the tool, then link the commit that made it.

| ID | Date | Decision | Why | Status |
|---|---|---|---|---|
| ADR-001 | 2026-12-02 | Rewrite gsync in Go; keep the bash v2 script tagged `v2.0.0` as the fallback until parity. | A static binary removes the bash/shellcheck dependency and gives typed flags, real timeouts, and testable internals. The tag preserves a known-good rollback. | accepted |
| ADR-002 | 2026-12-02 | Use `kong` for the command line, with a pre-scan so the **last** mode flag still wins. | Typed flags, enum validation, and exit code 2 for usage errors. The pre-scan preserves the documented bash behaviour that `-c -p` means push. | accepted |
| ADR-003 | 2026-12-02 | Use `charm.land/huh/v2` for prompts, linked into the binary. | No second binary (gum) to install; consistent styling; prompts can be disabled centrally for `-y`, `-n`, and pipes. | accepted |
| ADR-004 | 2026-12-02 | `-m` sets a custom commit **subject**; the automatic `Changes:` file list is still appended. `--prompt-message` is opt-in. | The file list is a documented feature and the reason syncs are traceable. Prompting on every commit would break the phone workflow. | accepted |
| ADR-005 | 2026-12-02 | Keep the `git` CLI behind `internal/gitx`; do not use libgit2 or a Go git library. | The bash tool already depends on git, and matching its exact behaviour (autostash, force-with-lease, stashes) is safer through the same CLI. | accepted |
| ADR-006 | 2026-12-02 | Adopt playbooks kit v1.4.0: Makefile interface, Go adapter, review/test discipline, ownership gate. | One documented way to build, test, and review; the kit is stamped so drift is visible. | accepted |
| ADR-007 | 2026-12-02 | Conventional Commits, atomic: `feat(scope):`, `fix(scope):`, `test:`, `docs:`, `build:`, `refactor:`, `chore:`. | One reviewable change per commit; the message is the record until an issue tracker exists. | accepted |
| ADR-008 | 2026-12-02 | Preserve exit codes `0`/`1`/`2`, logs on stderr, and "never prompt" for `-y`/`-n`/`-q`/non-TTY. | The acceptance suite and existing users depend on them; automation must not hang. | accepted |
