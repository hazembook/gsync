# gsync — the Makefile is the interface.
#
# Generic targets live in make/playbooks.mk (copied from the playbooks kit).
# Go commands live in make/stack.mk (copied from the Go stack adapter).
# Project-specific targets live below.

APP  ?= gsync
BIN  ?= bin/$(APP)
GO   ?= go
PLAYBOOKS_DIR ?= $(HOME)/git/hazembook/playbooks

include make/playbooks.mk
include make/stack.mk

# The acceptance suite drives the built binary through real git repositories.
# It is kept out of `check` so the fast gate stays fast; `check-all` runs both.
.PHONY: check-all
check-all: check test-acceptance ## every gate, including the acceptance suite
	@echo "check-all: OK"

.PHONY: build
build: ## build the gsync binary into bin/
	$(GO) build -o $(BIN) ./cmd/gsync

.PHONY: install
install: ## install gsync into GOBIN
	$(GO) install ./cmd/gsync

.PHONY: test-acceptance
test-acceptance: build ## run the offline acceptance suite against the Go binary
	GSYNC_BIN="$(abspath $(BIN))" ./tests/run.sh

.PHONY: test-bash
test-bash: ## run the acceptance suite against the legacy bash script
	./tests/run.sh

.PHONY: run
run: build ## run the built binary (ARGS="...")
	$(BIN) $(ARGS)

CLEAN = rm -rf cover.out coverage.out bin dist

.PHONY: help
help: ## list targets
	@awk 'BEGIN {FS = ":.*##"; printf "Usage: make <target>\n\n"} /^[a-zA-Z0-9_-]+:.*##/ {printf "  %-18s %s\n", $$1, $$2}' $(MAKEFILE_LIST)
