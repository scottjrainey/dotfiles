# Retired: baby-menu

baby-menu was a menu bar popover that ran an embedded coding agent to write and hot-reload its own widgets. Its config and widgets lived in `home/.baby-menu`, linked to `~/.baby-menu` by `home.nix`, and its cask and tap were installed from `configuration.nix` and `Brewfile`.

It was removed at the owner's request, so the repo no longer installs or configures it. Removed: the `home/.baby-menu` tree (widgets, the cursor-quota test in `tests/`), the `~/.baby-menu` link in `home.nix`, the `kunchenguid/tap/baby-menu` cask, and the `kunchenguid/tap` tap that only it used. The history of those files stays in git: `git log -- home/.baby-menu`.

What the next switch does on the Mac that ran baby-menu, after this change is merged and pulled:

1. `configuration.nix` sets `onActivation.cleanup = "zap"`. The `darwin-rebuild switch` in `rebuild.sh` uninstalls the cask. Its zap stanza names `~/.baby-menu` and `~/Library/Preferences/com.kunchenguid.baby-menu.plist` as targets Homebrew may move to the Trash; the preferences plist may remain after removal, so check both paths rather than expecting them gone.
2. Home Manager removes the `~/.baby-menu` link it manages. If `~/.baby-menu` is a real directory instead of that link, Home Manager leaves it and only the zap step moves it, so check what it is before the switch.
3. Ignored leftovers under `home/.baby-menu` in the checkout (caches, transcripts, databases) stay untouched. The root `.gitignore` keeps them out of commits. Move or delete them only with an explicit approval.

Checking the result is read-only: whether the app is still in /Applications, and what `~/.baby-menu` and the preferences plist are now. The administrator rebuild is the captain's to run: `./rebuild.sh` from a checkout at the merged commit.
