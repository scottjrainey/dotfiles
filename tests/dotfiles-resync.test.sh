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
[ "$(git -C "$d/clone" show :b.txt)" = "staged" ] || fail "staged blob changed"
[ "$(cat "$d/clone/b.txt")" = "staged" ] || fail "worktree copy of staged file changed"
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
before=$(git -C "$d/clone" rev-parse HEAD); main_before=$(git -C "$d/clone" rev-parse main)
out=$(run "$d/clone"); code=$?
expect_code 3 "$code" "off-default branch"
assert_contains "$out" "on topic, not main" "names the branch"
[ "$(git -C "$d/clone" symbolic-ref --short HEAD)" = topic ] || fail "branch changed"
[ "$(git -C "$d/clone" rev-parse HEAD)" = "$before" ] || fail "HEAD moved off-branch"
[ "$(git -C "$d/clone" rev-parse main)" = "$main_before" ] || fail "local main branch moved"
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
before=$(git -C "$d/clone" rev-parse HEAD); wt_before=$(cat "$d/clone/f.txt")
out=$(run "$d/clone"); code=$?
expect_code 3 "$code" "mid-merge"
assert_contains "$out" "MERGE_HEAD operation is in progress" "names the operation"
[ "$(git -C "$d/clone" rev-parse HEAD)" = "$before" ] || fail "HEAD moved mid-merge"
[ "$(cat "$d/clone/f.txt")" = "$wt_before" ] || fail "conflicted file changed"
[ -e "$d/clone/.git/MERGE_HEAD" ] || fail "merge state discarded"
pass "leaves a clone mid-merge alone"

# unreachable remote is never reported as current
d=$(new_case); land "$d" a.txt two
git -C "$d/clone" remote set-url origin "$d/does-not-exist.git"
before=$(git -C "$d/clone" rev-parse HEAD)
out=$(run "$d/clone"); code=$?
expect_code 3 "$code" "unreachable remote"
assert_contains "$out" "cannot judge: asking origin for its default branch failed" "says it could not check"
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
assert_contains "$out" "not guaranteed" "check does not promise the update"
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

# ignored file that collides with an incoming path: git would replace it
# silently without --no-overwrite-ignore, so it must survive and block the move
d=$(new_case); printf 'ign.txt\n' > "$d/clone/.git/info/exclude"
land "$d" ign.txt incoming
printf 'mine\n' > "$d/clone/ign.txt"
before=$(git -C "$d/clone" rev-parse HEAD)
out=$(run "$d/clone"); code=$?
expect_code 3 "$code" "ignored collision"
[ "$(cat "$d/clone/ign.txt")" = "mine" ] || fail "ignored file overwritten"
[ "$(git -C "$d/clone" rev-parse HEAD)" = "$before" ] || fail "HEAD moved over an ignored file"
pass "an ignored file that would be overwritten stops the move"

# merge.autoStash must not let a dirty clone move
d=$(new_case); land "$d" a.txt two
git -C "$d/clone" config merge.autoStash true
printf 'edit\n' > "$d/clone/b.txt"
before=$(git -C "$d/clone" rev-parse HEAD)
run "$d/clone" >/dev/null; code=$?
expect_code 3 "$code" "autostash config"
[ "$(git -C "$d/clone" rev-parse HEAD)" = "$before" ] || fail "moved under merge.autoStash"
[ -z "$(git -C "$d/clone" stash list)" ] || fail "something was stashed"
pass "merge.autoStash does not move a dirty clone"

# A paused multi-commit cherry-pick (sequencer) blocks the move. The fixture is
# otherwise eligible: clean, on main, behind only. p2 conflicts because it
# modifies a file p1 added, and resetting the conflict clears CHERRY_PICK_HEAD
# but leaves the sequencer holding the pending p3.
d=$(new_case); land "$d" z.txt more
git -C "$d/clone" checkout -q -b pick
printf 'p1\n' > "$d/clone/p.txt"; git -C "$d/clone" add p.txt; git -C "$d/clone" commit -q -m p1
printf 'p2\n' > "$d/clone/p.txt"; git -C "$d/clone" commit -q -am p2
printf 'p3\n' > "$d/clone/q.txt"; git -C "$d/clone" add q.txt; git -C "$d/clone" commit -q -m p3
git -C "$d/clone" checkout -q main
git -C "$d/clone" cherry-pick pick~1 pick >/dev/null 2>&1 || true
git -C "$d/clone" reset -q --hard HEAD
[ ! -e "$d/clone/.git/CHERRY_PICK_HEAD" ] || fail "test setup: per-commit marker still present"
[ -d "$d/clone/.git/sequencer" ] || fail "test setup: no sequencer state"
[ -z "$(git -C "$d/clone" status --porcelain --untracked-files=no)" ] || fail "test setup: tree not clean"
before=$(git -C "$d/clone" rev-parse HEAD)
out=$(run "$d/clone"); code=$?
expect_code 3 "$code" "sequencer"
assert_contains "$out" "sequencer operation is in progress" "names the sequencer"
[ "$(git -C "$d/clone" rev-parse HEAD)" = "$before" ] || fail "HEAD moved with a pending sequencer"
[ -d "$d/clone/.git/sequencer" ] || fail "sequencer state discarded"
pass "leaves a clone with a paused multi-commit pick alone"

