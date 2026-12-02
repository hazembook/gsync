#!/usr/bin/env bash
# Comprehensive offline test suite for gsync v2. No internet required.
# Only uses local dirs, file:// and TEST-NET IPs (unroutable) for negative cases.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GSYNC="${GSYNC_BIN:-$ROOT/gsync}"
TMPBASE="${TMPDIR:-/tmp}/gsync-tests-$$"
FAKE_HOME="$TMPBASE/home"

PASS=0
FAIL=0
FAILED_TESTS=()

setup_env() {
  mkdir -p "$TMPBASE" "$FAKE_HOME"
  export HOME="$FAKE_HOME"
  export GIT_TERMINAL_PROMPT=0
  export GIT_AUTHOR_NAME="Test"
  export GIT_AUTHOR_EMAIL="test@example.com"
  export GIT_COMMITTER_NAME="Test"
  export GIT_COMMITTER_EMAIL="test@example.com"
  git config --global user.name "Test" >/dev/null 2>&1 || true
  git config --global user.email "test@example.com" >/dev/null 2>&1 || true
  git config --global init.defaultBranch main >/dev/null 2>&1 || true
  git config --global safe.directory '*' >/dev/null 2>&1 || true
}

cleanup() {
  rm -rf "$TMPBASE"
}
trap cleanup EXIT

t_begin() { printf '\n=== TEST: %s ===\n' "$1"; }
t_pass() { PASS=$((PASS+1)); printf '[PASS] %s\n' "$1"; }
t_fail() { FAIL=$((FAIL+1)); FAILED_TESTS+=("$1"); printf '[FAIL] %s\n  %s\n' "$1" "$2"; }

assert_exit() { # expected actual name
  if [[ "$1" == "$2" ]]; then t_pass "$3"; else t_fail "$3" "expected exit $1, got $2"; fi
}
assert_contains() { # haystack needle name
  if printf '%s' "$1" | grep -qF "$2"; then t_pass "$3"; else t_fail "$3" "expected to contain '$2', got: $1"; fi
}
assert_file_has() {
  if grep -qF "$2" "$1" 2>/dev/null; then t_pass "$3"; else t_fail "$3" "file $1 missing '$2'"; fi
}

run_gsync() { # returns output in $RUN_OUT, exit in $RUN_RC
  RUN_OUT=$("$GSYNC" "$@" 2>&1)
  RUN_RC=$?
  return "$RUN_RC"
}

# ---------------------------------------------------------------- 1: help/version/usage errors

t_begin "help/version/usage"
run_gsync --help; assert_exit 0 "$RUN_RC" "help exits 0"
assert_contains "$RUN_OUT" "Usage" "help shows Usage"
run_gsync --version; assert_exit 0 "$RUN_RC" "version exits 0"
run_gsync --bogus-flag; assert_exit 2 "$RUN_RC" "unknown flag exits 2"
run_gsync -r; assert_exit 2 "$RUN_RC" "missing -r arg exits 2"
run_gsync /nonexistent-dir-xyz; assert_exit 2 "$RUN_RC" "bad dir exits 2"

D_TMP="$TMPBASE/args"; mkdir -p "$D_TMP"; git -C "$D_TMP" init -q -b main
git -C "$D_TMP" config user.name Test; git -C "$D_TMP" config user.email t@e.com
touch "$D_TMP/a"; git -C "$D_TMP" add -A; git -C "$D_TMP" commit -qm init
run_gsync "$D_TMP" extra-arg; assert_exit 2 "$RUN_RC" "two positionals exits 2"

# ---------------------------------------------------------------- 2: new repo empty dir offline
t_begin "new repo empty dir"
E1="$TMPBASE/empty1"; mkdir -p "$E1"
run_gsync --offline -y "$E1"
assert_exit 0 "$RUN_RC" "empty new repo offline exits 0"
[[ -d "$E1/.git" ]] && t_pass "empty repo .git created" || t_fail "empty repo .git created" "no .git"
# unborn HEAD: commit-only should be no-op success
run_gsync -c -y "$E1"
assert_exit 0 "$RUN_RC" "unborn HEAD commit-only exits 0"

