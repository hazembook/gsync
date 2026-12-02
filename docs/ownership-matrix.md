# Ownership Matrix — gsync

> Every Go test in this repository is claimed by a row here. A test with no row
> fails `make check`.
>
> The generated list of every test: `make spec`
> The rows you have not ticked: `make ownership`
> The gate: `scripts/check-ownership.sh`

| Rule | Test | Source | Impl | Risk | Mut | I know it |
|---|---|---|---|---|---|---|
| The last mode flag on the command line wins | `TestModeLastFlagWins` | spec | `internal/cli/cli.go` | 🟡 | ☐ | ☐ |
| Defaults are directory `.`, visibility `private`, provider `all` | `TestDefaults` | spec | `internal/cli/cli.go` | 🟢 | ☐ | ☐ |
| `-m` supplies a custom commit subject | `TestCustomMessageFlag` | spec | `internal/cli/cli.go` | 🟡 | ☐ | ☐ |
| Invalid flags and enum values are usage errors | `TestUsageErrors` | spec | `internal/cli/cli.go` | 🟡 | ☐ | ☐ |
| The generated subject is `Sync: YYYY-MM-DD HH:MM:SS` | `TestDefaultSubject` | corpus | `internal/commitmsg/commitmsg.go` | 🟢 | ☐ | ☐ |
| A custom subject keeps the automatic file list | `TestBuildCustomSubjectKeepsFileList` | spec | `internal/commitmsg/commitmsg.go` | 🟡 | ☐ | ☐ |
| A blank subject falls back to the generated timestamp | `TestBuildEmptySubjectUsesTimestamp` | spec | `internal/commitmsg/commitmsg.go` | 🟢 | ☐ | ☐ |
| Local paths and `file://` remotes never need the network; ssh/https/scp do | `TestIsLocalURL` | corpus | `internal/remote/remote.go` | 🔴 | ☐ | ☐ |

**Risk:** 🔴 read every line · 🟡 read the diff · 🟢 skip
**Source:** `corpus` (ported from the bash implementation) · `spec` (written from the spec) · `property` (invariant)
**Mut:** has the rule been deliberately broken once to prove the test is real?
**I know it:** can you explain the rule from memory?

## The learning queue

`make ownership` prints the unticked rows, worst risk first. Fifteen minutes per rule:

1. Read the **test name** — a sentence about the product.
2. Read the **test body** — the specification, with examples.
3. Read the implementation.
4. **Break it on purpose.** Confirm the test catches it.
5. Tick the box.
