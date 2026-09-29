#!/usr/bin/env bash
#
# Test suite for gsync.
#
# Runs entirely offline against local bare repositories: no network, no
# gh/glab, no changes outside a private temp directory.
#
# Usage: tests/run.sh [filter]
#
# shellcheck disable=SC2329  # helpers/test functions are called indirectly
set -uo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
GSYNC="$ROOT/gsync"
FILTER="${1-}"

WORK=$(mktemp -d "${TMPDIR:-/tmp}/gsync-tests.XXXXXX") || exit 1
trap 'rm -rf "$WORK"' EXIT

# --------------------------------------------------------------------------
# Hermetic git environment: test identity only, no user/system config.
# --------------------------------------------------------------------------
export GIT_CONFIG_GLOBAL="$WORK/gitconfig"
export GIT_CONFIG_SYSTEM=/dev/null
export GIT_TERMINAL_PROMPT=0
unset GIT_DIR GIT_WORK_TREE GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL \
    GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS 2>/dev/null || true

cat > "$GIT_CONFIG_GLOBAL" <<'EOF'
[user]
	name = gsync tests
	email = tests@gsync.invalid
[init]
	defaultBranch = main
EOF

# --------------------------------------------------------------------------
# Assertion helpers (run inside a test subshell: a failure exits the test)
# --------------------------------------------------------------------------
fail_assert() {
    printf '\n      %s\n' "$1" >&2
    if [[ -n "${OUT-}" ]]; then
        printf '      ---- gsync output ----\n' >&2
        printf '%s\n' "$OUT" | sed 's/^/      | /' >&2
    fi
    exit 1
}

# assert_rc <expected>
assert_rc() {
    [[ "${RC-}" == "$1" ]] || fail_assert "expected exit code $1, got ${RC-}"
}

# assert_contains <needle>
assert_contains() {
    case "${OUT-}" in
        *"$1"*) return 0 ;;
        *) fail_assert "expected output to contain: $1" ;;
    esac
}

# assert_not_contains <needle>
assert_not_contains() {
    case "${OUT-}" in
        *"$1"*) fail_assert "expected output NOT to contain: $1" ;;
        *) return 0 ;;
    esac
}

# assert_file <path>
assert_file() {
    [[ -e "$1" ]] || fail_assert "expected file to exist: $1"
}

# assert_no_file <path>
assert_no_file() {
    [[ ! -e "$1" ]] || fail_assert "expected file to be absent: $1"
}

# assert_grep <extended-regex> <file>
assert_grep() {
    [[ -f "$2" ]] || fail_assert "expected file to exist: $2"
    grep -qE -- "$1" "$2" || fail_assert "expected /$1/ in $2: $(cat "$2" 2>/dev/null)"
}

# assert_eq <expected> <actual> <label>
assert_eq() {
    [[ "$1" == "$2" ]] || fail_assert "$3: expected '$1', got '$2'"
}

# --------------------------------------------------------------------------
# Running gsync
# --------------------------------------------------------------------------
RC=0
OUT=""

# g <args...>: run gsync with stdin closed (non-interactive) and capture
# stdout+stderr in $OUT, the exit code in $RC.
g() {
    local rc=0
    OUT=$("$GSYNC" "$@" </dev/null 2>&1) || rc=$?
    RC=$rc
}

# g_in <dir> <args...>: same, after cd'ing into <dir>.
g_in() {
    local dir="$1"
    shift
    local rc=0
    OUT=$(cd "$dir" && "$GSYNC" "$@" </dev/null 2>&1) || rc=$?
    RC=$rc
}

# --------------------------------------------------------------------------
# Fixtures
# --------------------------------------------------------------------------
# seed: $BARE (remote), $A (repo gsync syncs), $B (a second device).
seed() {
    base=$(mktemp -d "$WORK/fx.XXXXXX")
    BARE="$base/remote.git"
    A="$base/A"
    B="$base/B"

    git init -q --bare "$BARE"
    git -C "$BARE" symbolic-ref HEAD refs/heads/main
    git clone -q "$BARE" "$A" 2>/dev/null
    printf 'base\n' > "$A/note.md"
    git -C "$A" add -A
    git -C "$A" commit -qm "base"
    git -C "$A" push -q -u origin main
    git clone -q "$BARE" "$B" 2>/dev/null
}