# ---------------------------------------------------------------- 3: new repo with files
t_begin "new repo with files"
E2="$TMPBASE/newfiles"; mkdir -p "$E2"
echo hello > "$E2/file.txt"
run_gsync -y --offline "$E2" >/dev/null 2>&1
assert_exit 0 "$?" "new repo with files exits 0"
git -C "$E2" rev-parse --verify HEAD >/dev/null 2>&1 && t_pass "initial commit exists" || t_fail "initial commit exists" "no HEAD"
MSG=$(git -C "$E2" log -1 --format=%B)
assert_contains "$MSG" "Initial commit" "initial commit message"

# ---------------------------------------------------------------- 4: commit-only + arabic filename
t_begin "commit-only utf8"
W="$TMPBASE/work1"; mkdir -p "$W"
git -C "$W" init -q -b main
git -C "$W" config user.name Test; git -C "$W" config user.email t@e.com
echo hi > "$W/a.txt"; git -C "$W" add -A; git -C "$W" commit -qm init
echo "مرحبا بالعالم" > "$W/ملاحظة عربية.txt"
echo change >> "$W/a.txt"
run_gsync -c -y "$W"
assert_exit 0 "$RUN_RC" "commit-only exits 0"
git -C "$W" log -1 --format=%B | grep -q "Sync:" && t_pass "sync message format" || t_fail "sync message format" "$(git -C "$W" log -1 --format=%B)"
git -C "$W" ls-files | grep -q "ملاحظة" && t_pass "arabic file tracked" || t_fail "arabic file tracked" "$(git -C "$W" ls-files)"
QP=$(git -C "$W" config core.quotePath)
[[ "$QP" == "false" ]] && t_pass "quotePath false" || t_fail "quotePath false" "got $QP"
# nothing to commit
run_gsync -c -y "$W"
assert_exit 0 "$RUN_RC" "nothing-to-commit exits 0"
assert_contains "$RUN_OUT" "No local changes" "nothing-to-commit message"

# ---------------------------------------------------------------- 5: subdir resolves to toplevel
t_begin "subdir arg"
mkdir -p "$W/sub/deep"
echo x > "$W/sub/deep/f.txt"
run_gsync -c -y "$W/sub/deep" >/dev/null 2>&1
assert_exit 0 "$?" "subdir commit exits 0"
git -C "$W" status --porcelain | grep -q . && t_fail "subdir committed" "dirty" || t_pass "subdir committed"

# ---------------------------------------------------------------- 6: full sync single local bare
t_begin "full sync local bare"
BARE="$TMPBASE/remote1.git"; git init -q --bare "$BARE"
R1="$TMPBASE/r1"; git clone -q "$BARE" "$R1" 2>/dev/null
git -C "$R1" config user.name Test; git -C "$R1" config user.email t@e.com
# unborn clone: create initial via gsync to bare? push needs branch; do manual first commit
echo one > "$R1/f.txt"; git -C "$R1" add -A; git -C "$R1" commit -qm init; git -C "$R1" push -q origin HEAD:main 2>/dev/null || git -C "$R1" push -q origin HEAD:master
git -C "$R1" symbolic-ref --short HEAD >/dev/null
echo two >> "$R1/f.txt"
run_gsync -y "$R1"
assert_exit 0 "$RUN_RC" "full sync local bare exits 0"
# bare should have the new commit
git --git-dir="$BARE" log --oneline | grep -q . && t_pass "bare received push" || t_fail "bare received push" "bare empty"

