#!/usr/bin/env bash
# Bring the live dotfiles clone up to origin's default branch after a pull
# request merges there, or say plainly that a clone lags and why.
# Usage: dotfiles-resync.sh [--check] [--no-fetch] [<clone>...]
#        dotfiles-resync.sh --help
#
# With no clone argument it works on the two live clones the home-manager
# config resolves through: ~/.dotfiles is updated, and ~/.dotfiles-private
# (skipped when absent) is only inspected and reported - a fast-forward there
# would activate private config nobody asked to change. A clone named as an
# argument is always updated, so `dotfiles-resync.sh ~/.dotfiles-private`
# is the explicit way to move the private one.
#
# A clone is fast-forwarded with `git merge --ff-only` only when ALL of
# these hold; otherwise it is left untouched and reported as lagging:
#   - the argument is the clone's own work-tree root, not a subdirectory or a
#     bare repository;
#   - it is on the remote's current default branch, with no merge, rebase,
#     cherry-pick, revert, sequencer or bisect state in progress;
#   - it has no uncommitted change to a tracked file (staged or not) - in a
#     clone you work in, a half-finished edit is exactly what must not be
#     disturbed;
#   - it has no local commits origin lacks (a diverged clone needs a human
#     decision; unpushed commits alone are reported, not treated as lag).
# The merge runs with --no-overwrite-ignore and --no-autostash: git would
# otherwise replace an ignored file that collides with an incoming path, and
# could stash and reapply under merge.autoStash. Untracked files are refused
# by git itself before anything is touched. Nothing is ever reset, checked
# out or committed, and rebuild.sh is never run (it needs sudo); after a move
# the command says to run it.
#
# Online, the default branch and its commit are asked of the remote itself
# (ls-remote), because the cached origin/HEAD and the configured fetch refspec
# can both go stale after a rename and make a lagging clone look current. A
# clone that may be moved fetches exactly that branch into its remote-tracking
# ref (no pruning, tag pruning or submodule fetching) and must land on the
# advertised commit. An inspect-only clone is never
# fetched or written: it is compared with the advertised commit read-only, and
# reported as lagging if the clone does not have that commit. --no-fetch trades
# all of this for the cached origin/HEAD.
#
# --check     report only; do not move anything. A clone that is behind still
#             counts as lagging. A clone that may be moved still fetches its
#             default branch (remote-tracking ref only), unless --no-fetch.
# --no-fetch  judge against the last-fetched origin ref; no network. This is
#             NOT read-only: a clone that is behind that cached tip and passes
#             every check is still fast-forwarded. `--check --no-fetch` is the
#             offline read-only form.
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

