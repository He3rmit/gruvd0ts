# Changelog

All notable changes to gruvd0ts are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

---

## [v1.0.0] - 2026-12-26

### Added
- **Standalone `gruvd0ts` baseline**: declarative Arch Linux + Hyprland dotfiles built around a Gruvbox Dark palette, Pywal-driven wallpaper theming, and a Git-ignored per-machine `hosts/<profile>/` vault.
- **Native Hyprland 0.57 Lua configuration** (`hyprland/hyprland.lua`, `hl.*` / `hl.dsp.*`, `hl.window_rule`, single-line `Alt + Tab` previous-window focus).
- **Canonical flat Gruvbox Dark Waybar** (`core/waybar/config.jsonc`, `core/waybar/style.css`):
  - Left: workspaces, keybinds pill, hover-expanding `mpris` media pill (compact label collapsed → longer title on hover).
  - Center: time-only clock with calendar tooltip.
  - Right: `group/audio` (`wireplumber` + hover `pulseaudio/slider`), network, battery, dedicated `group/tray` drawer, collapsible `group/extras` drawer (`CPU`/`RAM`, Bluetooth with device battery %, nested `group/brightness` + `backlight/slider`, keyboard language), and power pill.
- **Mako notifications + Rofi menus**: minimal `core/mako/config` (DND mode, deduped toast header), notification menu (`Super + N`), 3×4 action menu with `Mute Volume`, `Lock`, and `( ON )` / `( OFF )` toggles (`Super + Shift + A`), 5×1 power bar (`Super + Shift + P`).
- **Terminal stack**: `core/kitty/kitty.conf` (JetBrainsMono Nerd Font, block cursor, Gruvbox Dark 16-color fallback), `core/starship.toml` (flat prompt with `python` and `cmd_duration`), `core/fastfetch/config.jsonc` + `core/fastfetch/eclipse.png` (trimmed module list with a transparent Kitty-protocol `eclipse` logo).
- **Theming & assets**: Pywal contrast guard (`core/wal/contrast-guard.py`) with Gruvbox Dark cold-boot fallback; ten 4K Gruvbox wallpapers (`dune`, `dusk`, `eclipse`, `ember`, `grid`, `night`, `ply`, `range`, `ridge`, `wave`) in `core/wallpapers/library/`.
- **Installer**: unified host template with capability auto-detection (`HAS_BATTERY`, `HAS_BACKLIGHT`, `HAS_TOUCHPAD`, `HOST_TYPE`), interactive SDDM background picker (`gum choose` on TTY, persisted in `hosts/<profile>/sddm-background`), clean `core/` vs `hosts/` deployment, and an uninstaller.
- **Optional extras**: `wf-recorder`, `hyprpicker`, `hyprsunset`, `mpv`/`mpvpaper`, `ttf-sharetech-mono-nerd`, `gruvbox-plus-icon-theme` (AUR stable), `papirus-icon-theme`, `bibata-cursor-theme`; scripts guard optional tools with `command -v`.
- **Validation & tests**: local CI runner (`./tests/run-local-ci.sh`) covering shell/Lua/Python syntax, JSONC, CSS/RASI styles, Hypridle/Hyprlock configs, keybind targets, UI regressions, media idle-inhibit watcher, mic toggle, pacman closure, VM harness, installer first-run, mirror-hotplug, gamemode restore, permissions, symlinks, host privacy, secret checks, and Stow template deployment.

### Changed
- **Waybar layout** (Waybar 0.16 group drawers): `mpris` pinned to the left with native builtin click controls (left play/pause, middle previous, right next) and hover-expanded title; secondary modules grouped under `group/extras` with a dedicated `group/tray` drawer; `group/audio` and nested `group/brightness` sliders; `#mpris.stopped` hides the empty pill.
- **Notifications**: volume/brightness/mic toasts pass explicit `-a` app names with concise bodies; notification history omits generic `notify-send`/redundant app names; Mako live toast format is `<b>%s</b>\n%b`.
- **Menus**: action menu uses a compact 3×4 grid (with Lock); power menu uses a single-row 5×1 bar; Rofi launcher placeholder simplified to `Search apps...`.
- **Installer**: `keep_sudo_alive` fails fast and both `install.sh`/`uninstall.sh` abort immediately when sudo authorization is cancelled or fails; GTK icon theme prefers `Gruvbox-Plus-Dark`, then `Papirus`, then system default; `core/mako/config` searches `/usr/share/icons/Gruvbox-Plus-Dark` first.
- **Terminal**: Starship uses verified Nerd Font v3 glyphs and removes unconditional powerline caps; kitty colors default to Gruvbox Dark before Pywal overrides.

[unreleased]: https://gitlab.com/He3rmit/gruvd0ts/compare/v1.0.0...HEAD