# remote_change <content> [file]: commit+push a change from the second device.
remote_change() {
    local content="$1" file="${2:-note.md}"
    git -C "$B" pull -q --rebase origin main >/dev/null 2>&1 || true
    printf '%s\n' "$content" > "$B/$file"
    git -C "$B" add -A
    git -C "$B" commit -qm "remote: $file"
    git -C "$B" push -q origin main
}

# --------------------------------------------------------------------------
# Tests: CLI handling
# --------------------------------------------------------------------------
t_help() {
    g --help
    assert_rc 0
    assert_contains "Usage:"
    assert_contains "Exit codes:"
}

t_unknown_option() {
    seed
    g_in "$A" --bogus
    assert_rc 2
    assert_contains "Unknown option"
}

t_remote_without_value() {
    # regression: used to loop forever (shift 2 with a single argument)
    seed
    timeout 10 "$GSYNC" -r </dev/null >/dev/null 2>&1
    assert_eq 2 "$?" "exit code for '-r' without a value"
}

t_remote_missing() {
    seed
    g_in "$A" -r nosuchremote
    assert_rc 2
    assert_contains "remote 'nosuchremote' not found"
}

t_two_directories() {
    seed
    g_in "$A" . extra
    assert_rc 2
    assert_contains "only one directory_path"
}

t_missing_directory() {
    g "$WORK/does-not-exist"
    assert_rc 2
    assert_contains "not found"
}

# --------------------------------------------------------------------------
# Tests: new repositories
# --------------------------------------------------------------------------
t_new_repo_initial_commit() {
    local dir="$WORK/newproj"
    mkdir -p "$dir"
    printf 'hello\n' > "$dir/note.md"
    g -c "$dir"
    assert_rc 0
    assert_contains "Created initial commit"
    assert_eq "main" "$(git -C "$dir" branch --show-current)" "branch name"
    assert_eq "Initial commit" "$(git -C "$dir" log -1 --format=%s)" "first commit subject"
}

t_new_repo_empty_directory() {
    local dir="$WORK/emptydir"
    mkdir -p "$dir"
    g "$dir"
    assert_rc 0
    assert_file "$dir/.git"
    git -C "$dir" rev-parse -q --verify HEAD >/dev/null 2>&1 \
        && fail_assert "an empty directory must not produce a commit"
    assert_contains "No commits yet"
}

t_new_repo_no_remotes() {
    local dir="$WORK/noremote"
    mkdir -p "$dir"
    printf 'x\n' > "$dir/a.txt"
    g "$dir"
    assert_rc 0
    assert_contains "No remotes configured"
    assert_contains "Done."
}

t_missing_identity() {
    seed
    local cfg="$WORK/no-identity.gitconfig"
    printf '[user]\n\tuseConfigOnly = true\n' > "$cfg"
    printf 'change\n' >> "$A/note.md"
    RC=0
    OUT=$(env GIT_CONFIG_GLOBAL="$cfg" "$GSYNC" -c "$A" </dev/null 2>&1) || RC=$?
    assert_rc 1
    assert_contains "Git identity is not configured"
    # the change must still be present, uncommitted
    grep -q "change" "$A/note.md" || fail_assert "the local change was lost"
}

# --------------------------------------------------------------------------
# Tests: commit step
# --------------------------------------------------------------------------
t_commit_message_format() {
    seed
    printf 'new\n' > "$A/added.md"
    g_in "$A" -c
    assert_rc 0
    assert_contains "Committed 1 file(s)"
    git -C "$A" log -1 --format=%B > "$WORK/msg.txt"
    assert_grep '^Sync: [0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}$' "$WORK/msg.txt"
    assert_grep '^Changes:$' "$WORK/msg.txt"
    assert_grep '^added\.md$' "$WORK/msg.txt"
}

t_commit_clean_tree() {
    seed
    g_in "$A" -c
    assert_rc 0
    assert_contains "No local changes to commit"
    assert_not_contains "Committed"
}

t_commit_deletion() {
    seed
    rm "$A/note.md"
    g_in "$A" -c
    assert_rc 0
    assert_contains "Committed 1 file(s)"
    git -C "$A" cat-file -e HEAD:note.md 2>/dev/null \
        && fail_assert "the deleted file is still in HEAD"
    return 0
}

t_commit_from_subdirectory() {
    seed
    mkdir -p "$A/sub/deep"
    printf 'deep\n' > "$A/sub/deep/file.txt"
    g_in "$A/sub/deep" -c
    assert_rc 0
    assert_contains "Committed 1 file(s)"
    assert_file "$A/sub/deep/file.txt"
    git -C "$A" log -1 --format=%B > "$WORK/msg.txt"
    assert_grep 'sub/deep/file\.txt' "$WORK/msg.txt"
    assert_eq "" "$(git -C "$A" status --porcelain)" "worktree must be clean"
}