# Parallel to clones: 1 when the clone may be moved, 0 when only inspected.
writable=()
if [ ${#clones[@]} -eq 0 ]; then
  clones=("$HOME/.dotfiles"); writable=(1)
  if [ -e "$HOME/.dotfiles-private" ]; then
    clones+=("$HOME/.dotfiles-private"); writable+=(0)
  fi
else
  for _ in "${clones[@]}"; do writable+=(1); done
fi

export GIT_TERMINAL_PROMPT=0
# A partial clone would otherwise download missing objects on a read, which
# would write to a clone the inspect-only and --no-fetch paths promise not to touch.
export GIT_NO_LAZY_FETCH=1
status=0
moved=0

say() { printf '%s: %s\n' "$1" "$2"; }
lag() { say "$1" "LAGS - $2"; status=3; }

# resync <clone> <may-move 0|1>
resync() {
  local arg=$1 may_move=$2 dir top name default advertised missing tip branch gitpath marker counts ahead behind porcelain err out
  if ! dir=$(cd -P "$arg" 2>/dev/null && pwd -P); then
    lag "$arg" "cannot judge: not a readable directory"
    return
  fi
  name=$(basename "$dir")
  if ! top=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null) || [ "$(cd -P "$top" && pwd -P)" != "$dir" ]; then
    lag "$name" "cannot judge: not the root of a git work tree; left untouched"
    return
  fi

  missing=0
  if [ "$fetch" = 1 ]; then
    if ! out=$(git -C "$dir" ls-remote --symref origin HEAD 2>&1); then
      lag "$name" "cannot judge: asking origin for its default branch failed ($(printf '%s' "$out" | head -n 1)); left untouched"
      return
    fi
    default=$(printf '%s\n' "$out" | sed -n 's#^ref: refs/heads/\([^[:space:]]*\)[[:space:]]*HEAD$#\1#p' | head -n 1)
    advertised=$(printf '%s\n' "$out" | sed -n 's#^\([0-9a-f]\{40,64\}\)[[:space:]]HEAD$#\1#p' | head -n 1)
    if [ -z "$default" ] || [ -z "$advertised" ]; then
      lag "$name" "cannot judge: origin did not report a default branch and its commit; left untouched"
      return
    fi
    if [ "$may_move" = 1 ]; then
      # An explicit destination plus an empty --refmap keeps remote.origin.fetch
      # from also updating other refs, and the default branch lands only in its
      # remote-tracking ref, never in a local branch or the shared FETCH_HEAD.
      if ! err=$(git -C "$dir" fetch --quiet --no-tags --no-prune --no-prune-tags --recurse-submodules=no --no-write-fetch-head --refmap= origin "+refs/heads/$default:refs/remotes/origin/$default" 2>&1); then
        lag "$name" "cannot judge: fetching origin/$default failed ($(printf '%s' "$err" | head -n 1)); left untouched"
        return
      fi
      tip=$(git -C "$dir" rev-parse --verify -q "refs/remotes/origin/$default^{commit}") || tip=
      if [ "$tip" != "$advertised" ]; then
        lag "$name" "cannot judge: origin/$default moved during the check; run it again; left untouched"
        return
      fi
    else
      # Inspect-only: nothing is fetched or written. Whether the clone has the
      # advertised commit decides what can be said about it.
      tip=$advertised
      git -C "$dir" cat-file -e "$tip^{commit}" 2>/dev/null || missing=1
    fi
  else
    out=$(git -C "$dir" symbolic-ref -q refs/remotes/origin/HEAD 2>/dev/null) || out=
    default=${out#refs/remotes/origin/}
    if [ -z "$default" ]; then
      lag "$name" "cannot judge: origin has no default branch recorded (origin/HEAD); left untouched"
      return
    fi
    tip=$(git -C "$dir" rev-parse --verify -q "$out^{commit}") || tip=
  fi
  if [ -z "$tip" ]; then
    lag "$name" "cannot judge: origin/$default does not resolve to a commit; left untouched"
    return
  fi
  if [ "$missing" = 1 ]; then
    lag "$name" "origin/$default is at $(printf '%.7s' "$tip"), a commit this clone does not have, so it is behind or has diverged; not fetched or updated by default - run dotfiles-resync.sh $arg to update it"
    return
  fi

  branch=$(git -C "$dir" symbolic-ref --short -q HEAD) || branch=
  if [ "$branch" != "$default" ]; then
    lag "$name" "on ${branch:-a detached HEAD}, not $default; left untouched"
    return
  fi

  for marker in MERGE_HEAD CHERRY_PICK_HEAD REVERT_HEAD BISECT_LOG rebase-merge rebase-apply sequencer; do
    if ! gitpath=$(git -C "$dir" rev-parse --git-path "$marker" 2>/dev/null); then
      lag "$name" "cannot judge: could not read git state; left untouched"
      return
    fi
    case $gitpath in /*) ;; *) gitpath="$dir/$gitpath" ;; esac
    if [ -e "$gitpath" ]; then
      lag "$name" "a $marker operation is in progress; left untouched"
      return
    fi
  done

  if ! counts=$(git -C "$dir" rev-list --left-right --count "HEAD...$tip" 2>/dev/null); then
    lag "$name" "cannot judge: could not compare with origin/$default; left untouched"
    return
  fi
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

  if ! porcelain=$(git -C "$dir" --no-optional-locks status --porcelain --untracked-files=no 2>&1); then
    lag "$name" "cannot judge: git status failed; left untouched"
    return
  fi
  if [ -n "$porcelain" ]; then
    lag "$name" "$behind commit(s) behind origin/$default but $(printf '%s\n' "$porcelain" | wc -l | tr -d ' ') tracked file(s) have uncommitted changes; left untouched"
    return
  fi
  if [ "$check_only" = 1 ]; then
    lag "$name" "$behind commit(s) behind origin/$default; its tracked files are clean, but git has not yet checked for path collisions, so a fast-forward is not guaranteed"
    return
  fi
  if [ "$may_move" != 1 ]; then
    lag "$name" "$behind commit(s) behind origin/$default; not updated by default - run dotfiles-resync.sh $arg to fast-forward it"
    return
  fi
  if ! err=$(git -C "$dir" merge --ff-only --no-overwrite-ignore --no-autostash --quiet "$tip" 2>&1); then
    lag "$name" "$behind commit(s) behind origin/$default and the fast-forward was refused ($(printf '%s' "$err" | head -n 1)); left untouched"
    return
  fi
  say "$name" "fast-forwarded $behind commit(s) to origin/$default ($(git -C "$dir" rev-parse --short HEAD))"
  moved=1
}

i=0
for c in "${clones[@]}"; do
  resync "$c" "${writable[$i]}"
  i=$((i + 1))
done

if [ "$moved" = 1 ]; then
  echo "Run ./rebuild.sh from the dotfiles clone to apply the new config."
fi
exit "$status"