# the remote's default branch was renamed: a stale origin/HEAD must not look current
d=$(new_case)
git -C "$d/merger" checkout -q -b trunk; land "$d" a.txt two
git -C "$d/merger" push -q origin trunk
git -C "$d/remote.git" symbolic-ref HEAD refs/heads/trunk
before=$(git -C "$d/clone" rev-parse HEAD)
out=$(run "$d/clone"); code=$?
expect_code 3 "$code" "renamed default branch"
assert_contains "$out" "on main, not trunk" "uses the remote's current default"
[ "$(git -C "$d/clone" rev-parse HEAD)" = "$before" ] || fail "clone moved"
pass "a renamed remote default branch is noticed, not hidden by a cached ref"

# a subdirectory or a bare repo is not a clone
d=$(new_case); land "$d" a.txt two
mkdir "$d/clone/sub"
before=$(git -C "$d/clone" rev-parse HEAD)
out=$(run "$d/clone/sub" "$d/remote.git"); code=$?
expect_code 3 "$code" "non-roots"
assert_contains "$out" "sub: LAGS - cannot judge: not the root" "subdirectory refused"
assert_contains "$out" "remote.git: LAGS - cannot judge: not the root" "bare repo refused"
[ "$(git -C "$d/clone" rev-parse HEAD)" = "$before" ] || fail "parent clone moved via subdirectory"
pass "refuses a subdirectory of a clone and a bare repository"

# no arguments: ~/.dotfiles moves, ~/.dotfiles-private is only reported
d=$(new_case); land "$d" a.txt two
git clone -q "$d/remote.git" "$d/private"
land "$d" a.txt three
mkdir "$d/home"; ln -s "$d/clone" "$d/home/.dotfiles"; ln -s "$d/private" "$d/home/.dotfiles-private"
pbefore=$(git -C "$d/private" rev-parse HEAD)
pobjects=$(git -C "$d/private" count-objects -v | tr '\n' ' ')
out=$(HOME="$d/home" "$TOOL" 2>&1); code=$?
expect_code 3 "$code" "default run"
assert_contains "$out" "clone: fast-forwarded" "public clone moved"
assert_contains "$out" "private: LAGS" "private lag reported"
assert_contains "$out" "by default" "says it is not updated by default"
[ "$(git -C "$d/private" rev-parse HEAD)" = "$pbefore" ] || fail "private clone moved by default"
[ ! -e "$d/private/.git/FETCH_HEAD" ] || fail "private clone was fetched into (FETCH_HEAD written)"
[ "$(git -C "$d/private" count-objects -v | tr '\n' ' ')" = "$pobjects" ] || fail "private clone received objects"
[ "$(git -C "$d/private" rev-parse origin/main)" = "$pbefore" ] || fail "private tracking ref moved"
out=$(HOME="$d/home" "$TOOL" "$d/private" 2>&1); code=$?
expect_code 0 "$code" "explicit private"
assert_contains "$out" "private: fast-forwarded" "named private clone moves"
pass "private clone is inspect-only by default and moves when named"

# a fetch refspec that maps heads onto local branches must not move one before
# the safety checks: the clone is on topic, and local branch main must stay put
d=$(new_case); land "$d" a.txt two
git -C "$d/clone" config --replace-all remote.origin.fetch '+refs/heads/*:refs/heads/*'
git -C "$d/clone" checkout -q -b topic
main_before=$(git -C "$d/clone" rev-parse main)
run "$d/clone" >/dev/null; code=$?
expect_code 3 "$code" "mapped fetch"
[ "$(git -C "$d/clone" rev-parse main)" = "$main_before" ] || fail "configured fetch mapping moved local main"
pass "a configured fetch mapping cannot move a local branch"