# ---------------------------------------------------------------- 7: multiple local remotes
t_begin "multiple remotes"
BARE2="$TMPBASE/remote2.git"; git init -q --bare "$BARE2"
git -C "$R1" remote add backup "$BARE2" 2>/dev/null || true
echo three >> "$R1/f.txt"
run_gsync -y --offline=false -p -y "$R1" >/dev/null 2>&1 || run_gsync -p -y "$R1" >/dev/null 2>&1
# simpler: commit-push (offline OK since both local)
git -C "$R1" status --porcelain >/dev/null # ensure state known
echo four >> "$R1/f.txt"
run_gsync -cp -y "$R1"
assert_exit 0 "$RUN_RC" "commit-push multi-remote exits 0"
C1=$(git --git-dir="$BARE" rev-parse HEAD 2>/dev/null || echo none)
C2=$(git --git-dir="$BARE2" rev-parse HEAD 2>/dev/null || echo none)
LOCAL=$(git -C "$R1" rev-parse HEAD)
[[ "$C1" == "$LOCAL" && "$C2" == "$LOCAL" ]] && t_pass "both remotes in sync" || t_fail "both remotes in sync" "bare1=$C1 bare2=$C2 local=$LOCAL"

# ---------------------------------------------------------------- 8: pull update-only
t_begin "update-only pull"
R2="$TMPBASE/r2"; git clone -q "$BARE" "$R2" 2>/dev/null
git -C "$R2" config user.name Test; git -C "$R2" config user.email t@e.com
echo from-r2 > "$R2/newfile.txt"; git -C "$R2" add -A; git -C "$R2" commit -qm "r2 change"; git -C "$R2" push -q origin HEAD 2>&1 | head -1
run_gsync -u -y "$R1"
assert_exit 0 "$RUN_RC" "update-only exits 0"
[[ -f "$R1/newfile.txt" ]] && t_pass "pulled new file" || t_fail "pulled new file" "missing newfile.txt"

# ---------------------------------------------------------------- 9: tracked dirty autostash pull
t_begin "autostash pull"
# advance remote again
echo more >> "$R2/newfile.txt"; git -C "$R2" add -A; git -C "$R2" commit -qm "r2 more"; git -C "$R2" push -q origin HEAD
# dirty tracked file locally (different file to avoid conflict)
echo local-dirty > "$R1/dirty.txt"
# make dirty.txt tracked first? autostash needs tracked modifications; commit it then dirty it
git -C "$R1" add -A; git -C "$R1" commit -qm "add dirty" >/dev/null 2>&1; git -C "$R1" push -q origin HEAD >/dev/null 2>&1 || true
# now remote advances once more without local knowing
echo remote-bump >> "$R2/newfile.txt"; git -C "$R2" add -A; git -C "$R2" commit -qm "bump"; git -C "$R2" push -q origin HEAD
echo uncommitted-local >> "$R1/dirty.txt"
run_gsync -u -y "$R1"
assert_exit 0 "$RUN_RC" "autostash pull exits 0"
grep -q "uncommitted-local" "$R1/dirty.txt" && t_pass "dirty preserved after pull" || t_fail "dirty preserved after pull" "$(cat "$R1/dirty.txt" 2>/dev/null)"
grep -q "remote-bump" "$R1/newfile.txt" && t_pass "remote change pulled" || t_fail "remote change pulled" "$(cat "$R1/newfile.txt" 2>/dev/null)"

# ---------------------------------------------------------------- 10: untracked collision safe failure (no data loss)
t_begin "untracked collision"
# remote tracks coll.txt
echo remote-version > "$R2/coll.txt"; git -C "$R2" add -A; git -C "$R2" commit -qm "coll"; git -C "$R2" push -q origin HEAD
# local has untracked coll.txt different + ensure no other changes
git -C "$R1" status --porcelain | grep -q . && { git -C "$R1" add -A; git -C "$R1" commit -qm "clean" >/dev/null 2>&1; git -C "$R1" push -q origin HEAD >/dev/null 2>&1 || true; }
# now delete local tracked copy if any, create untracked colliding file without committing
rm -f "$R1/coll.txt"
# fetch to learn remote without merging, then remove? Actually we need pull to hit collision:
# reset local to before coll commit to simulate: easiest is to not have pulled coll yet? R1 hasn't pulled coll, so coll.txt doesn't exist locally. Create untracked coll.txt now, then pull.
echo local-untracked-version > "$R1/coll.txt"
git -C "$R1" status --porcelain coll.txt | grep -q "??" && t_pass "collision setup untracked" || t_fail "collision setup untracked" "$(git -C "$R1" status --porcelain)"
run_gsync -u -y "$R1"
# Must NOT exit 0 with data loss; must fail safely and preserve content or stash.
if [[ "$RUN_RC" -ne 0 ]]; then t_pass "collision pull fails safely"; else t_fail "collision pull fails safely" "exit was 0, output: $RUN_OUT"; fi
# local content preserved (either in file or in stash)
if grep -q "local-untracked-version" "$R1/coll.txt" 2>/dev/null; then
  t_pass "untracked content preserved in file"
