# omarchy-plugins

My custom [Omarchy](https://omarchy.org) plugins and configuration.

| Repo path     | Install location             | Contents |
|---------------|------------------------------|----------|
| `plugins/`    | `~/.config/omarchy/plugins/` | Custom Omarchy shell (Quickshell) plugins |
| `omarchy/`    | `~/.config/omarchy/`         | Shell settings, menu extension, hooks, themes, branding |
| `hypr/`       | `~/.config/hypr/`            | Hyprland (Lua) config and display profiles |
| `bin/`        | `~/.local/bin/`              | Helper scripts used by the config and plugins |
| `share/`      | `~/.local/share/`            | `display-profiles/`: Python backend of the Displays & Workspaces manager (called by `bin/omarchy-display-profiles`) |
| `install.sh`  | n/a                          | Interactive installer (see [Installing](#installing)) |

Not included: third-party plugins (e.g. `jankeesvw.notification-center`, which has its own repo), wallpapers, `.bak` files and `plugins-archive/`.

## Plugins (`plugins/`)

| Plugin | Kind | Description |
|--------|------|-------------|
| `bw-vault` | bar widget (System) | Button that opens/closes the Bitwarden CLI vault window. Tracks the running state via a PID file in `$XDG_RUNTIME_DIR` and calls `bw-vault-toggle` / `bw-vault-exit`. |
| `yonathan.displays` | overlay | "Displays & Workspaces" manager. Arrange monitors, name each monitor's own workspaces 1-0 and show/hide them in the bar and menus, and switch display profiles automatically. Themed with Omarchy's own kit (Button, theme fills/borders, section headers, popup cards), so it follows the theme's colours and corner radius. Built on Omarchy 4.5's per-monitor workspaces (every monitor has its own 1-10; `SUPER+N` is slot N on the focused monitor). Names and visibility are per profile; app rules belong to a workspace name and apply in every profile using it. Logic lives in `Logic.js` (with tests in `tests/`); the backend is `share/display-profiles/`. Opened with `SUPER+SHIFT+N` or the `trigger.displays` menu entry. |
| `yonathan.monitor-profile` | bar widget (System) | Shows the active monitor/workspace profile (e.g. `desk`) in the bar. |
| `yonathan.tray` | bar widget (Status) | Custom system tray (status notifier items), cloned from `omarchy.tray`. |
| `yonathan.workspace-switcher` | overlay (kept loaded) | Workspace switcher and window mover over every connected monitor, styled like Omarchy's menu (theme `[menu]` colours, search line as header). One column per monitor, left to right, listing its visible workspaces with the Super+N key, name and icons of the open windows; a dot marks the workspace each monitor shows. Type to filter by name, app or monitor; arrows move, 1-0 picks that slot on the current monitor, Enter does the action and Shift+Enter the other one (switch ↔ bring the focused window). Opened with `SUPER+M` / `ALT+SPACE` (switch) and `SUPER+SHIFT+M` (move). Logic in `SwitcherModel.js` (tests in `tests/`). |
| `yonathan.clock` | bar widget (Time) | Clone of `omarchy.clock`: date/time label with a calendar popup. `calendar-auth.py` signs in once to Microsoft 365 and stores the token in the system keyring (`secret-tool`); `calendar-fetch.py` reads events from Microsoft Graph. Needs the plugin's `.venv` Python packages. |
| `yonathan.copilot-usage` | bar widget (Productivity) | GitHub Copilot AI credit usage for the orgs in `config.json`, read with `gh api`. Shows included-credit use and extra spend; click for a panel with a daily chart. |
| `yonathan.workspaces` | bar widget (Compositor) | Workspace indicators, cloned from `omarchy.workspaces`. Each bar shows its own monitor's visible workspaces, named from `hypr/workspace-order.json`; hidden ones never show. Ids come from Omarchy's per-monitor blocks (`~/.local/state/omarchy/monitor-workspaces`). Logic in `WorkspaceOrder.js` (tests in `tests/`). |
| `yonathan.spotify` | bar widget (Media) | Keyboard-driven Spotify player in Quickshell: playback, search, playlists, albums, album art and Spotify Connect devices. Tokens live in the XDG state dir, not in the repo. |
| `yonathan.tailscale` | bar widget (Network) | Clone of `omarchy.tailscale`: shows Tailscale status, switches connections, browses machines, copies a machine's IP, name or DNS name, and sends files with Taildrop. |
| `yonathan.workspace-backgrounds` | bar widget (Appearance) | Assign a background image to each workspace. The panel stores the mapping in a state file and applies it with `omarchy-theme-bg-set`; images are picked via `omarchy-theme-bg-switcher`. |
| `yonathan.remmina-launcher` | overlay (kept loaded) | Searchable launcher over saved Remmina connections; selecting one opens it. Opened with `SUPER+R`; floated and centered by a window rule in `hyprland.lua`. |
| `yonathan.next-meeting` | bar widget (Productivity) | Shows the next meeting today with a countdown (hidden when none is left) and opens its Teams link in the Teams PWA on click. `next-meeting.py` reads a published Outlook ICS URL from `~/.config/omarchy/next-meeting.url` (not in the repo; must be published with "Can view all details"). Setup: `python3 -m venv .venv && .venv/bin/pip install -r requirements.txt` inside the plugin dir. |
| `jvdp.launcher` | menu (kept loaded) | Third-party all-in-one launcher by jvdp ([jvdp11/omarchy-launcher](https://github.com/jvdp11/omarchy-launcher)): apps, Omarchy commands, files, calculator, clipboard, emoji, snippets, quicklinks and more, with a Python backend. Vendored here as a copy. Toggle with `omarchy-shell shell toggle jvdp.launcher`. |
| `yonathan.nag` | overlay (kept loaded) | Single-line bar for throwaway reminders, e.g. `nag pizza in 15m`, `tea 1h30m`, `call mom at 14:30`. Hands off to `omarchy reminder`. Opened with `SUPER+SHIFT+P`; floated and centered by a window rule in `hyprland.lua`. |
| `yonathan.tiling-presets` | overlay (kept loaded) | Preset tiling layouts for the focused workspace. `SUPER+SHIFT+L` opens a picker of cards, each with a miniature of the layout; 1-9 or Enter applies one, E (or the pencil on a card) edits it. A floating editor window (themed like Displays & Workspaces) adds, renames, reorders, duplicates and deletes presets and sets each one's layout (dwindle, master, scrolling, monocle), main-window side and size (master), and scrolling direction and column width, with a live preview. The Tiles layout is your own rows or columns: list tile sizes (e.g. 25 / 50 / 25 from top to bottom for a portrait monitor); windows fill the tiles in opening order, fewer windows share the whole area in the same proportions and extra ones share the last tile. It is a custom Hyprland layout, `layouts.lua` (`tp_tiles`), and its sizes are kept per workspace and restored on reload. Each preset is offered on any monitor, or only landscape or portrait ones: the picker lists the presets for the focused workspace's monitor (rotation counted), numbered 1-9, and draws portrait previews narrow; the editor has an "Offered on" switch (the defaults include portrait-only "Main on bottom" and "Rows"). Presets are stored in `~/.config/omarchy/tiling-presets.json` (seeded from `defaults.json`). `bin/tiling-preset` (`apply <number or name>`, `state`, `list`, `save`) does the work through `hyprctl eval` and saves the choice like `SUPER+L` does, so it survives a reload; it can be bound to a key directly. It finds the plugin through its own path, so install it as a symlink: `ln -s ~/.config/omarchy/plugins/yonathan.tiling-presets/bin/tiling-preset ~/.local/bin/`. Needs `master.new_status = "slave"` in `looknfeel.lua` (global; Hyprland has no per-workspace form) for the first window to stay the main one. Logic in `Logic.js` (tests in `tests/`). Floated and centered by a window rule in `hyprland.lua`. |

## Omarchy settings (`omarchy/`)

- **`shell.toml`**: base font size (`12`).
- **`shell.json`**: Omarchy shell config.
  - `idle`: screensaver after 150 s, lock after 300 s.
  - `bar`: top position, opaque, centered on `omarchy.clock`.
    - Left: Omarchy menu, `yonathan.workspaces`, `yonathan.workspace-backgrounds`.
    - Center: keyboard layout, indicators, clock (`dddd HH:mm`, alt format `d MMMM 'W'ww yyyy`), `yonathan.next-meeting`, weather, system update.
    - Right: `yonathan.monitor-profile`, `yonathan.tray`, `bw-vault`, notification center, tailscale, agents, bluetooth, network, monitor, audio, power.
  - `plugins`: loaded plugins (`yonathan.displays`, `yonathan.remmina-launcher`, `yonathan.nag`, `yonathan.tiling-presets`, `bw-vault`, `jvdp.launcher`).
- **`extensions/omarchy-menu.jsonc`**: adds to the Omarchy menu (`omarchy menu summon <name>`):
  - `trigger.displays`: open Displays & Workspaces.
  - `trigger.monitor-profile.*`: apply a display profile (`omarchy-display-profiles apply <name>`).
  - `trigger.workspaces.*`: switch to a visible workspace on any monitor (`omarchy-workspace-switch OUTPUT:SLOT`). Generated by `omarchy-display-profiles` on every apply.
  - `trigger.move-window-workspace.*`: move the focused window to a visible workspace on any monitor, or the scratchpad (`omarchy-workspace-move-window`). Generated the same way.
- **`hooks/`**: Omarchy hooks. The `post-update.d/*.hook` files invite you (once) to install Voxtype dictation, pick a default agent and set up the fingerprint reader. `*.sample` files are the stock examples.
- **`themes/`**, **`themed/`**: theme color/icon files and a sample template.
- **`branding/`**: `about.txt` and `screensaver.txt`.

## Hyprland (`hypr/`)

- **`hyprland.lua`**: entry point. Loads the Omarchy defaults, then `monitors`, `input`, `bindings`, `looknfeel`, `autostart`, and the generated `workspace-profile.lua`.
- **`monitors.lua`**: default monitor rule (preferred mode, auto position, scale 1) plus an `omarchy-display-profiles`-managed block for the internal panel (`eDP-1`).
- **`input.lua`**, **`looknfeel.lua`**: personal override files; mostly commented examples (Omarchy defaults apply). `looknfeel.lua` sets `master.new_status = "slave"` so new windows join the master layout's stack.
- **`bindings.lua`**: custom keybindings.

  | Key | Action |
  |-----|--------|
  | `SUPER+B` | Toggle Bitwarden vault (`bw-vault-toggle`) |
  | `ALT+SPACE`, `SUPER+M` | Workspace switcher (`yonathan.workspace-switcher` plugin) |
  | `SUPER+SHIFT+M` | Move window to a workspace (`yonathan.workspace-switcher` plugin; replaces Spotify) |
  | `SUPER+N` | Workspace launcher plugin |
  | `SUPER+SHIFT+N` | Displays & Workspaces manager |
  | `SUPER+SHIFT+ALT+arrows` | Move window to the workspace on the monitor in that direction |
  | `SUPER+R` | Remmina launcher (`yonathan.remmina-launcher` plugin) |
  | `SUPER+SHIFT+P` | Disposable alarm (`yonathan.nag` plugin) |
| `SUPER+SHIFT+L` | Tiling presets (`yonathan.tiling-presets` plugin) |
| `SUPER+SHIFT+Z` | Snap window to a zone (`yonathan.tiling-presets` plugin) |
- **`autostart.lua`**: starts `omarchy-display-profiles watch` (auto-switch profile on monitor changes), launches the daily apps (opencode, Zen, Zed, Remmina, Slack, Chromium web apps) and uses window rules to place each on its workspace. Also points `SSH_AUTH_SOCK` at the systemd user `ssh-agent.socket`.
- **`workspace-profile.lua`**: *generated* by `omarchy-display-profiles` for the active profile. Don't edit by hand; use the Displays & Workspaces manager.
- **`workspace-order.json`**: generated per-monitor workspace slots (name, hidden) for the active profile; read by the bar widget.
- **`display-profiles/`**
  - `catalog.json`: app rules per workspace name (app class patterns, launch commands), shared by all profiles.
  - `profiles/*.json`: monitor layouts, matched by make/model/serial, each with ten named/hidden workspace slots per monitor: `desk`, `laptop`, `office`, `office-4k`, `office-corner`, `office-andere-hoek`, `office-meetingroomhdmi`, `andere-office`, `tv`, `new-profile`.
- **`hyprsunset.conf`**: identity profile, so hyprsunset doesn't tint the screen by default (night light is opt-in).
- **`xdph.conf`**: xdg-desktop-portal-hyprland screencopy: allow tokens by default and use `hyprland-preview-share-picker`.
- **`.luarc.json`**: Lua language server config.

## Scripts (`bin/`)

| Path | Install location | Description |
|------|------------------|-------------|
| `bin/bw-vault`, `bin/bw-vault-reload`, `bin/bw-vault-toggle`, `bin/bw-vault-exit` | `~/.local/bin/` | The fzf vault picker, its sync/reload helper, and open/close of the window; exit locks the vault. Opening uses a cached index in `$XDG_RUNTIME_DIR`; `ctrl-r` runs `bw sync` and reloads. On first start after a reboot it lists from the local cache and syncs in the background. |
| `bin/omarchy-display-profiles` | `~/.local/bin/` | Applies/watches display profiles and generates `workspace-profile.lua`, `workspace-order.json` and the menu entries. Wrapper around `share/display-profiles/displayprofiles.py` (tests: `python3 -m unittest discover -s share/display-profiles/tests`). |
| `bin/omarchy-workspace-switch`, `bin/omarchy-workspace-move-window` | `~/.local/bin/` | Switch to / move a window to a workspace, given as `OUTPUT:SLOT` (e.g. `DP-6:1`), a workspace name or an id. |
| `bin/wait-for-notifications` | `~/.local/bin/` | Waits for the notification service before launching an app (used in autostart). |

## External dependencies

Not stored here: the Omarchy-provided `omarchy-*` commands.

## Installing

```sh
git clone git@github.com:ybensoussan/omarchy-plugins.git
cd omarchy-plugins
./install.sh
```

`install.sh` shows a picker (uses [`gum`](https://github.com/charmbracelet/gum), which ships with Omarchy; falls back to a numbered prompt) where you choose what to install:

- each plugin individually (`plugins/*` -> `~/.config/omarchy/plugins/`)
- Omarchy shell settings (`shell.json`, `shell.toml`)
- Omarchy menu extension
- Omarchy hooks
- Omarchy themes, templates and branding
- Hyprland config (`hypr/` -> `~/.config/hypr/`)
- helper scripts (`bin/` -> `~/.local/bin/`)

Options:

| Flag | Effect |
|------|--------|
| `--all` | Install everything without prompting |
| `--link` | Symlink instead of copy, so edits in `~/.config` go straight into the repo (handy for committing changes) |
| `--dry-run` | Print what would be done without changing anything |

Anything that already exists is moved aside as `<name>.bak.<timestamp>` before being replaced, and already-correct symlinks are left alone.

After installing, apply the changes:

```sh
hyprctl reload
omarchy-restart-shell
```

Notes:
- `shell.json` enables plugins by id. Selecting only some plugins means the matching bar entries in `shell.json` will refer to plugins that aren't installed, so install the shell settings together with the plugins they list.
- `hypr/workspace-profile.lua`, `workspace-order.json` and the monitor profiles in `display-profiles/` are specific to my monitors (matched by make/model/serial). On other hardware, install the config and then recreate profiles with the Displays & Workspaces manager (`SUPER+SHIFT+N`).