# --------------------------------------------------------------------------
# Tests: pull step
# --------------------------------------------------------------------------
t_pull_fresh_remote() {
    seed
    # make the remote empty again
    git init -q --bare "$BARE.bare"
    git -C "$A" remote set-url origin "$BARE.bare"
    g_in "$A" -u
    assert_rc 0
    assert_contains "no branches yet"
    assert_contains "Done."
}

t_pull_fast_forward() {
    seed
    remote_change "remote edit"
    g_in "$A" -u
    assert_rc 0
    assert_contains "Pull successful"
    assert_eq "remote edit" "$(cat "$A/note.md")" "pulled content"
}

t_pull_missing_branch_warns() {
    seed
    # the remote has a branch, just not the local one
    local other="$BARE.only-other"
    git init -q --bare "$other"
    git -C "$other" symbolic-ref HEAD refs/heads/other
    git -C "$B" push -q "$other" main:other
    git -C "$A" remote set-url origin "$other"
    g_in "$A" -u
    assert_rc 0
    assert_contains "has no branch 'main'"
    assert_contains "Pull skipped"
}

t_pull_untracked_collision() {
    seed
    # the remote adds a file that exists locally as untracked
    printf 'local version\n' > "$A/shared.md"
    remote_change "remote version" shared.md
    g_in "$A" -u
    assert_rc 0
    assert_contains "kept both versions"
    assert_contains "shared.md -> shared.md.gsync-bak"
    assert_eq "remote version" "$(cat "$A/shared.md")" "pulled copy"
    assert_eq "local version" "$(cat "$A/shared.md.gsync-bak")" "kept local copy"
}

t_pull_preserves_dirty_worktree() {
    seed
    printf 'uncommitted edit\n' >> "$A/note.md"
    remote_change "remote file" other.md
    g_in "$A" -u
    assert_rc 0
    assert_contains "Pull successful"
    grep -q "uncommitted edit" "$A/note.md" || fail_assert "local edit was lost"
    assert_file "$A/other.md"
    assert_eq "M" "$(git -C "$A" status --porcelain | cut -c1-2 | tr -d ' ')" "file still modified"
}

t_pull_dirty_conflict_is_reported() {
    # git exits 0 from `rebase --autostash` even when the stashed changes
    # could not be re-applied; gsync must notice instead of claiming success.
    seed
    printf 'uncommitted edit\n' >> "$A/note.md"
    remote_change "remote edit"
    g_in "$A" -u
    assert_rc 1
    assert_contains "re-applied on top of it"
    assert_contains "conflict markers"
    assert_contains "stash"
    assert_not_contains "Pull successful"
    assert_not_contains "Step: Push"
    # and it must refuse to commit the conflict markers afterwards
    g_in "$A" -c
    assert_rc 1
    assert_contains "Unresolved conflict markers"
}

t_pull_conflict_reports_rebase() {
    seed
    remote_change "remote edit"
    printf 'local edit\n' >> "$A/note.md"
    g_in "$A"
    assert_rc 1
    assert_contains "stopped on conflicts"
    assert_contains "git rebase --continue"
    assert_contains "pull failed, so push is skipped"
    # a follow-up run must refuse instead of making things worse
    g_in "$A" -c
    assert_rc 1
    assert_contains "already in progress"
}

t_pull_refuses_unfinished_merge() {
    seed
    git -C "$A" merge --no-commit --no-ff origin/main >/dev/null 2>&1 || true
    git -C "$A" rev-parse -q --verify MERGE_HEAD >/dev/null 2>&1 || seed_merge_fallback "$A"
    g_in "$A" -c
    assert_rc 1
    assert_contains "already in progress"
}

seed_merge_fallback() {
    # nothing to merge in a clean tree: create a merge state artificially
    git -C "$1" update-ref refs/heads/side HEAD
    git -C "$1" checkout -q side
    printf 'side\n' > "$1/side.txt"
    git -C "$1" add -A
    git -C "$1" commit -qm side
    git -C "$1" checkout -q main
    git -C "$1" merge --no-commit --no-ff side >/dev/null 2>&1 || true
}