elif git -C "$R1" stash list | grep -qi gsync; then
  t_pass "untracked content preserved in stash"
else
  # also accept: file contains remote + stash exists (any stash)
  if git -C "$R1" stash list | grep -q .; then t_pass "content stashed safely";
  else t_fail "untracked content preserved" "lost! file=$(cat "$R1/coll.txt" 2>/dev/null) stash=$(git -C "$R1" stash list)"; fi
fi
# cleanup collision for later tests: remove file, reset
git -C "$R1" stash drop >/dev/null 2>&1 || true
rm -f "$R1/coll.txt"
git -C "$R1" fetch -q origin >/dev/null 2>&1 || true
git -C "$R1" reset -q --hard origin/HEAD 2>/dev/null || git -C "$R1" reset -q --hard HEAD
git -C "$R1" clean -fdq >/dev/null 2>&1 || true

# ---------------------------------------------------------------- 11: diverged push non-interactive then force
t_begin "diverged push"
# ensure clean synced state first
run_gsync -y "$R1" >/dev/null 2>&1 || true
run_gsync -y "$R2" >/dev/null 2>&1 || true
# diverge: both add different commits without fetching
echo local-diverge > "$R1/div.txt"; git -C "$R1" add -A; git -C "$R1" commit -qm "local diverge" >/dev/null
echo remote-diverge > "$R2/div2.txt"; git -C "$R2" add -A; git -C "$R2" commit -qm "remote diverge" >/dev/null; git -C "$R2" push -q origin HEAD
# now R1 push should be rejected (non-interactive, no force)
run_gsync -p -y "$R1"
if [[ "$RUN_RC" -ne 0 ]]; then t_pass "diverged push rejected safely"; else t_fail "diverged push rejected safely" "exit 0 unexpectedly"; fi
assert_contains "$RUN_OUT" "rejected" "diverged message mentions rejected"
# force should overwrite with lease
run_gsync -p -y -f "$R1"
assert_exit 0 "$RUN_RC" "force push exits 0"
# resync R2 to new remote state for later tests
git -C "$R2" fetch -q origin >/dev/null 2>&1 || true
git -C "$R2" reset -q --hard origin/HEAD 2>/dev/null || true
git -C "$R2" clean -fdq >/dev/null 2>&1 || true
run_gsync -y "$R1" >/dev/null 2>&1 || true

# ---------------------------------------------------------------- 12: unreachable network remote fast skip
t_begin "offline unreachable handling"
R3="$TMPBASE/r3"; mkdir -p "$R3"; git -C "$R3" init -q -b main
git -C "$R3" config user.name Test; git -C "$R3" config user.email t@e.com
echo a > "$R3/a.txt"; git -C "$R3" add -A; git -C "$R3" commit -qm init
git -C "$R3" remote add origin "ssh://git@192.0.2.1/test/repo.git"
START=$(date +%s)
run_gsync -y --offline "$R3"
END=$(date +%s); DUR_OFF=$((END-START))
# offline flag: pull/push skipped, commit path still 0? No changes, but pull/push fail? With --offline, reachable=false -> step returns 1 -> overall rc=1. Accept 0 or 1 as long as fast and no hang.
if (( DUR_OFF < 25 )); then t_pass "offline mode fast (${DUR_OFF}s)"; else t_fail "offline mode fast" "${DUR_OFF}s"; fi
assert_contains "$RUN_OUT" "offline" "offline message"
# without --offline but unreachable host: must fail fast (<30s), not prompt, not hang
START=$(date +%s)
run_gsync -y "$R3" <<< "" # stdin closed-ish, non-interactive anyway
RC_NET=$RUN_RC
END=$(date +%s); DUR_NET=$((END-START))
if (( DUR_NET < 40 )); then t_pass "unreachable remote fast (${DUR_NET}s)"; else t_fail "unreachable remote fast" "${DUR_NET}s"; fi
if [[ "$RC_NET" -ne 0 ]]; then t_pass "unreachable exits non-zero"; else t_fail "unreachable exits non-zero" "exit 0"; fi
assert_contains "$RUN_OUT" "unreachable" "unreachable message"

