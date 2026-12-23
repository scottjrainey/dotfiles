# dotfiles

Scott's personal macOS setup, managed with nix-darwin, home-manager, and nix-homebrew.
The repo keeps hand-written dotfiles as real files under `home/` and links them into place.

The nix-darwin + home-manager + nix-homebrew structure is based on [Kun Chen's dotfiles](https://github.com/kunchenguid/dotfiles).

## What you get

Running the switch builds:

- macOS defaults for dark mode, keyboard repeat, Dock autohide, Finder, and trackpad tapping.
- Rex's in-app settings, reasserted on each switch (see [docs/rex.md](docs/rex.md)).
- Nix CLI packages for shell, editor, search, Git, document tooling, runtimes, and agents' common command-line dependencies.
- Homebrew casks for GUI apps, fonts, and macOS app bundles.
- Homebrew formulae for tapped packages, macOS services, and formulae intentionally left in Homebrew.
- Zsh, oh-my-zsh, autosuggestions, aliases, Starship, and fzf shell integration declared in `home.nix` via Home Manager's `programs.*` modules (no manual install scripts, no symlinked `.zshrc`). mise's binary comes from Homebrew instead, with its shell activation hand-wired into the same generated `.zshrc`. Atuin (shell history search, see `docs/atuin.md`) and superfile (`spf`, a TUI file manager) are Homebrew formulae too; atuin's hook is hand-wired the same way.
- Neovim, Ghostty, tmux, herdr, ripgrep, btop, AeroSpace (see [docs/aerospace.md](docs/aerospace.md)), Starship's `starship.toml`, gh-dash's `config.yml`, ccstatusline, and gpg-agent configs as edit-in-place symlinks. baby-menu was removed; see [docs/baby-menu.md](docs/baby-menu.md).
- One shared `home/AGENTS.md` installed for Claude, Codex, and opencode.

## Prerequisites

- Apple Silicon Mac by default.
- A clone of this repo. `bootstrap.sh` installs Determinate Nix if it is missing.

## Fresh-machine setup

From a bare clone:

```sh
cd dotfiles
./bootstrap.sh
```

`bootstrap.sh` does these steps:

1. Installs Determinate Nix if `nix` is missing.
2. Symlinks this checkout to `~/.dotfiles`.
3. Checks the configured flake user against the current macOS username and offers to rewrite it.
4. Installs Claude Code, Pi, the [Grok Build CLI](https://docs.grok.com/build/whats-new) (`grok`) and Prime Agent if their commands are missing. An older `grok` already on the machine is left as it is; to move it to Grok Build, run `curl -fsSL https://x.ai/cli/unified/install.sh | bash`.
5. Symlinks a sibling `dotfiles-private` checkout to `~/.dotfiles-private` if that repo exists.
6. Runs the first `darwin-rebuild switch --flake .#mac --impure`.
7. Installs the gh-dash `gh` CLI extension.
8. Trusts every tap and tap-qualified package named in `Brewfile`.
9. Loads the npm-global-autoupdate LaunchAgent (see [docs/npm-global-autoupdate.md](docs/npm-global-autoupdate.md)).

oh-my-zsh, zsh-autosuggestions, Starship, and fzf are Nix packages pulled in by `home.nix`'s `programs.*` modules during that switch - no separate install step. mise is installed as a Homebrew formula in the same switch instead (see Notes).

Rex is not installed by any of these steps: install its preview build by hand (see [docs/rex.md](docs/rex.md)).

## Daily use

Edit files in this repo, then apply system or package changes:

```sh
./rebuild.sh
```

Most files under `home/` are linked directly into `$HOME`, so changes to shell, editor, terminal, and tool config are visible without a rebuild unless the target symlink itself changes.

## Forking this for yourself

This repo is tailored to Scott's machine, username, and package choices, so it isn't set up as a template for others to reconfigure. To adapt the same nix-darwin/home-manager/nix-homebrew structure for your own setup, start from [Kun Chen's dotfiles](https://github.com/kunchenguid/dotfiles) instead.

## Repo tour

- `flake.nix` wires nixpkgs, nix-darwin, home-manager, and nix-homebrew together.
- `configuration.nix` holds system defaults, nix-homebrew, Homebrew taps, formulae, and casks.
- `home.nix` holds Nix CLI packages, environment variables, shell config (`programs.zsh`, oh-my-zsh, Starship, fzf, and mise's and atuin's hand-wired shell activation), and all Home Manager symlinks.
- `home/` mirrors the target home-directory tree.
- `rex/` holds the Rex custom themes that `home.nix` seeds into the app's preferences (see [docs/rex.md](docs/rex.md)).
- `bootstrap.sh` handles first-machine setup.
- `rebuild.sh` reapplies the flake after bootstrap, trusting any newly-added Homebrew taps first, then loading the npm-global-autoupdate LaunchAgent after a successful switch (see [docs/npm-global-autoupdate.md](docs/npm-global-autoupdate.md)).
- `home/.local/bin/dotfiles-resync.sh` brings the live clones up to origin after a merge, or says they lag; run by hand after a merge; the first run needs a separate checkout, because the link exists only after a rebuild (see [docs/dotfiles-resync.md](docs/dotfiles-resync.md)).
- `Brewfile` must be kept in sync by hand with `configuration.nix`'s Homebrew taps, formulae, and casks - see `scripts/trust-homebrew-taps.sh` and AGENTS.md's "Package management" section for why.
- `docs/` holds operator documentation for the scheduled jobs and the hand-configured tools this repo installs.
- `tests/` holds behavior tests for the scripts under `home/.local/bin`; each is `<subject>.test.sh` and runs standalone.
- `chrome/`, `scripts/*.mjs`, and `LICENSE` remain versioned assets outside the symlink tree.

## How the symlinks work

`bootstrap.sh` and `rebuild.sh` link this repo to `~/.dotfiles`.
`home.nix` then uses `mkOutOfStoreSymlink` so targets such as `~/.config/nvim` point at files under `~/.dotfiles/home/.config/nvim`.
This keeps the repo as the source of truth while allowing normal edit-in-place workflows.

AeroSpace (a tiling window manager) is the window manager, configured by `home/.config/aerospace/aerospace.toml`. It also ran on this machine before yabai/skhd, whose `.yabairc` and `.skhdrc` were translations of its keybindings. Its cask, `nikitabobko/tap/aerospace`, was removed in September 2026 after `brew bundle` started failing on it. That was not a broken cask upstream: the cask had moved to Homebrew's `postflight_steps` DSL, which needs Homebrew 6.0.16 or newer, and the nix-homebrew lock held Homebrew at 6.0.12. Once nix-homebrew was pinned to Homebrew 6.0.22 (`flake.nix`; the pin was lifted for Homebrew 7.x in November 2026), AeroSpace came back on trial as the macOS 27 replacement for yabai/skhd, whose scripting addition doesn't load there, and then replaced them. yabai, skhd, WhichSpace and the sleepwatcher agent that worked around a WhichSpace wake bug are retired. See [docs/aerospace.md](docs/aerospace.md) for setup, every binding that differs from the yabai/skhd days, what was removed and why, and the one-time live cleanup steps.

## Password manager (`pass`)

[`pass`](https://www.passwordstore.org/) is installed as a Homebrew formula, together with the `gnupg` it wraps and `pinentry-mac`, which gives GPG a native macOS passphrase dialog instead of the terminal-only prompt Homebrew's `gnupg` would otherwise use.
`home.nix` links `home/.gnupg/gpg-agent.conf` into `~/.gnupg/` to select that pinentry, the same edit-in-place way as every other config here - only that single file, never the `~/.gnupg` directory, which is also where GPG keeps its private keyring.

Installing the tooling is all a rebuild does. Creating a GPG key and running `pass init` are one-time manual steps, and until both are done `pass` will not work; see [docs/pass-password-manager.md](docs/pass-password-manager.md).

**The password store (`~/.password-store`) must never be committed to this repo.** `dotfiles` is public, and encrypted-at-rest is not a reason to publish a password store: `pass` does not encrypt entry *filenames*, so the tree alone leaks every service and account stored, and git history makes any such commit permanent. Use `pass git` with a separate private repository if the store needs versioning.

## Private dotfiles

`bootstrap.sh` and `rebuild.sh` also link a sibling `dotfiles-private` checkout (if present) to `~/.dotfiles-private`.
If that repo has a `home-module.nix` at its root, `home.nix` imports it automatically — no script to run, no separate install step.
The import is guarded with `builtins.pathExists`, so this flake evaluates and builds cleanly on a machine where the private repo isn't cloned.

This is why every `nix`/`darwin-rebuild` invocation in this repo passes `--impure`: reading a path outside this flake's own source tree (the sibling private checkout) is an impure operation. Without `--impure`, `builtins.pathExists` doesn't error — it silently returns `false`, so the private module would appear absent with no indication why.

`~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`, and `~/.config/opencode/AGENTS.md` are always owned by this repo (they point at the shared `home/AGENTS.md`). The private module does not declare those paths.

## Notes

CLI tools are biased toward Nix when the nixpkgs attribute is clear.
GUI apps, fonts, tap-qualified packages, macOS services, and uncertain formulae stay in Homebrew.
The three Nerd Font casks stay as Homebrew casks to match the current setup.

`mise` is a deliberate exception to the Nix bias above: nixpkgs' `mise` attribute is clear, but `nixpkgs-26.05-darwin` lags upstream mise releases by months (homebrew-core tracks them within days), so it's a Homebrew formula instead. `programs.mise` is intentionally not enabled in `home.nix`; its shell activation is hand-written into `programs.zsh.initContent` instead. Run `brew update && brew upgrade mise` to move it forward - `darwin-rebuild switch` only installs it once and won't auto-upgrade it (`homebrew.onActivation.upgrade` is unset).

`atuin` and `superfile` are Homebrew formulae for the same reason as mise: fast-moving CLI tools that homebrew-core tracks within days. Both live in homebrew-core, so neither needs a tap or `brew trust`. `programs.atuin` is intentionally not enabled; the `atuin init zsh` hook is hand-written into `programs.zsh.initContent` (guarded by `command -v atuin`, so a shell opened before the first switch installs it doesn't error). Superfile needs no shell wiring - run it as `spf`; only its `config.toml` is tracked (`home/.config/superfile/`, transparent background to match ghostty/herdr/btop), while `hotkeys.toml` and `theme/` stay superfile-generated. Both upgrade with `brew update && brew upgrade atuin superfile`. See `docs/atuin.md` for atuin's one-time setup.

`python313` in `home.packages` is the global, no-project `python3` (Python 3.13); mise has no global config and only selects a Python inside projects that pin one. `.zprofile` prepends the per-user and system Nix profiles after `brew shellenv`, so login shells, interactive ones included, resolve Nix tools ahead of Homebrew and Apple's `/usr/bin` (nix-homebrew's own `brew shellenv` in `/etc/zshrc` is turned off in `configuration.nix`, since it ran after `.zprofile` and put Homebrew back in front), matching the order nix-darwin's `/etc/zshenv` sets for a scrubbed zsh. It ships without pip and lives in the read-only Nix store, so there is no global `pip install`; use `python3 -m venv`, `uv`, or a mise-pinned project instead.

`nodejs_22` provides Node 22 and the Corepack command; there is no separate npm-managed `corepack` install in the Nix setup.

Homebrew cleanup warning: `configuration.nix` sets `homebrew.onActivation.cleanup = "zap"`.
On each switch, Homebrew removes packages and casks not listed in `configuration.nix`.
Review the `brews` and `casks` arrays before the first switch.

If Grok Bot was installed by hand, adopt it once with `brew install --cask --adopt grok-bot` before running `./bootstrap.sh` or `./rebuild.sh`.
The switch passes `--force` to Homebrew, which would otherwise overwrite the existing app with the cask's copy.

`.zshrc` is generated by Home Manager from `programs.zsh` in `home.nix` (aliases, oh-my-zsh plugins, autosuggestions, Starship/fzf integration, mise's and atuin's hand-written activation lines), not symlinked - changing an alias or plugin requires `./rebuild.sh`, unlike the edit-in-place files under `home/`.
`.zprofile` and `starship.toml` remain symlinked dotfiles, edited in place.

gh-dash (installed as a `gh` CLI extension per bootstrap.sh Step 7, not via Homebrew/Nix) is configured by `home/.config/gh-dash/config.yml`. It maps `repoPaths` for three personal clones under `~/repos/` so gh-dash's built-in local-repo actions (checkout, etc.) can resolve them, and adds one custom PR-view keybinding, `i`, that runs [tuicr](https://tuicr.dev/) (`brew install tuicr`, a vim-keybinding code-review TUI) against the currently selected PR via `tuicr pr {{.PrNumber}} --repo-url https://github.com/{{.RepoName}}` - tuicr itself needs no `repoPaths` entry since it reviews via GitHub directly. See the comments in that file before picking another custom key or adding a repo: gh-dash's own defaults already claim every other single-letter mnemonic on both the global and PR-view keymaps.

## License

This repo is licensed under MIT No Attribution.
See `LICENSE`.
