#!/usr/bin/env bash
# Takes a fresh Mac from a bare clone to an applied nix-darwin config.
# Run this once. After it finishes, use ./rebuild.sh for normal changes.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
TMP_FILES=()

cleanup() {
  if [ "${#TMP_FILES[@]}" -gt 0 ]; then
    rm -f "${TMP_FILES[@]}"
  fi
}
trap cleanup EXIT

download_to_temp() {
  local url="$1"
  local tmp
  tmp="$(mktemp)"
  TMP_FILES+=("$tmp")
  curl -fsSL "$url" -o "$tmp"
  printf '%s\n' "$tmp"
}

echo "==> Step 1: Determinate Nix"
if command -v nix >/dev/null 2>&1; then
  echo "    nix already installed, skipping"
else
  curl --proto '=https' --tlsv1.2 -sSf -L https://install.determinate.systems/nix \
    | sh -s -- install --no-confirm
  # shellcheck disable=SC1091
  . /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh
fi

echo "==> Step 2: symlink this repo to ~/.dotfiles"
if [ -e "$HOME/.dotfiles" ] && [ ! -L "$HOME/.dotfiles" ]; then
  echo "    $HOME/.dotfiles exists and is not a symlink."
  echo "    Move it aside or link this repo there before continuing."
  exit 1
fi
mkdir -p "$HOME/.local"
ln -sfn "$DIR" "$HOME/.dotfiles"

echo "==> Step 3: personalize the configured username"
REAL_USER="$(whoami)"
FLAKE_USER="$(sed -nE 's/^[[:space:]]*user = "([^"]+)";.*/\1/p' "$DIR/flake.nix" | head -n1)"
if [ -z "$FLAKE_USER" ]; then
  echo "    Could not find the single \"user = \" line in flake.nix."
  echo "    Edit flake.nix before continuing."
  exit 1
elif [ "$FLAKE_USER" != "$REAL_USER" ]; then
  echo "    flake.nix is configured for user \"$FLAKE_USER\", but you are \"$REAL_USER\"."
  read -r -p "    Rewrite flake.nix's \"user = \" line to \"$REAL_USER\"? [y/N] " reply
  if [ "$reply" = "y" ] || [ "$reply" = "Y" ]; then
    sed -i '' -E "s/^([[:space:]]*user = \")[^\"]+(\";.*)/\1${REAL_USER}\2/" "$DIR/flake.nix"
    echo "    Updated flake.nix."
  else
    echo "    Skipped. Edit the single \"user = \" line in flake.nix before continuing."
    exit 1
  fi
else
  echo "    flake.nix already matches \"$REAL_USER\", nothing to do."
fi

echo "==> Step 4: external agent installers"
if ! command -v claude >/dev/null 2>&1; then
  claude_installer="$(download_to_temp https://claude.ai/install.sh)"
  bash "$claude_installer"
else
  echo "    claude already installed, skipping"
fi

if ! command -v pi >/dev/null 2>&1; then
  pi_installer="$(download_to_temp https://pi.dev/install.sh)"
  sh "$pi_installer"
else
  echo "    pi already installed, skipping"
fi

# Grok Build's unified CLI, which merges the former Grok and Cursor CLIs:
# https://docs.grok.com/build/whats-new
if ! command -v grok >/dev/null 2>&1; then
  grok_installer="$(download_to_temp https://x.ai/cli/unified/install.sh)"
  # With ~/.local/bin missing from PATH the installer appends to ~/.zshrc, which
  # Home Manager generates (and home.nix already puts that directory on PATH).
  PATH="$HOME/.local/bin:$PATH" bash "$grok_installer"
else
  echo "    grok already installed, skipping"
fi

if ! command -v prime-agent >/dev/null 2>&1; then
  prime_agent_installer="$(download_to_temp https://app.primeintellect.ai/prime-agent/install.sh)"
  sh "$prime_agent_installer"
else
  echo "    prime-agent already installed, skipping"
fi

echo "==> Step 5: symlink sibling dotfiles-private to ~/.dotfiles-private"
PRIVATE_DIR="$(cd "$DIR/.." && pwd -P)/dotfiles-private"
if [ -d "$PRIVATE_DIR" ]; then
  if [ -e "$HOME/.dotfiles-private" ] && [ ! -L "$HOME/.dotfiles-private" ]; then
    echo "    $HOME/.dotfiles-private exists and is not a symlink."
    echo "    Move it aside or link the private repo there before continuing."
    exit 1
  fi
  ln -sfn "$PRIVATE_DIR" "$HOME/.dotfiles-private"
  echo "    Linked $PRIVATE_DIR -> $HOME/.dotfiles-private"
else
  echo "    No sibling dotfiles-private checkout found, skipping"
fi

echo "==> Step 6: first darwin-rebuild switch"
NIX_BIN="$(command -v nix)"
cd "$DIR"
sudo "$NIX_BIN" run github:nix-darwin/nix-darwin/nix-darwin-26.05#darwin-rebuild -- \
  switch --flake .#mac --impure

echo "==> Step 7: install the gh-dash GitHub CLI extension"
# No Homebrew tap/formula exists for gh-dash (dlvhdr/homebrew-formulae only
# ships diffnav); its only real distribution mechanism is a gh extension.
# gh itself is nix-managed (home.nix) and lands on PATH via Step 6's switch.
if command -v gh >/dev/null 2>&1; then
  if grep -q "dlvhdr/gh-dash" < <(gh extension list 2>/dev/null); then
    echo "    gh-dash already installed, skipping"
  else
    gh extension install dlvhdr/gh-dash
  fi
else
  echo "    gh not on PATH yet - re-run bootstrap.sh in a new shell to install gh-dash"
fi

echo "==> Step 8: trust Homebrew taps"
"$DIR/scripts/trust-homebrew-taps.sh"

echo "==> Step 9: load the npm-global-autoupdate LaunchAgent"
# See docs/npm-global-autoupdate.md. Daily update of the global npm tools. Shared
# with rebuild.sh; never kickstarts, since that would run an update right now.
"$DIR/scripts/load-npm-autoupdate-agent.sh"

echo "==> Done. Use ./rebuild.sh for future changes."
