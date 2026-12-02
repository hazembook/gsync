> **Kit source:** playbooks v1.4.0 - opt-in stack adapter - adapted 2026-12-02

> **Kit source:** playbooks v1.2.0 · opt-in stack adapter.
> Use with `templates/review-playbook.md`, `test-discipline.md`, `learning-path.md`.
> Install `stacks/go.mk` as `make/stack.mk` to give the generic targets their commands.

This is the concrete Go half that was extracted from the v1.0 kit. The generic method stays in
`templates/`; everything specific to Go lives here.

---

## 1. Minimal orientation

| Thing | Where to look |
|---|---|
| Module root | `go.mod` (may be a subdirectory — set `GODIR` in `make/stack.mk`) |
| Rules layer | `internal/domain/` — pure functions, no I/O |
| Use cases | `internal/service/` — owns transactions |
| Data access | `internal/store/` — queries; generated files end in `.sql.go` |
| Adapters | `internal/httpapi/`, `internal/web/`, CLI under `cmd/` |
| Concurrency | `internal/realtime/` — read every line |
| Wiring | `cmd/`, `internal/config/` — skip |

**Reading rule:** in generated store files, read the `.sql` source, not the generated Go.

---

## 2. Local commands

Official references: [Go documentation](https://go.dev/doc/), [Effective Go](https://go.dev/doc/effective_go),
[Go modules reference](https://go.dev/ref/mod), [Data race detector](https://go.dev/doc/articles/race_detector.html),
[Coverage](https://go.dev/doc/build-cover), [Fuzzing](https://go.dev/security/fuzz).

```bash
gofmt -s -w .                      # format (rewrite)
go mod tidy                        # tidy dependencies
go vet ./...                       # suspicious constructs
staticcheck ./...                  # deeper static checks
golangci-lint run                  # aggregated linters
go test -race ./...                # tests + race detector
go test -coverprofile=cover.out ./...
go tool cover -func=cover.out
go test -fuzz=FuzzToken -fuzztime=30s ./internal/domain  # one named target in one package
go list -f '{{.ImportPath}}  {{.Doc}}' ./...     # the module map
go test -list '.*' ./...           # the spec: every test name
```

`-fuzz` takes a regex that must match **exactly one** fuzz target in one package — a broad `-fuzz=Fuzz`
across several targets/packages fails, so name the target and package. Note that `go mod tidy` (in
`fmt`) rewrites `go.mod`/`go.sum` and may need network access. In golangci-lint v2 the old
`stylecheck` and `gosimple` linters were merged into `staticcheck` — do not configure them by their
old names.

`make/stack.mk` (see `stacks/go.mk`) maps the generic targets: `fmt`, `lint`, `test`, `cov`, `spec`,
`map`, `size`. `make check` then runs `lint test` without rewriting files.

---

## 3. Review checklist — what a Go diff should be checked for

- [ ] `internal/domain/` still free of I/O: no `database/sql`, `pgx`, `os`, `net/http` imports
- [ ] Errors are checked immediately (`if err != nil { return ... }`) — a removed check is a red flag
- [ ] Context is propagated through slow operations; deadlines and cancellation are respected
- [ ] Every new HTTP handler calls the policy layer (`grep 'policy\.'`)
- [ ] Queries are parameterised — never string-concatenated SQL
- [ ] Goroutines have an owner and a stop signal; shared state is guarded or passed by channel
- [ ] `defer` is used for cleanup (locks, rows, files) so early returns cannot leak
- [ ] Schema changes have a matching additive migration in the same diff
- [ ] No secrets as literals; no committed `.env`

---

## 4. Test discipline in Go

- Table-driven tests are the house style: read the existing ones and match them
- Test names are sentences: `TestMarkRead_AuthorExcluded`
- Package comments say what the rules are and where they came from
- The red-first rule is non-negotiable: show the failure output before the implementation
- The mutation check: break the rule once on purpose and confirm a test fails
- Coverage floor: the rules layer at or near 100%; coverage elsewhere is less meaningful
- Property tests: `pgregory.net/rapid` or Go's fuzzing for invariants
- **Never skip a test** without a reason and an issue number (`t.Skip`)

---

## 5. Common pitfalls

| Pitfall | Why it bites |
|---|---|
| Ignoring an error | The universal Go error pattern exists for a reason; a dropped check hides real failures |
| Goroutine without a stop signal | Leaks on shutdown; use `context.Context` |
| Data race in the realtime hub | The race detector is a gate, not a suggestion |
| Mixing I/O into `internal/domain/` | Destroys the one layer that is fast, pure and exhaustively testable |
| Reading generated `.sql.go` instead of the `.sql` | Review the source of truth |
| `defer` inside a loop | Defers run at function exit, not iteration exit — accumulates |

---

## 6. Official references

- [Go documentation](https://go.dev/doc/)
- [Effective Go](https://go.dev/doc/effective_go)
- [A Tour of Go](https://go.dev/tour/)
- [Go modules reference](https://go.dev/ref/mod)
- [Organizing a Go module](https://go.dev/doc/modules/layout)
- [Data race detector](https://go.dev/doc/articles/race_detector.html)
- [Coverage for Go applications](https://go.dev/doc/build-cover)
- [Fuzzing](https://go.dev/security/fuzz)
- [Avoiding SQL injection risk](https://go.dev/doc/database/sql-injection)