# ---------------------------------------------------------------- 13: detached HEAD
t_begin "detached HEAD"
DET="$TMPBASE/det"; git clone -q "$BARE" "$DET" 2>/dev/null
git -C "$DET" config user.name Test; git -C "$DET" config user.email t@e.com
git -C "$DET" checkout -q --detach HEAD
run_gsync -y "$DET" >/dev/null 2>&1
assert_exit 1 "$RUN_RC" "detached HEAD exits 1"

# ---------------------------------------------------------------- 14: dry-run changes nothing
t_begin "dry-run"
DR="$TMPBASE/dry"; git clone -q "$BARE" "$DR" 2>/dev/null
git -C "$DR" config user.name Test; git -C "$DR" config user.email t@e.com
echo drychange > "$DR/dry.txt"
COUNT_BEFORE=$(git -C "$DR" rev-list --count HEAD 2>/dev/null || echo 0)
run_gsync -n -y "$DR" >/dev/null 2>&1
assert_exit 0 "$RUN_RC" "dry-run exits 0"
COUNT_AFTER=$(git -C "$DR" rev-list --count HEAD 2>/dev/null || echo 0)
[[ "$COUNT_BEFORE" == "$COUNT_AFTER" ]] && t_pass "dry-run no new commit" || t_fail "dry-run no new commit" "$COUNT_BEFORE vs $COUNT_AFTER"
git -C "$DR" status --porcelain | grep -q "dry.txt" && t_pass "dry-run leaves worktree dirty" || t_fail "dry-run leaves worktree dirty" "worktree clean unexpectedly"

# ---------------------------------------------------------------- 15: -C offline / non-interactive guards
t_begin "create-remotes guards"
CR="$TMPBASE/cr"; mkdir -p "$CR"; git -C "$CR" init -q -b main
git -C "$CR" config user.name Test; git -C "$CR" config user.email t@e.com
echo x > "$CR/x.txt"
# --offline with -C must not hang, must continue local-only
run_gsync -y --offline -C "$CR" >/dev/null 2>&1
# commit should still happen (or already), exit 0 or 1 acceptable? Must not be 2, must not hang.
if [[ "$RUN_RC" == "0" || "$RUN_RC" == "1" ]]; then t_pass "-C --offline no hang"; else t_fail "-C --offline no hang" "exit $RUN_RC"; fi
# non-interactive -C without repo-name must error, not hang (use empty stdin, timeout 15)
if command -v timeout >/dev/null 2>&1; then
  timeout 15 "$GSYNC" -y -C "$CR" </dev/null >/dev/null 2>&1
  RC=$?
  if [[ "$RC" -ne 0 ]]; then t_pass "-C non-interactive without name fails fast"; else t_fail "-C non-interactive without name fails fast" "exit 0"; fi
else
  run_gsync -y -C "$CR"
  [[ "$RUN_RC" -ne 0 ]] && t_pass "-C non-interactive without name fails" || t_fail "-C non-interactive without name fails" "exit 0"
fi

# ---------------------------------------------------------------- 16: non-main branch
t_begin "non-main branch"
NB="$TMPBASE/nb"; mkdir -p "$NB"; git -C "$NB" init -q -b feature-x
git -C "$NB" config user.name Test; git -C "$NB" config user.email t@e.com
echo f > "$NB/f.txt"; git -C "$NB" add -A; git -C "$NB" commit -qm init
NBR_BARE="$TMPBASE/nb.git"; git init -q --bare "$NBR_BARE"
git -C "$NB" remote add origin "$NBR_BARE"
run_gsync -y "$NB"
assert_exit 0 "$RUN_RC" "feature branch sync exits 0"
git --git-dir="$NBR_BARE" rev-parse --verify refs/heads/feature-x >/dev/null 2>&1 && t_pass "feature branch pushed" || t_fail "feature branch pushed" "$(git --git-dir="$NBR_BARE" branch -a 2>&1)"

