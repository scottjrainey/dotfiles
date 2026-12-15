# Rex

[Rex](https://www.superlogical.com/rex) is the terminal multiplexer app from Superlogical (bundle id `com.superlogical.rex`).

## Installing (by hand)

A new machine needs Rex installed by hand: no rebuild or bootstrap installs it.
This machine runs the **preview** channel, installed as `/Applications/Rex Beta.app`, with `~/.local/bin/rex` linking to `Contents/Helpers/Rex Server.rex/Contents/MacOS/rex` inside it.

It is deliberately not a Homebrew cask. The `rex-app` (stable) and `rex-app@snapshot` casks follow other channels and install a separate `Rex.app` that shares this app's data, and with `onActivation.cleanup = "zap"` removing either cask later would delete that data.

## Where its settings live

- Settings made in the app are macOS preferences in the `com.superlogical.rex` domain. The portable ones are tracked in this repo.
- Rex also reads an optional Lua file, `~/.config/rex/init.lua` (`rex config --help`). There is none on this machine, so the repo tracks none.
- `~/Library/Application Support/rex` holds keys and server state. Never copy it into this repo.

## What this repo sets up

- `configuration.nix`, `system.defaults.CustomUserPreferences."com.superlogical.rex"`: appearance, themes, cursor, pane, tab and sidebar choices, and the client and server toggles other than remote access.
- `rex/custom-themes.json`, written by `home.nix` (`home.activation.rexCustomThemes`): the custom themes, which `darkThemeID` refers to.

Left out on purpose: window frames, session ids, recent paths, the server list (`RexSync.servers`), the cached server route and other host identities, onboarding and prompt state, the keyboard layout recorded at launch, web client origin patterns and the updater's own keys.

Set by hand: remote control (`rex.client.remoteControl`) and tailnet access (`rex.server.tailnet-enabled`). Turn them on in Rex on each machine that should allow remote access; a rebuild leaves them as they are.

## What a rebuild overwrites

- Every preference listed in `configuration.nix` is written on each `./rebuild.sh`, so an in-app change to one of them is **overwritten**. To keep a change, copy the new value into `configuration.nix`. Read the current values with `defaults read com.superlogical.rex`.
- Preferences that are not listed are left alone.
- Custom themes are written only when Rex has none yet (a fresh machine), so a rebuild **never** overwrites themes made or edited in the app. To bring the repo copy up to date:

  ```sh
  defaults export com.superlogical.rex - \
    | plutil -extract 'Workspace\.customThemes' raw -o - - \
    | base64 -d > rex/custom-themes.json
  ```

Quit Rex before a rebuild that should change a setting: a running app may not pick the new value up, and can write its own value back.