# --------------------------------------------------------------------------
# Tests: push step
# --------------------------------------------------------------------------
t_push_creates_branch_and_tracking() {
    seed
    g_in "$A"
    assert_rc 0
    assert_not_contains "Push failed"
    local remote_head
    remote_head=$(git -C "$BARE" rev-parse refs/heads/main)
    assert_eq "$(git -C "$A" rev-parse HEAD)" "$remote_head" "remote branch head"
    assert_eq "origin" "$(git -C "$A" config branch.main.remote)" "upstream remote"
}

t_push_divergence_requires_force() {
    seed
    printf 'A work\n' >> "$A/note.md"
    git -C "$A" commit -qam "A local"
    remote_change "B work"
    g_in "$A" -p
    assert_rc 1
    assert_contains "Push rejected"
    assert_contains "Skipping 'origin'"
    assert_contains "Done with errors"
    # remote must be untouched
    assert_eq "B work" "$(git -C "$BARE" show refs/heads/main:note.md | tail -1)" "remote content"
}

t_push_force_succeeds() {
    seed
    printf 'A work\n' >> "$A/note.md"
    git -C "$A" commit -qam "A local"
    remote_change "B work"
    g_in "$A" -p -f
    assert_rc 0
    assert_contains "Force push complete"
    assert_contains "Done."
    assert_eq "$(git -C "$A" rev-parse HEAD)" "$(git -C "$BARE" rev-parse refs/heads/main)" \
        "remote head after force push"
}

t_push_refuses_rewind() {
    seed
    # B moves ahead; A has nothing to push
    remote_change "B ahead"
    git -C "$A" fetch -q origin
    g_in "$A" -p
    assert_rc 1
    assert_contains "commit(s) ahead of you"
    assert_not_contains "Force push"
    # -f must not rewind the remote either
    g_in "$A" -p -f
    assert_rc 1
    assert_contains "commit(s) ahead of you"
    assert_eq "B ahead" "$(git -C "$BARE" show refs/heads/main:note.md | tail -1)" "remote content"
}

t_push_unreachable_remote() {
    seed
    git -C "$A" remote set-url origin "$WORK/no-such-remote.git"
    printf 'x\n' > "$A/new.md"
    git -C "$A" add -A
    git -C "$A" commit -qm "local only"
    g_in "$A" -p
    assert_rc 1
    assert_contains "Cannot reach 'origin'"
    assert_not_contains "Force push"
    assert_contains "Done with errors"
}

t_push_update_without_remotes() {
    seed
    git -C "$A" remote remove origin
    g_in "$A" -p
    assert_rc 2
    assert_contains "no git remotes"
    g_in "$A" -u
    assert_rc 2
    assert_contains "no git remotes"
}

t_push_multiple_remotes() {
    seed
    local second="$BARE.second"
    git init -q --bare "$second"
    git -C "$second" symbolic-ref HEAD refs/heads/main
    git -C "$A" remote add mirror "$second"
    printf 'multi\n' > "$A/multi.md"
    g_in "$A" -cp
    assert_rc 0
    assert_contains "Pushing to 'origin'"
    assert_contains "Pushing to 'mirror'"
    assert_not_contains "Step: Pull"
    local head
    head=$(git -C "$A" rev-parse HEAD)
    assert_eq "$head" "$(git -C "$BARE" rev-parse refs/heads/main)" "origin head"
    assert_eq "$head" "$(git -C "$second" rev-parse refs/heads/main)" "mirror head"
}

# --------------------------------------------------------------------------
# Tests: modes and repository states
# --------------------------------------------------------------------------
t_mode_commit_only_ignores_remote() {
    seed
    printf 'local only\n' > "$A/local.md"
    g_in "$A" -c
    assert_rc 0
    assert_not_contains "Step: Pull"
    assert_not_contains "Step: Push"
    git -C "$BARE" rev-parse -q --verify refs/heads/main >/dev/null 2>&1 \
        || fail_assert "remote should be untouched"
    # no commit was pushed, so remote and local must differ
    [[ "$(git -C "$A" rev-parse HEAD)" != "$(git -C "$BARE" rev-parse refs/heads/main)" ]] \
        || fail_assert "commit-only must not push"
}

t_mode_update_only_works() {
    seed
    remote_change "remote only" other.md
    printf 'dirty\n' >> "$A/note.md"
    g_in "$A" -u
    assert_rc 0
    assert_contains "Step: Pull"
    assert_not_contains "Step: Push"
    assert_not_contains "Step: Commit"
}

