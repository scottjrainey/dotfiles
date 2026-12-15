# This file mirrors the `homebrew` block (taps/brews/casks) in
# configuration.nix, which is authoritative for what actually gets
# installed. The two must be kept in sync by hand — see AGENTS.md.
#
# Audit drift between this file and what's actually installed:
#   brew bundle check --verbose                        # listed here but not installed
#   brew bundle cleanup --file=Brewfile --dry-run       # installed but not listed here
#
# Homebrew requires tap trust by default (HOMEBREW_REQUIRE_TAP_TRUST is
# deprecated in 7.x), so it ignores the third-party taps below unless
# they're trusted. `brew bundle` can't express trust, so bootstrap.sh's
# Step 8 parses this file directly and runs `brew trust` on every tap and
# every tap-qualified (user/tap/name) brew/cask below.

tap "anomalyco/tap"
tap "codecrafters-io/tap"
tap "infinitary-labs/tap"
tap "kunchenguid/tap"
tap "nikitabobko/tap"
tap "supabase/tap"
tap "withgraphite/tap"

# === Terminal, window manager, fonts ===
cask "ghostty"
# Rex is deliberately NOT a cask: install it by hand on a new machine
# (preview channel, /Applications/Rex Beta.app) - see docs/rex.md.
# AeroSpace is the window manager - see docs/aerospace.md.
cask "nikitabobko/tap/aerospace"
cask "font-fira-code-nerd-font"
cask "font-iosevka-term-nerd-font"
cask "font-symbols-only-nerd-font"

# === Pretty viewers & process utilities ===
# bat-extras extends bat (nix-managed); dekit (formerly mprocs) is a
# process-manager TUI;
# tuicr is a code-review TUI, driven from gh-dash (see home/.config/gh-dash);
# superfile is a TUI file manager (the binary is `spf`).
brew "bat-extras"
brew "dekit"
brew "tuicr"
brew "superfile"

# === Structured data ===
# jqp is a jq TUI companion; jq itself is nix-managed.
brew "jqp"

# === Shell history ===
# atuin replaces ctrl-r history search; its zsh hook is hand-wired in home.nix
# and setup notes live in docs/atuin.md.
brew "atuin"

# === Toolchain version manager ===
# mise stays on Homebrew's rolling core index instead of nixpkgs so it
# tracks upstream releases quickly - see README's Notes section.
brew "mise"

# === Git tooling ===
brew "withgraphite/tap/graphite"

# === Issue tracking ===
brew "beads"

# === Containers, cloud & networking ===
cask "docker-desktop"
# gcloud-cli removed 2026-11: unused, and its stale python@3.13 install
# receipt made Homebrew 7's bundle cleanup fail on mpdecimal/sqlite/xz.
cask "tailscale-app"
brew "supabase/tap/supabase"

# === AI desktop apps ===
cask "claude"
cask "chatgpt"
cask "grok-build-app" # Formerly cursor; Homebrew migrates the existing cask.
cask "grok-bot"
cask "lm-studio"
# Stable channel. See configuration.nix before removing: zap deletes saved work.
cask "infinitary-labs/tap/infinitary"

# === AI coding agents, CLI ===
# codex is OpenAI's terminal coding agent; chatgpt above is the separate
# desktop app - formerly the codex-app cask (OpenAI folded the standalone
# Codex desktop app into ChatGPT's branding; codex-app is deprecated
# upstream, disabled 2027-07-12). opencode is another terminal-based coding
# agent. Both pull in ripgrep as a runtime dependency, so it stays
# brew-installed alongside the nix-managed ripgrep even though it's not
# declared here directly.
cask "codex"
brew "anomalyco/tap/opencode"
brew "herdr"

# === Editors ===
cask "zed"

# === Browser ===
cask "google-chrome"

# === Notes ===
cask "obsidian"

# === Communication ===
cask "discord"
cask "slack"
cask "zoom"

# === Menu bar ===
# baby-menu's popover runs an embedded coding agent (claude/codex CLI) to
# write/hot-reload its own widgets - config and generated widgets live at
# home/.baby-menu, symlinked to ~/.baby-menu in home.nix.
cask "kunchenguid/tap/baby-menu"

# === Learning ===
brew "codecrafters-io/tap/codecrafters"

# === Password manager ===
# pass is a shell wrapper around gpg, so homebrew-core's pass formula
# hard-depends on gnupg - it is listed here anyway, not left implicit, because
# gpg is the tool the operator actually drives (key generation, listing,
# `pass init`), not incidental plumbing. gnupg itself only depends on the
# tty/curses `pinentry`, which cannot prompt from a GUI or non-tty caller;
# pinentry-mac is the separate formula that gives a native macOS passphrase
# dialog, and home.nix wires gpg-agent to it via home/.gnupg/gpg-agent.conf.
# All three are homebrew-core (not tap-qualified), so Step 8's trust parse
# ignores them and no taps entry is needed. See docs/pass-password-manager.md.
brew "pass"
brew "gnupg"
brew "pinentry-mac"
