# Keeping the live clones in step after a merge

Operator notes for `dotfiles-resync.sh`.

## Why

`~/.dotfiles` links to the live clone `~/repos/dotfiles`, and home-manager resolves its out-of-store symlinks through it. When a pull request merges on GitHub the clone does not move, so the live config silently lags until someone pulls. `~/.dotfiles-private` links to `~/repos/dotfiles-private`, which has the same gap.

## Use

After a dotfiles or dotfiles-private pull request merges:

```sh
dotfiles-resync.sh            # fetch, then fast-forward every clone that is safe to move
dotfiles-resync.sh --check    # report only; a clone that is behind counts as lagging
dotfiles-resync.sh --no-fetch # judge against the last-fetched origin ref, no network
dotfiles-resync.sh <clone>... # other clones instead of the two defaults
```

If a clone moved it prints a reminder to run `./rebuild.sh` from the dotfiles clone. The command never runs it, because it needs sudo.
Exit 0 means every clone is current; exit 3 means at least one lags or could not be judged, with the reason on that clone's line.

## When a plain fast-forward is not safe

The command moves a clone only when all of these hold, and otherwise leaves it untouched and says `LAGS` with the reason:

| Condition | Why |
| --- | --- |
| On the branch `origin/HEAD` names, with no merge, rebase, cherry-pick, revert or bisect in progress | Moving a branch under a half-finished operation corrupts it |
| No uncommitted change to a tracked file | These clones are worked in. dotfiles-private's live clone, for one, often carries uncommitted edits to `claude/settings.json` and `claude-fleet/settings.json`; git refuses the move only if the incoming change touches the same file, so this check refuses earlier and for every file |
| No local commits origin lacks | A diverged clone needs a decision about whether to rebase or merge, not a command |
| `git merge --ff-only` accepts it | Git itself refuses to overwrite an untracked file that collides with an incoming one |

Unpushed local commits with nothing to pull are reported but are not a lag. An unreachable remote is reported as not judged, never as current.
Nothing is stashed, reset, checked out or committed.

## Tests

`tests/dotfiles-resync.test.sh` builds scratch repos with local bare remotes and covers each case above.