# ---------------------------------------------------------------- 17: commit message format with file list
t_begin "commit file list"
FM="$TMPBASE/fm"; git clone -q "$BARE" "$FM" 2>/dev/null
git -C "$FM" config user.name Test; git -C "$FM" config user.email t@e.com
git -C "$FM" fetch -q origin >/dev/null 2>&1 || true
git -C "$FM" reset -q --hard origin/HEAD 2>/dev/null || true
echo a1 > "$FM/l1.txt"; echo a2 > "$FM/l2.txt"
run_gsync -c -y "$FM" >/dev/null 2>&1
LASTMSG=$(git -C "$FM" log -1 --format=%B)
assert_contains "$LASTMSG" "l1.txt" "commit lists l1"
assert_contains "$LASTMSG" "l2.txt" "commit lists l2"

# ---------------------------------------------------------------- 18: offline with local remotes still syncs
t_begin "offline local sync"
OL_BARE="$TMPBASE/ol.git"; git init -q --bare "$OL_BARE"
OL="$TMPBASE/ol"; mkdir -p "$OL"; git -C "$OL" init -q -b main
git -C "$OL" config user.name Test; git -C "$OL" config user.email t@e.com
echo hi > "$OL/f.txt"; git -C "$OL" remote add origin "$OL_BARE"
run_gsync --offline -y "$OL"
assert_exit 0 "$RUN_RC" "offline local first push exits 0"
git --git-dir="$OL_BARE" rev-parse --verify refs/heads/main >/dev/null 2>&1 && t_pass "offline local pushed" || t_fail "offline local pushed" "bare missing main"
echo more >> "$OL/f.txt"
run_gsync --offline -y "$OL"
assert_exit 0 "$RUN_RC" "offline local second sync exits 0"
[[ "$(git --git-dir="$OL_BARE" rev-parse HEAD)" == "$(git -C "$OL" rev-parse HEAD)" ]] && t_pass "offline local in sync" || t_fail "offline local in sync" "mismatch"

# file:// remote works offline too
FL_BARE="$TMPBASE/fl.git"; git init -q --bare "$FL_BARE"
git -C "$OL" remote add filebak "file://$FL_BARE"
echo again >> "$OL/f.txt"
run_gsync --offline -y "$OL"
assert_exit 0 "$RUN_RC" "offline file:// sync exits 0"
[[ "$(git --git-dir="$FL_BARE" rev-parse HEAD 2>/dev/null)" == "$(git -C "$OL" rev-parse HEAD)" ]] && t_pass "file:// remote in sync" || t_fail "file:// remote in sync" "mismatch"

# ---------------------------------------------------------------- 19: explicit remote selection + invalid flags
t_begin "remote selection"
run_gsync -y -r origin "$OL"
assert_exit 0 "$RUN_RC" "-r origin exits 0"
run_gsync -y -r no-such-remote "$OL"
assert_exit 2 "$RUN_RC" "-r missing remote exits 2"
run_gsync --provider bogus -y "$OL" >/dev/null 2>&1
assert_exit 2 "$RUN_RC" "bad provider exits 2"
run_gsync --visibility bogus -y "$OL" >/dev/null 2>&1
assert_exit 2 "$RUN_RC" "bad visibility exits 2"
# last mode wins
echo x >> "$OL/f.txt"
run_gsync -c -p -y --dry-run "$OL"
assert_exit 0 "$RUN_RC" "multi-mode last-wins exits 0"
assert_contains "$RUN_OUT" "Push" "push-only runs push step"

printf '\n==== RESULT: %d passed, %d failed ====\n' "$PASS" "$FAIL"
if (( FAIL > 0 )); then
  printf 'Failed:\n'; printf ' - %s\n' "${FAILED_TESTS[@]}"
  exit 1
fi
exit 0