# another fetch landing in FETCH_HEAD cannot redirect the update
d=$(new_case); land "$d" a.txt two
git -C "$d/merger" checkout -q -b other; land "$d" o.txt other; git -C "$d/merger" push -q origin other
git -C "$d/clone" config remote.origin.fetch '+refs/heads/other:refs/remotes/origin/other'
out=$(run "$d/clone"); code=$?
expect_code 0 "$code" "mapped to another branch"
[ "$(git -C "$d/clone" rev-parse HEAD)" = "$(git -C "$d/remote.git" rev-parse main)" ] || fail "clone not at the default branch tip"
[ ! -e "$d/clone/o.txt" ] || fail "another branch's content was merged"
pass "the update lands on the default branch even when fetch is mapped elsewhere"

# the remote's default branch advances between discovery (ls-remote) and the
# fetch: the update must be refused, not applied to a commit nobody advertised.
# A git wrapper advances the bare remote just before the first fetch.
d=$(new_case); land "$d" a.txt two
REAL_GIT=$(command -v git)
fb=$(fm_fakebin "$d")
cat > "$fb/git" <<EOS
#!/usr/bin/env bash
for a in "\$@"; do
  if [ "\$a" = fetch ] && [ ! -e "$d/advanced" ]; then
    : > "$d/advanced"
    printf 'late\\n' > "$d/merger/late.txt"
    "$REAL_GIT" -C "$d/merger" add late.txt
    "$REAL_GIT" -C "$d/merger" commit -q -m late
    "$REAL_GIT" -C "$d/merger" push -q origin main
  fi
done
exec "$REAL_GIT" "\$@"
EOS
chmod +x "$fb/git"
before=$(git -C "$d/clone" rev-parse HEAD)
out=$(PATH="$fb:$PATH" "$TOOL" "$d/clone" 2>&1); code=$?
[ -e "$d/advanced" ] || fail "test setup: wrapper never advanced the remote"
expect_code 3 "$code" "tip moved before fetch"
assert_contains "$out" "moved during the check" "names the race"
[ "$(git -C "$d/clone" rev-parse HEAD)" = "$before" ] || fail "HEAD moved to an unadvertised commit"
[ ! -e "$d/clone/late.txt" ] || fail "unadvertised content reached the worktree"
pass "refuses an update when the remote tip changes between discovery and fetch"

# configured pruning must not delete unrelated local refs during the fetch
d=$(new_case); land "$d" a.txt two
git -C "$d/clone" tag mine
git -C "$d/merger" push -q origin HEAD:refs/heads/gone; git -C "$d/clone" fetch -q origin
git -C "$d/merger" push -q origin :gone
git -C "$d/clone" config fetch.prune true; git -C "$d/clone" config fetch.pruneTags true
git -C "$d/clone" config remote.origin.fetch '+refs/heads/*:refs/remotes/origin/*'
git -C "$d/clone" config --add remote.origin.fetch '+refs/tags/*:refs/tags/*'
out=$(run "$d/clone"); code=$?
expect_code 0 "$code" "pruning config"
git -C "$d/clone" rev-parse -q --verify refs/tags/mine >/dev/null || fail "local tag pruned"
git -C "$d/clone" rev-parse -q --verify refs/remotes/origin/gone >/dev/null || fail "unrelated tracking ref pruned"
pass "configured pruning cannot delete unrelated local tags or tracking refs"

# a partial clone must not download a missing object during an inspect-only
# run: GIT_NO_LAZY_FETCH keeps the private report from writing to the clone
d=$(new_case)
git -C "$d/remote.git" config uploadpack.allowFilter true
git -C "$d/remote.git" config uploadpack.allowAnySHA1InWant true
git clone -q --filter=blob:none "file://$d/remote.git" "$d/private" 2>/dev/null
land "$d" a.txt two
mkdir "$d/home"; ln -s "$d/clone" "$d/home/.dotfiles"; ln -s "$d/private" "$d/home/.dotfiles-private"
git -C "$d/private" config remote.origin.promisor >/dev/null || fail "test setup: not a partial clone"
pobjects=$(git -C "$d/private" count-objects -v | tr '\n' ' ')
pbefore=$(git -C "$d/private" rev-parse HEAD)
out=$(HOME="$d/home" "$TOOL" 2>&1); code=$?
assert_contains "$out" "private: LAGS" "partial clone reported as lagging"
[ "$(git -C "$d/private" count-objects -v | tr '\n' ' ')" = "$pobjects" ] || fail "inspect-only run downloaded objects into a partial clone"
[ "$(git -C "$d/private" rev-parse HEAD)" = "$pbefore" ] || fail "partial clone moved"
pass "an inspect-only run downloads nothing into a partial clone"
