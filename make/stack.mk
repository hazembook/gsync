# go.mk — Go commands for the generic targets in playbooks.mk.
# Install as make/stack.mk and include it after make/playbooks.mk.

GODIR ?= .        # where the go module lives (a project may put it in a subdirectory)
GO    ?= go

FMT  = cd $(GODIR) && gofmt -s -w . && $(GO) mod tidy   # tidy rewrites go.mod/go.sum; may need network
LINT = cd $(GODIR) && $(GO) vet ./... && staticcheck ./... && golangci-lint run
TEST = cd $(GODIR) && $(GO) test -race ./...
COV  = cd $(GODIR) && $(GO) test -coverprofile=cover.out ./... && $(GO) tool cover -func=cover.out | tail -30

SPEC = cd $(GODIR) && $(GO) test -list '.*' ./... | grep -E '^(Test|Example|Benchmark|Fuzz)' | sort
MAP  = cd $(GODIR) && $(GO) list -f '{{.ImportPath}}  {{.Doc}}' ./...
SIZE = cd $(GODIR) && $(GO) list -f '{{.ImportPath}} {{.Dir}}' ./... | while read -r pkg dir; do \
         n=$$(find "$$dir" -maxdepth 1 -name '*.go' ! -name '*_test.go' ! -name '*.sql.go' -exec cat {} + 2>/dev/null | wc -l); \
         printf '%-45s %6s\n' "$$pkg" "$$n"; done | sort -k2 -rn
