#!/usr/bin/env bash
# Bring the live dotfiles clones up to origin's default branch after a pull
# request merges there, or say plainly that a clone lags and why.
# Usage: dotfiles-resync.sh [--check] [--no-fetch] [<clone>...]
#        dotfiles-resync.sh --help
#
# Defaults to the two live clones the home-manager config resolves through:
# ~/.dotfiles and ~/.dotfiles-private (the latter is skipped when absent).
# Each is fetched, then fast-forwarded with `git merge --ff-only` only when
# ALL of these hold; otherwise it is left byte-for-byte alone and reported as
# lagging:
#   - it is on the branch origin/HEAD names, with no merge, rebase,
#     cherry-pick, revert or bisect in progress;
#   - it has no uncommitted change to a tracked file (staged or not) - a
#     plain fast-forward can refuse over such a file, and in a clone you work
#     in a half-finished edit is exactly what must not be disturbed;
#   - it has no local commits origin lacks (a diverged clone needs a human
#     decision; unpushed commits alone are reported, not treated as lag).
# Untracked files are not checked here: git itself refuses a fast-forward
# that would overwrite one, before touching anything.
# Nothing is ever stashed, reset, checked out or committed, and rebuild.sh is
# never run (it needs sudo); after a move the command says to run it.
#
# --check   report only; do not move anything. A clone that is behind still
#           counts as lagging.
# --no-fetch  judge against the last-fetched origin ref; no network.
#
# Exit: 0 every clone is current (or ahead only, or was fast-forwarded);
#       3 at least one clone lags or could not be judged;
#       2 usage error.
set -eu

usage() {
  sed -n '2,/^set -eu/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'
}

check_only=0
fetch=1
clones=()
while [ $# -gt 0 ]; do
  case $1 in
    --help|-h) usage; exit 0 ;;
    --check) check_only=1 ;;
    --no-fetch) fetch=0 ;;
    --) shift; while [ $# -gt 0 ]; do clones+=("$1"); shift; done; break ;;
    -*) echo "dotfiles-resync: unknown option: $1" >&2; exit 2 ;;
    *) clones+=("$1") ;;
  esac
  shift
done

if [ ${#clones[@]} -eq 0 ]; then
  clones=("$HOME/.dotfiles")
  [ -e "$HOME/.dotfiles-private" ] && clones+=("$HOME/.dotfiles-private")
fi

export GIT_TERMINAL_PROMPT=0
status=0
moved=0

say() { printf '%s: %s\n' "$1" "$2"; }
lag() { say "$1" "LAGS - $2"; status=3; }

resync() {
  local arg=$1 dir name remote_ref default branch gitpath marker counts ahead behind dirty err
  if ! dir=$(cd -P "$arg" 2>/dev/null && pwd -P); then
    lag "$arg" "cannot judge: not a readable directory"
    return
  fi
  name=$(basename "$dir")
  if ! git -C "$dir" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    lag "$name" "cannot judge: not a git work tree"
    return
  fi

  if [ "$fetch" = 1 ]; then
    if ! err=$(git -C "$dir" fetch --quiet origin 2>&1); then
      lag "$name" "cannot judge: fetching origin failed ($(printf '%s' "$err" | head -n 1)); left untouched"
      return
    fi
  fi

  remote_ref=$(git -C "$dir" symbolic-ref -q refs/remotes/origin/HEAD 2>/dev/null || true)
  if [ -z "$remote_ref" ]; then
    lag "$name" "cannot judge: origin has no default branch recorded (origin/HEAD); left untouched"
    return
  fi
  default=${remote_ref#refs/remotes/origin/}
  if ! git -C "$dir" rev-parse --verify -q "$remote_ref^{commit}" >/dev/null; then
    lag "$name" "cannot judge: $remote_ref does not resolve; left untouched"
    return
  fi

  branch=$(git -C "$dir" symbolic-ref --short -q HEAD || true)
  if [ "$branch" != "$default" ]; then
    lag "$name" "on ${branch:-a detached HEAD}, not $default; left untouched"
    return
  fi

  for marker in MERGE_HEAD CHERRY_PICK_HEAD REVERT_HEAD BISECT_LOG rebase-merge rebase-apply; do
    gitpath=$(git -C "$dir" rev-parse --git-path "$marker")
    case $gitpath in /*) ;; *) gitpath="$dir/$gitpath" ;; esac
    if [ -e "$gitpath" ]; then
      lag "$name" "a $marker operation is in progress; left untouched"
      return
    fi
  done

  counts=$(git -C "$dir" rev-list --left-right --count "HEAD...$remote_ref")
  ahead=${counts%%[[:space:]]*}
  behind=${counts##*[[:space:]]}

  if [ "$behind" -eq 0 ]; then
    if [ "$ahead" -eq 0 ]; then
      say "$name" "up to date with origin/$default"
    else
      say "$name" "up to date; $ahead local commit(s) not on origin/$default (nothing to pull)"
    fi
    return
  fi
  if [ "$ahead" -gt 0 ]; then
    lag "$name" "diverged: $behind commit(s) behind and $ahead local commit(s) ahead of origin/$default; left untouched"
    return
  fi

  dirty=$(git -C "$dir" status --porcelain --untracked-files=no | wc -l | tr -d ' ')
  if [ "$dirty" -gt 0 ]; then
    lag "$name" "$behind commit(s) behind origin/$default but $dirty tracked file(s) have uncommitted changes; left untouched"
    return
  fi
  if [ "$check_only" = 1 ]; then
    lag "$name" "$behind commit(s) behind origin/$default; it is clean and would fast-forward"
    return
  fi
  if ! err=$(git -C "$dir" merge --ff-only --quiet "$remote_ref" 2>&1); then
    lag "$name" "$behind commit(s) behind origin/$default and the fast-forward was refused ($(printf '%s' "$err" | head -n 1)); left untouched"
    return
  fi
  say "$name" "fast-forwarded $behind commit(s) to origin/$default ($(git -C "$dir" rev-parse --short HEAD))"
  moved=1
}

for c in "${clones[@]}"; do
  resync "$c"
done

if [ "$moved" = 1 ]; then
  echo "Run ./rebuild.sh from the dotfiles clone to apply the new config."
fi
exit "$status"
