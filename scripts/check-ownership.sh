#!/usr/bin/env bash
# check-ownership.sh — every test must be claimed by a row in
# docs/ownership-matrix.md. A test nobody owns fails the build.
#
#   ./scripts/check-ownership.sh
#
# Test-list source, in order of precedence:
#   1. TEST_LIST_CMD          environment variable (a shell command printing one ID per line)
#   2. scripts/list-tests.sh  project-provided script (same contract)
#   3. go.mod + go on PATH    legacy fallback: go test -list '.*'
# If none is available the check skips with a clear message rather than pretending to pass.
#
# Convention: a test is claimed when its exact ID appears in backticks in the
# Test column of the ownership matrix table.
# Exit codes:  0 = every test claimed   1 = an unclaimed test exists, or the list command failed
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

MATRIX="docs/ownership-matrix.md"

if [[ ! -f "$MATRIX" ]]; then
  echo "check-ownership: $MATRIX not found — nothing to check yet" >&2
  exit 0
fi

LIST_CMD="${TEST_LIST_CMD:-}"
if [[ -z "$LIST_CMD" && -x scripts/list-tests.sh ]]; then
  LIST_CMD="bash scripts/list-tests.sh"
fi
if [[ -z "$LIST_CMD" && -f go.mod ]] && command -v go >/dev/null 2>&1; then
  # pipefail so a failing `go test` is not hidden by grep; tolerate grep's
  # exit 1 ("no matches") so a project with no tests is not treated as a build error.
  LIST_CMD="set -o pipefail; go test -list '.*' ./... | { grep -E '^(Test|Example|Benchmark|Fuzz)' || [ \$? -eq 1 ]; }"
fi

if [[ -z "$LIST_CMD" ]]; then
  echo "check-ownership: no test-list source configured — skipping." >&2
  echo "  Set TEST_LIST_CMD or add scripts/list-tests.sh that prints one test ID per line." >&2
  exit 0
fi

# A failing list command (build broken, tool missing) must NOT be read as
# "no tests report" — that would let the gate pass silently.
list_err="$(mktemp)"
list_output="$(bash -c "$LIST_CMD" 2>"$list_err")"
list_rc=$?
if [[ $list_rc -ne 0 ]]; then
  echo "check-ownership: FAIL — the test-list command failed (exit $list_rc). Fix the build before checking ownership." >&2
  [[ -s "$list_err" ]] && sed 's/^/    /' "$list_err" >&2
  rm -f "$list_err"
  exit 1
fi
rm -f "$list_err"

declared=$(printf '%s\n' "$list_output" | sed '/^[[:space:]]*$/d' | sort -u)

if [[ -z "$declared" ]]; then
  echo "check-ownership: no tests reported by the list command — nothing to check" >&2
  exit 0
fi

# Only backticked tokens in the Test column (field 3) of table rows are claims.
# Scanning the whole file would treat `make spec`, `corpus`, and `scripts/...`
# in the header/legend as test IDs and produce false WARNs on every run.
claimed=$(awk -F'|' '
  /^\|/ {
    col = $3
    if (col ~ /^[[:space:]]*Test[[:space:]]*$/ || col ~ /^[[:space:]:-]+$/) next
    while (match(col, /`[^`]+`/)) {
      tok = substr(col, RSTART + 1, RLENGTH - 2)
      if (tok != "") print tok
      col = substr(col, RSTART + RLENGTH)
    }
  }' "$MATRIX" | sort -u)

unclaimed=$(comm -23 <(echo "$declared") <(echo "$claimed"))
stale=$(comm -13 <(echo "$declared") <(echo "$claimed"))

rc=0

if [[ -n "$unclaimed" ]]; then
  echo "check-ownership: FAIL — these tests are not claimed in $MATRIX:" >&2
  echo "$unclaimed" | sed 's/^/    /' >&2
  echo >&2
  echo "  A test nobody owns is a test nobody understands." >&2
  echo "  Add a row: rule | test | source | impl | risk | mutation | known." >&2
  rc=1
fi

if [[ -n "$stale" ]]; then
  echo "check-ownership: WARN — $MATRIX mentions IDs not reported by the list command:" >&2
  echo "$stale" | sed 's/^/    /' >&2
fi

if [[ $rc -eq 0 ]]; then
  total=$(echo "$declared" | wc -l | tr -d ' ')
  echo "check-ownership: OK — $total tests, all claimed."
fi

exit $rc
