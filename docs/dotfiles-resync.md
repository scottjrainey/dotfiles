# Keeping the live clones in step after a merge

Operator notes for `dotfiles-resync.sh`.

## Why

`~/.dotfiles` links to the live clone `~/repos/dotfiles`, and home-manager resolves its out-of-store symlinks through it. When a pull request merges on GitHub the clone does not move, so the live config silently lags until someone pulls. `~/.dotfiles-private` links to `~/repos/dotfiles-private`, which has the same gap.

## Use

After a dotfiles pull request merges, run it by hand; nothing runs it for you, so a missed run leaves the clone behind.

Until the commit that adds this script is in the live clone and a rebuild has linked it, neither `~/.local/bin/dotfiles-resync.sh` nor `~/.dotfiles/home/.local/bin/dotfiles-resync.sh` exists, so the first update cannot use them. For that first run, use a separate checkout that contains the merged script (a fresh clone of the repository at its default branch) and name the live clone explicitly:

```sh
(
  set -e
  helper=$(mktemp -d)
  trap 'rm -rf "$helper"' EXIT
  git clone git@github.com:scottjrainey/dotfiles.git "$helper/dotfiles"
  "$helper/dotfiles/home/.local/bin/dotfiles-resync.sh" ~/.dotfiles
)
```

The subshell removes only the directory it created, and its exit status is the helper's (or the clone's, if that failed), so a lag still shows as exit 3.

After that, `./rebuild.sh` links the script into `~/.local/bin`, and the commands below work as written.

```sh
dotfiles-resync.sh            # fast-forward ~/.dotfiles if safe; only report on ~/.dotfiles-private
dotfiles-resync.sh --check    # report only; a clone that is behind counts as lagging
dotfiles-resync.sh --no-fetch # judge against the last-fetched origin ref, no network; still fast-forwards a behind clone
dotfiles-resync.sh --check --no-fetch # the offline read-only form
dotfiles-resync.sh <clone>... # fast-forward exactly these clones, e.g. ~/.dotfiles-private
```

With no argument the private clone is inspected but never moved or fetched into, because fast-forwarding it would activate private config nobody asked to change. The command only asks origin which commit its default branch is at and compares that with the clone; a clone that lacks that commit is reported as behind or diverged. Name it as an argument to fetch and update it. A clone that may be moved fetches only its default branch, into its remote-tracking ref, even with `--check`, and never prunes, fetches tags or recurses into submodules; lazy object downloads are disabled so inspect-only and `--no-fetch` runs write nothing; `--no-fetch` avoids the network entirely but is not read-only; add `--check` for that. A `--check` line saying a clone is clean and behind means tracked files are clean; git has not checked for path collisions, so the update is not guaranteed.
If a clone moved, the command prints a reminder to run `./rebuild.sh` from the dotfiles clone. It never runs it, because it needs sudo.
Exit 0 means every clone is current; exit 3 means at least one lags or could not be judged, with the reason on that clone's line. A private clone that is behind therefore exits 3 on a default run.

## When a plain fast-forward is not safe

The command moves a clone only when all of these hold, and otherwise leaves it untouched and says `LAGS` with the reason. A check that fails for one clone never skips the next.

| Condition | Why |
| --- | --- |
| The argument is the clone's own work-tree root | A subdirectory would update its parent repository; a bare repository has nothing to move |
| On the branch the remote currently names as default, with no merge, rebase, cherry-pick, revert, sequencer or bisect state | Moving a branch under a half-finished operation corrupts it. Online, the default branch and its commit are read from the remote itself and the fast-forward must land on exactly that commit, because a cached `origin/HEAD` goes stale after a rename and would make a lagging clone look current, and the fetch ignores `remote.origin.fetch` so no local branch can move before these checks |
| No uncommitted change to a tracked file | These clones are worked in. dotfiles-private's live clone, for one, often carries uncommitted edits to `claude/settings.json` and `claude-fleet/settings.json`; git refuses the move only if the incoming change touches the same file, so this check refuses earlier and for every file |
| No local commits origin lacks | A diverged clone needs a decision about whether to rebase or merge, not a command |
| `git merge --ff-only --no-overwrite-ignore --no-autostash` accepts it | Git itself refuses to overwrite an untracked file that collides with an incoming one; the flag makes it refuse for an ignored file too, and keeps `merge.autoStash` from stashing anything |

Unpushed local commits with nothing to pull are reported but are not a lag. An unreachable remote is reported as not judged, never as current.
Nothing is reset, checked out or committed.

## Tests

`tests/dotfiles-resync.test.sh` builds scratch repos with local bare remotes and covers each case above.
