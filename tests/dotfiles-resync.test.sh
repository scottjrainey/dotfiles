#!/usr/bin/env bash
# Behavior tests for home/.local/bin/dotfiles-resync.sh against real git repos
# and local bare remotes. Intent: after a dotfiles merge the live clone either
# fast-forwards or is reported as lagging, and uncommitted or unpushed work is
# never touched (the task's goal).
set -u

# shellcheck source=tests/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
fm_git_identity

TOOL="$FM_BIN_DIR/dotfiles-resync.sh"
[ -x "$TOOL" ] || fail "tool missing or not executable at $TOOL"
TMP_ROOT=$(fm_test_tmproot dotfiles-resync) || fail "could not create a temp root"

# new_case: bare remote with one commit on main, a clone of it, and a second
# clone (the "merger") used to land more commits on the remote.
new_case() {
  local d
  d=$(mktemp -d "$TMP_ROOT/case.XXXXXX") || return 1
  git init -q --bare -b main "$d/remote.git"
  git clone -q "$d/remote.git" "$d/merger" 2>/dev/null
  printf 'one\n' > "$d/merger/a.txt"; printf 'x\n' > "$d/merger/b.txt"
  git -C "$d/merger" add . && git -C "$d/merger" commit -q -m one && git -C "$d/merger" push -q origin main
  git clone -q "$d/remote.git" "$d/clone"
  echo "$d"
}

# land <case> <file> <content>: a "merged PR" on the remote
land() {
  printf '%s\n' "$3" > "$1/merger/$2"
  git -C "$1/merger" add . && git -C "$1/merger" commit -q -m "change $2" && git -C "$1/merger" push -q origin main
}

run() { "$TOOL" "$@" 2>&1; }

# clean clone behind: fast-forwards, says to rebuild, rerun is a no-op
d=$(new_case); land "$d" a.txt two
out=$(run "$d/clone"); code=$?
expect_code 0 "$code" "clean behind clone"
assert_contains "$out" "fast-forwarded 1 commit(s) to origin/main" "reports the move"
assert_contains "$out" "./rebuild.sh" "tells the user to rebuild"
[ "$(git -C "$d/clone" rev-parse HEAD)" = "$(git -C "$d/remote.git" rev-parse main)" ] || fail "clone not at remote tip"
out=$(run "$d/clone"); code=$?
expect_code 0 "$code" "rerun"
assert_contains "$out" "up to date with origin/main" "rerun is a no-op"
assert_not_contains "$out" "rebuild" "no rebuild hint when nothing moved"
pass "fast-forwards a clean clone and a rerun is quiet"

# uncommitted edit to a file the merge also changes: untouched, lags
d=$(new_case); land "$d" a.txt two
printf 'my local edit\n' > "$d/clone/a.txt"
before=$(git -C "$d/clone" rev-parse HEAD)
out=$(run "$d/clone"); code=$?
expect_code 3 "$code" "dirty clone"
assert_contains "$out" "LAGS" "says it lags"
assert_contains "$out" "uncommitted" "names the reason"
[ "$(git -C "$d/clone" rev-parse HEAD)" = "$before" ] || fail "HEAD moved on a dirty clone"
[ "$(cat "$d/clone/a.txt")" = "my local edit" ] || fail "local edit was changed"
pass "leaves an uncommitted edit and HEAD alone and reports the lag"

# staged edit to an unrelated file: also untouched
d=$(new_case); land "$d" a.txt two
printf 'staged\n' > "$d/clone/b.txt"; git -C "$d/clone" add b.txt
before=$(git -C "$d/clone" rev-parse HEAD)
out=$(run "$d/clone"); code=$?
expect_code 3 "$code" "staged clone"
[ "$(git -C "$d/clone" rev-parse HEAD)" = "$before" ] || fail "HEAD moved with a staged change"
[ "$(git -C "$d/clone" diff --cached --name-only)" = "b.txt" ] || fail "staged change lost"
pass "leaves a staged change alone"

# untracked file that collides with an incoming file: git refuses, nothing lost
d=$(new_case); land "$d" new.txt incoming
printf 'mine\n' > "$d/clone/new.txt"
before=$(git -C "$d/clone" rev-parse HEAD)
out=$(run "$d/clone"); code=$?
expect_code 3 "$code" "untracked collision"
assert_contains "$out" "refused" "reports git's refusal"
[ "$(cat "$d/clone/new.txt")" = "mine" ] || fail "untracked file overwritten"
[ "$(git -C "$d/clone" rev-parse HEAD)" = "$before" ] || fail "HEAD moved despite refusal"
pass "an untracked file that would be overwritten stops the move"

# an unrelated untracked file does not block the move
d=$(new_case); land "$d" a.txt two
printf 'scratch\n' > "$d/clone/notes.txt"
out=$(run "$d/clone"); code=$?
expect_code 0 "$code" "unrelated untracked file"
[ "$(cat "$d/clone/notes.txt")" = "scratch" ] || fail "untracked file lost"
pass "an unrelated untracked file is kept and does not block"