t_interactive_force_prompt() {
    # Needs a pty to make gsync believe stdin is a terminal; skip gracefully
    # where util-linux' `script -e` semantics are unavailable.
    command -v script >/dev/null 2>&1 || return 0
    script -qec 'true' /dev/null >/dev/null 2>&1 || return 0

    seed
    printf 'A work\n' >> "$A/note.md"
    git -C "$A" commit -qam "A local"
    remote_change "B work"

    # declining the prompt must count as a failure and leave the remote alone
    local rc=0
    OUT=$(printf 'n\n' | script -qec "cd '$A' && '$GSYNC' -p" /dev/null 2>&1) || rc=$?
    RC=$rc
    assert_rc 1
    assert_contains "Force push to 'origin'"
    assert_contains "Skipping 'origin'"
    assert_eq "B work" "$(git -C "$BARE" show refs/heads/main:note.md | tail -1)" "remote content"

    # accepting it must force-push
    rc=0
    OUT=$(printf 'y\n' | script -qec "cd '$A' && '$GSYNC' -p" /dev/null 2>&1) || rc=$?
    RC=$rc
    assert_rc 0
    assert_contains "Force push complete"
    assert_eq "$(git -C "$A" rev-parse HEAD)" "$(git -C "$BARE" rev-parse refs/heads/main)" \
        "remote head after the confirmed force push"
}

t_detached_head() {
    seed
    git -C "$A" checkout -q --detach HEAD
    g_in "$A"
    assert_rc 2
    assert_contains "detached HEAD"
}

t_bare_repository_rejected() {
    local bare="$WORK/rejected.git"
    git init -q --bare "$bare"
    g "$bare"
    assert_rc 2
    assert_contains "bare repository"
}

t_master_branch_end_to_end() {
    local base dir bare
    base=$(mktemp -d "$WORK/fx.XXXXXX")
    bare="$base/remote.git"
    dir="$base/M"
    git init -q --bare "$bare"
    git -C "$bare" symbolic-ref HEAD refs/heads/master
    git clone -q "$bare" "$dir" 2>/dev/null
    git -C "$dir" symbolic-ref HEAD refs/heads/master
    printf 'base\n' > "$dir/note.md"
    git -C "$dir" add -A
    git -C "$dir" commit -qm base
    git -C "$dir" remote set-url origin "$bare"
    g_in "$dir"
    assert_rc 0
    assert_contains "Pushing to 'origin' / 'master'"
    assert_eq "origin/master" \
        "$(git -C "$dir" rev-parse --abbrev-ref --symbolic-full-name '@{upstream}' 2>/dev/null)" \
        "upstream of master"
    assert_eq "$(git -C "$dir" rev-parse HEAD)" "$(git -C "$bare" rev-parse refs/heads/master)" \
        "master head on remote"
}

t_upstream_is_configured() {
    seed
    git -C "$A" config --unset branch.main.remote 2>/dev/null || true
    git -C "$A" config --unset branch.main.merge 2>/dev/null || true
    printf 'upstream\n' > "$A/up.md"
    g_in "$A"
    assert_rc 0
    assert_contains "Tracking 'origin/main'"
    assert_eq "origin" "$(git -C "$A" config branch.main.remote)" "upstream remote"
    assert_eq "refs/heads/main" "$(git -C "$A" config branch.main.merge)" "upstream merge ref"
}

t_no_cli_tooling_for_creating_remotes() {
    seed
    local bindir="$WORK/nobin" t p
    mkdir -p "$bindir"
    for t in bash sh git date awk grep sed head tr mv ls cp rm mkdir sort wc mktemp dirname; do
        p=$(command -v "$t" 2>/dev/null) && ln -sf "$p" "$bindir/$t"
    done
    RC=0
    OUT=$(env PATH="$bindir" "$GSYNC" -C "$A" </dev/null 2>&1) || RC=$?
    assert_rc 2
    assert_contains "no authenticated provider CLI"
}

t_git_is_required() {
    seed
    local bindir="$WORK/nogit" t p
    mkdir -p "$bindir"
    for t in bash sh awk grep sed head tr mv ls cp rm mkdir sort wc mktemp dirname date; do
        p=$(command -v "$t" 2>/dev/null) && ln -sf "$p" "$bindir/$t"
    done
    RC=0
    OUT=$(env PATH="$bindir" "$GSYNC" "$A" </dev/null 2>&1) || RC=$?
    assert_rc 2
    assert_contains "git is not installed"
}

