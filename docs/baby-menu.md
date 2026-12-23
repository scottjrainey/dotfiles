# Retired: baby-menu

baby-menu was a menu bar popover that ran an embedded coding agent to write and hot-reload its own widgets. Its config and widgets lived in `home/.baby-menu`, linked to `~/.baby-menu` by `home.nix`, and its cask and tap were installed from `configuration.nix` and `Brewfile`.

It was removed at the owner's request, so the repo no longer installs or configures it. Removed: the `home/.baby-menu` tree (widgets, the cursor-quota test in `tests/`), the `~/.baby-menu` link in `home.nix`, the `kunchenguid/tap/baby-menu` cask, and the `kunchenguid/tap` tap that only it used. The history of those files stays in git: `git log -- home/.baby-menu`.

Live cleanup on the Mac that ran it, after pulling this change:

1. `configuration.nix` sets `onActivation.cleanup = "zap"`, so the next `darwin-rebuild switch` uninstalls the cask and removes what its zap list names. Nothing else is needed for the app itself.
2. Home Manager removes the `~/.baby-menu` link on that switch. The repo's ignored cache and database files were under `home/.baby-menu` and are no longer ignored once the `.gitignore` is gone, so delete any leftover `home/.baby-menu` folder by hand after pulling.