# diverged: untouched, lags, local commit survives
d=$(new_case); land "$d" a.txt two
printf 'local\n' > "$d/clone/c.txt"; git -C "$d/clone" add c.txt; git -C "$d/clone" commit -q -m local
before=$(git -C "$d/clone" rev-parse HEAD)
out=$(run "$d/clone"); code=$?
expect_code 3 "$code" "diverged"
assert_contains "$out" "diverged" "says diverged"
[ "$(git -C "$d/clone" rev-parse HEAD)" = "$before" ] || fail "diverged clone moved"
pass "does not touch a diverged clone"

# ahead only: not a lag, nothing pulled
d=$(new_case)
printf 'local\n' > "$d/clone/c.txt"; git -C "$d/clone" add c.txt; git -C "$d/clone" commit -q -m local
before=$(git -C "$d/clone" rev-parse HEAD)
out=$(run "$d/clone"); code=$?
expect_code 0 "$code" "ahead only"
assert_contains "$out" "1 local commit(s) not on origin/main" "reports unpushed commit"
[ "$(git -C "$d/clone" rev-parse HEAD)" = "$before" ] || fail "ahead clone moved"
pass "unpushed commits are reported, not treated as a lag"

# on another branch
d=$(new_case); land "$d" a.txt two
git -C "$d/clone" checkout -q -b topic
out=$(run "$d/clone"); code=$?
expect_code 3 "$code" "off-default branch"
assert_contains "$out" "on topic, not main" "names the branch"
[ "$(git -C "$d/clone" symbolic-ref --short HEAD)" = topic ] || fail "branch changed"
pass "leaves a clone on another branch alone"

# mid-merge
d=$(new_case); land "$d" a.txt two
git -C "$d/clone" checkout -q -b side; printf 's\n' > "$d/clone/s.txt"; git -C "$d/clone" add s.txt; git -C "$d/clone" commit -q -m side
git -C "$d/clone" checkout -q main
printf 'm\n' > "$d/clone/m.txt"; git -C "$d/clone" add m.txt; git -C "$d/clone" commit -q -m m
printf 'conflict-a\n' > "$d/clone/f.txt"; git -C "$d/clone" add f.txt; git -C "$d/clone" commit -q -m fa
git -C "$d/clone" checkout -q side; printf 'conflict-b\n' > "$d/clone/f.txt"; git -C "$d/clone" add f.txt; git -C "$d/clone" commit -q -m fb
git -C "$d/clone" checkout -q main
git -C "$d/clone" merge side >/dev/null 2>&1 || true
[ -e "$d/clone/.git/MERGE_HEAD" ] || fail "test setup: no merge in progress"
out=$(run "$d/clone"); code=$?
expect_code 3 "$code" "mid-merge"
assert_contains "$out" "MERGE_HEAD operation is in progress" "names the operation"
pass "leaves a clone mid-merge alone"

# unreachable remote is never reported as current
d=$(new_case); land "$d" a.txt two
git -C "$d/clone" remote set-url origin "$d/does-not-exist.git"
before=$(git -C "$d/clone" rev-parse HEAD)
out=$(run "$d/clone"); code=$?
expect_code 3 "$code" "unreachable remote"
assert_contains "$out" "cannot judge: fetching origin failed" "says it could not check"
assert_not_contains "$out" "up to date" "does not claim current"
[ "$(git -C "$d/clone" rev-parse HEAD)" = "$before" ] || fail "HEAD moved"
pass "an unreachable remote is reported, not called up to date"

# --check reports behind as lag without moving; --no-fetch sees only the last fetch
d=$(new_case); land "$d" a.txt two
before=$(git -C "$d/clone" rev-parse HEAD)
out=$(run --no-fetch "$d/clone"); code=$?
expect_code 0 "$code" "no-fetch before any fetch"
assert_contains "$out" "up to date" "no-fetch trusts the last-fetched ref"
out=$(run --check "$d/clone"); code=$?
expect_code 3 "$code" "check mode"
assert_contains "$out" "would fast-forward" "check says it would move"
[ "$(git -C "$d/clone" rev-parse HEAD)" = "$before" ] || fail "--check moved HEAD"
pass "--check never moves, --no-fetch stays offline"

# one lagging clone does not stop the others, and the exit code reflects it
d=$(new_case); land "$d" a.txt two
git clone -q "$d/remote.git" "$d/second"; land "$d" a.txt three
printf 'e\n' > "$d/clone/a.txt"
out=$(run "$d/clone" "$d/second"); code=$?
expect_code 3 "$code" "mixed"
assert_contains "$out" "clone: LAGS" "dirty one reported"
assert_contains "$out" "second: fast-forwarded" "clean one still moved"
pass "a lagging clone does not stop the others"

# unknown option
run --bogus >/dev/null; expect_code 2 $? "unknown option"
pass "rejects an unknown option"