# --------------------------------------------------------------------------
# Tests: quality gates
# --------------------------------------------------------------------------
t_shellcheck_clean() {
    command -v shellcheck >/dev/null 2>&1 || return 0
    local out=""
    out=$(shellcheck -S style "$GSYNC" "$ROOT/tests/run.sh" 2>&1) || {
        printf '%s\n' "$out" | sed 's/^/      | /' >&2
        fail_assert "shellcheck reported findings"
    }
    return 0
}

t_script_is_executable() {
    [[ -x "$GSYNC" ]] || fail_assert "$GSYNC is not executable"
    assert_eq "#!/usr/bin/env bash" "$(head -n 1 "$GSYNC")" "shebang"
}

t_readme_documents_exit_codes() {
    assert_grep 'Exit codes|exit code' "$ROOT/README.md"
}

# --------------------------------------------------------------------------
# Runner
# --------------------------------------------------------------------------
TESTS=0
FAILURES=0

run_test() {
    local name="$1"
    shift
    if [[ -n "$FILTER" && "$name" != *"$FILTER"* ]]; then
        return 0
    fi
    TESTS=$((TESTS + 1))
    printf '%-58s' "$name"
    if ( "$@" ); then
        printf 'ok\n'
    else
        printf 'FAILED\n'
        FAILURES=$((FAILURES + 1))
    fi
}

printf 'gsync test suite (work dir: %s)\n\n' "$WORK"

run_test "help exits 0 and shows usage"            t_help
run_test "unknown option exits 2"                  t_unknown_option
run_test "-r without value exits 2 (no hang)"      t_remote_without_value
run_test "-r with unknown remote exits 2"          t_remote_missing
run_test "two directory arguments exit 2"          t_two_directories
run_test "missing directory exits 2"               t_missing_directory

run_test "new repo: initial commit on main"        t_new_repo_initial_commit
run_test "new repo: empty directory is a no-op"    t_new_repo_empty_directory
run_test "new repo: no remotes still succeeds"     t_new_repo_no_remotes
run_test "missing identity fails loudly"           t_missing_identity

run_test "commit: README message format"           t_commit_message_format
run_test "commit: clean tree is a no-op"           t_commit_clean_tree
run_test "commit: deletions are committed"         t_commit_deletion
run_test "commit: from a subdirectory"             t_commit_from_subdirectory

run_test "pull: fresh remote skips gracefully"     t_pull_fresh_remote
run_test "pull: fast-forward"                      t_pull_fast_forward
run_test "pull: missing branch warns"              t_pull_missing_branch_warns
run_test "pull: untracked collision keeps both"    t_pull_untracked_collision
run_test "pull: dirty worktree survives"           t_pull_preserves_dirty_worktree
run_test "pull: unapplicable stash is reported"    t_pull_dirty_conflict_is_reported
run_test "pull: conflict explains rebase"          t_pull_conflict_reports_rebase
run_test "pull: refuses while a merge is pending"  t_pull_refuses_unfinished_merge

run_test "push: fresh remote + upstream tracking"  t_push_creates_branch_and_tracking
run_test "push: divergence needs explicit force"   t_push_divergence_requires_force
run_test "push: -f force-pushes with lease"        t_push_force_succeeds
run_test "push: never rewinds a newer remote"      t_push_refuses_rewind
run_test "push: unreachable remote, no force"      t_push_unreachable_remote
run_test "push: -p/-u need a remote"               t_push_update_without_remotes
run_test "push: all remotes, -cp skips pull"       t_push_multiple_remotes

run_test "mode: -c never touches the remote"       t_mode_commit_only_ignores_remote
run_test "mode: -u pulls without committing"       t_mode_update_only_works
run_test "prompt: interactive force confirmation"  t_interactive_force_prompt
run_test "state: detached HEAD exits 2"            t_detached_head
run_test "state: bare repository exits 2"          t_bare_repository_rejected
run_test "state: master branch end-to-end"         t_master_branch_end_to_end
run_test "state: upstream is configured"           t_upstream_is_configured
run_test "create: no provider CLI exits 2"         t_no_cli_tooling_for_creating_remotes
run_test "environment: git required"               t_git_is_required

run_test "quality: shellcheck clean"               t_shellcheck_clean
run_test "quality: script is executable"           t_script_is_executable
run_test "quality: README documents exit codes"    t_readme_documents_exit_codes

printf '\n%d test(s), %d failure(s)\n' "$TESTS" "$FAILURES"
if ((TESTS == 0)); then
    printf 'no tests matched the filter\n' >&2
    exit 2
fi
exit $((FAILURES > 0 ? 1 : 0))
