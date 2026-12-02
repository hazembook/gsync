# playbooks.mk — the target library every project includes.
#
#   include make/playbooks.mk      (from the root Makefile)
#   include make/stack.mk          (opt-in: commands for your language stack)
#
# The rule behind it: no operation is typed out. If a command appears in a
# document, it appears here as a one-word target first.
#
# This file is STACK-AGNOSTIC. It defines target names and workflow; the actual
# commands come from variables that a stack fragment or the project sets.

SHELL := /usr/bin/env bash
.DEFAULT_GOAL := help

# Defaults a project may override.
APP   ?= app
PORT  ?= 8080
# Optional issue tracker used by `make review`. Leave blank if unused.
ISSUE_TOOL ?=
# Path to the playbooks repo, for `make upgrade-kit`. Set in the project Makefile
# or on the command line: make upgrade-kit PLAYBOOKS_DIR=/path/to/playbooks
PLAYBOOKS_DIR ?=

# Stack fragments (or the project Makefile) set these. The defaults make a
# missing configuration obvious instead of silently doing nothing.
FMT   ?= @echo "FMT not configured — include a stack fragment"
LINT  ?= @echo "LINT not configured — include a stack fragment"
TEST  ?= @echo "TEST not configured — include a stack fragment"
COV   ?= @echo "COV not configured — include a stack fragment"
SPEC  ?= @echo "SPEC not configured — include a stack fragment"
MAP   ?= @echo "MAP not configured — include a stack fragment"
SIZE  ?= @echo "SIZE not configured — include a stack fragment"

# NOTE: `build`, `deploy` and `help` are deliberately NOT defined here — they are
# project-specific. This file provides the GENERIC targets only, so including it
# never overrides a project's own recipe.

.PHONY: fmt
fmt: ## format
	$(FMT)

.PHONY: lint
lint: ## lint and type-check
	$(LINT)

.PHONY: test
test: ## run the tests
	$(TEST)

.PHONY: cov
cov: ## coverage report
	$(COV)

.PHONY: check
check: lint test ownership-check ## every gate, one command (does NOT rewrite files)
	@echo "check: OK"

.PHONY: fix
fix: fmt ## rewrite the files that need it

# ---------------------------------------------------------------- the kit
.PHONY: spec
spec: ## every test name in the codebase — the product's specification
	$(SPEC)

.PHONY: map
map: ## every module with its doc comment
	$(MAP)

.PHONY: size
size: ## per-module LOC against the reading budget
	$(SIZE)

.PHONY: ownership
ownership: ## the ownership-matrix rows you have not ticked — your learning queue
	@grep -E '^\|.*\| *☐ *\|' docs/ownership-matrix.md 2>/dev/null \
	  || echo "(no docs/ownership-matrix.md yet)"

.PHONY: ownership-check
ownership-check: ## fail if any declared test is unclaimed in docs/ownership-matrix.md
	@bash scripts/check-ownership.sh

.PHONY: kit-version
kit-version: ## which version of the playbooks kit this project has
	@v="$$(sed -n '1s/.*playbooks \(v[0-9.]*\).*/\1/p' docs/review-playbook.md 2>/dev/null)"; \
	  echo "$${v:-not stamped}"

.PHONY: upgrade-kit
upgrade-kit: ## re-apply the kit templates and show the diff (review before committing)
	@if [ -z "$(PLAYBOOKS_DIR)" ] || [ ! -f "$(PLAYBOOKS_DIR)/VERSION" ]; then \
	  echo "Set PLAYBOOKS_DIR=/path/to/playbooks (e.g. make upgrade-kit PLAYBOOKS_DIR=$$HOME/git/playbooks)" >&2; \
	  exit 2; \
	fi
	@PLAYBOOKS_DIR="$(PLAYBOOKS_DIR)" PROJECT_DIR="$$PWD" bash "$(PLAYBOOKS_DIR)/scripts/upgrade-kit.sh"

# Projects with an issue tool set this to print the note for the current change,
# e.g. REVIEW_NOTE = br notes $$(br ready --json | jq -r '.[0].id')
REVIEW_NOTE ?= if [ -n "$(ISSUE_TOOL)" ]; then echo "Set REVIEW_NOTE in the project Makefile for $(ISSUE_TOOL)"; fi

.PHONY: review
review: ## the issue note + diffstat + gates for the current change
	@echo "--- issue note ---"
	@$(REVIEW_NOTE)
	@echo "--- diffstat ---"
	@if git rev-parse --verify HEAD~1 >/dev/null 2>&1; then \
	  git diff --stat HEAD~1; \
	else \
	  git status --short; \
	fi
	@echo "--- gates ---"; $(MAKE) check

# ---------------------------------------------------------------- ops
# These are workflow names, not system-specific commands. A stack fragment or
# the project Makefile overrides them (systemd, docker compose, Tauri, a managed
# service, ...). Unconfigured BACKUP/DRILL fail loudly — never fake a green gate.
LOGS   ?= journalctl -u $(APP) -f
STATUS ?= systemctl status $(APP) --no-pager || true; curl -fsS http://127.0.0.1:$(PORT)/readyz && echo || echo "not ready"
BACKUP ?= echo "BACKUP not configured — set BACKUP in the Makefile" >&2; exit 2
DRILL  ?= echo "DRILL not configured — set DRILL in the Makefile" >&2; exit 2

.PHONY: logs
logs: ## tail the service logs
	$(LOGS)

.PHONY: status
status: ## is it up?
	@$(STATUS)

.PHONY: backup
backup: ## take a backup
	@$(BACKUP)

.PHONY: drill
drill: ## restore into a scratch target and verify — the proof the backup works
	@$(DRILL)

# ---------------------------------------------------------------- misc
CLEAN ?= rm -rf cover.out coverage.out build dist

.PHONY: clean
clean: ## remove build output (override CLEAN for compiled stacks that use bin/)
	$(CLEAN)
