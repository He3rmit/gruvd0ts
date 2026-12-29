# gruvd0ts — Gruvbox Dark Hyprland Dotfiles 🚀

A declarative, hardware-agnostic Arch Linux + Hyprland dotfiles project built around a **Gruvbox Dark** baseline, Pywal-driven wallpaper theming, and fully modular per-machine host profiles.

## 🔗 Repository
- **Primary (GitLab):** https://gitlab.com/He3rmit/gruvd0ts
- **Mirror (GitHub):** https://github.com/He3rmit/gruvd0ts
- **Release:** `v1.0.0` (see [CHANGELOG.md](CHANGELOG.md))

> [!IMPORTANT]
> **REQUIREMENTS**
> - Arch Linux (or an Arch-based distro) with Hyprland **>= 0.57** (native Lua configuration).
> - Keybinds and configs are at your discretion — review them before deploying. Use at your own risk and pace. — **He3rmit**

## 🛠️ Key Features

- **Local Host Profiles**: Complete separation of `core/` logic and `hosts/` machine configs. Your monitor, GPU drivers, capability flags, and personal tweaks stay in a Git-ignored vault.
- **Unified Host Template**: One `hosts/_template/default/` starter driven by `profile.conf` capability flags (`HAS_BATTERY`, `HAS_BACKLIGHT`, `HAS_TOUCHPAD`, `HOST_TYPE`), auto-detected by the installer when a profile is created.
- **Native Hyprland 0.57 Lua**: All config uses `hl.*` / `hl.dsp.*`; `Alt + Tab` is a single-line Lua previous-window focus bind, and window rules use `hl.window_rule`.
- **Gruvbox Dark Fallback + Pywal Contrast Guard**: Wallpaper colors are generated via Pywal, then passed through a shared contrast guard that enforces readable foreground/accent contrast and emits safe `colors.json`, `colors.lua`, `colors-rofi-dark.rasi`, and `colors-kitty.conf` files. Cold boot falls back to Gruvbox Dark.
- **Canonical Waybar**: One flat Gruvbox Dark bar (`core/waybar/config.jsonc` + `style.css`): workspaces + keybinds + hover-expanding `mpris` pill on the left, time-only clock with calendar tooltip in the center, and `group/audio` (`wireplumber` + hover `pulseaudio/slider`), network, battery, dedicated `group/tray` drawer, `group/extras` hover drawer (CPU/RAM, Bluetooth device battery %, nested brightness slider, language), and power pill on the right; host overrides live in `hosts/<profile>/waybar/`.
- **Mako Notifications**: Minimal `core/mako/config` (Gruvbox Dark, DND mode) plus a Rofi notification menu (`Super + N`) for DND, restore, dismiss, and history.
- **Rofi-First Actions**: `Super + Shift + A` opens the compact 3×4 on-demand action menu (gamemode, projection, recorder, presentation mode, mic mute, volume mute, night light, hotspot, network, Bluetooth, notifications, lock) with consistent `( ON )` / `( OFF )` labels; `Super + Shift + P` opens the 5×1 power bar; `Super + Shift + W` / `B` launch `nmtui` / `bluetoothctl` in a floating terminal.
- **Terminal Stack**: JetBrainsMono Nerd Font kitty with a Gruvbox Dark 16-color fallback, flat Starship prompt (`python` + `cmd_duration`), and a trimmed fastfetch layout with a transparent eclipse Kitty-protocol logo (`core/fastfetch/eclipse.png`).
- **Wallpaper Selector**: Merges the tracked Gruvbox starter library with your private `~/Pictures/Wallpapers/` collection.
- **Hardware Auto-Alignment**: Detects battery/backlight/touchpad capabilities, GPU vendor (NVIDIA/Intel/AMD), backlight device, and touchpad name during installation.
- **International Ready**: Physical keycodes keep navigation identical across QWERTY, AZERTY, QWERTZ, and more.
- **Tiered Installer**: Lean `CORE_PACKAGES` plus opt-in extras (Thunar plugins, tray apps, Qt Wayland, Flatpak + GTK sync, `gruvbox-plus-icon-theme`, `papirus-icon-theme`, `bibata-cursor-theme`, and media/hardware opt-ins: `wf-recorder`, `hyprpicker`, `hyprsunset`, `mpv`/`mpvpaper`, `ttf-sharetech-mono-nerd`).
- **Interactive SDDM Background**: When deploying the SDDM module from a TTY, `gum choose` lets you pick `Keep current`, a starter wallpaper, or a personal `~/Pictures/Wallpapers` image; non-interactive runs keep the host vault/default.

---

## ⚡ Quick Start

```bash
# 1. Clone the repository
git clone https://gitlab.com/He3rmit/gruvd0ts.git ~/gruvd0ts
cd ~/gruvd0ts

# 2. Run the interactive deployment engine
./installer/install.sh
```

During installation you will select or create a **Host Profile**, confirm the detected hardware capabilities, and optionally select a first wallpaper for Pywal bootstrapping.

---

## 🖼️ Showcase

![Demo Showcase](docs/screenshots/demo.gif)

| | |
| --- | --- |
| ![Bluetooth management with bluetoothctl](docs/screenshots/showcase1.png)<br>**Bluetooth (`bluetoothctl`)** | ![Network management with nmtui](docs/screenshots/showcase2.png)<br>**Network (`nmtui`)** |
| ![Rofi power menu](docs/screenshots/showcase4.png)<br>**Power menu** | ![Rofi application launcher](docs/screenshots/showcase5.png)<br>**Application launcher** |
| ![Rofi action menu](docs/screenshots/showcase6.png)<br>**Action menu** | ![Wallpaper selector grid](docs/screenshots/showcase7.png)<br>**Wallpaper selector** |
| ![gruvd0ts desktop — Gruvbox Dark Waybar, Kitty with fastfetch eclipse logo, and btop](docs/screenshots/showcase3.png)<br>**Terminal overview** | |

---


## 📖 Documentation

- [MANUAL.md](MANUAL.md) — Day-to-day usage: keybinds, Waybar engine, and theming.
- [DIY_GUIDE.md](DIY_GUIDE.md) — Host Vault setup and `profile.conf` flags.
- [CHANGELOG.md](CHANGELOG.md) — Version history and release notes.
- [LICENSE](LICENSE) — GNU GPL v3.0.

---

## 📂 Repository Structure

```
gruvd0ts/
├── core/              # SHARED LOGIC (configs, waybar/mako/rofi UI, pywal guard)
├── hosts/             # PERSONALIZATION (local profiles, Git-ignored)
│   ├── _template/     # Unified starter kit (capability-driven)
│   └── [your-host]/   # Your private configs (PROTECTED & IGNORED)
├── hyprland/          # MODULAR WM CONFIG
│   ├── modules/       # Keybinds, Visuals, Autostart, Input
│   └── hyprland.lua  # Main entry point
├── home/              # SHELL ENVIRONMENT (.zshrc, .bashrc)
├── installer/         # DEPLOYMENT ENGINE
└── tests/             # LOCAL CI + VM HARNESS
```

---

## 🚀 Highlights in v1.0.0

- **Minimal passive layer**: native Hyprland 0.57 Lua + canonical flat Gruvbox Dark Waybar + Mako notifications, with Rofi as the single transient UI (app launcher, window switcher, power/action/notification menus, clipboard, wallpaper).
- **Waybar layout**: workspaces + keybinds + hover-expanding `mpris` pill on the left, time-only clock with calendar tooltip, and `group/audio`, network, battery, `group/tray` and `group/extras` hover drawers, and power pill on the right.
- **Terminal stack**: JetBrainsMono kitty with Gruvbox Dark 16-color fallback, flat Starship prompt (`python` + `cmd_duration`), trimmed fastfetch with an 11-line Kitty-protocol `eclipse.png` logo.
- **Wallpapers & theming**: ten 4K Gruvbox wallpapers (`dune`, `dusk`, `eclipse`, `ember`, `grid`, `night`, `ply`, `range`, `ridge`, `wave`), Pywal contrast guard + cold-boot fallback, deduped Mako toasts/history, and consistent `( ON )` / `( OFF )` toggle labels.
- **Installer**: interactive SDDM background picker, immediate abort on cancelled sudo, opt-in `gruvbox-plus-icon-theme` with `Gruvbox-Plus-Dark` preference, and a clean `core/` vs `hosts/` split.
- **Opt-in extras**: `wf-recorder`, `hyprpicker`, `hyprsunset`, `mpv`/`mpvpaper` live wallpapers, `gruvbox-plus-icon-theme`, and ShareTech Mono are optional packages.

---

**Enjoy your new setup!** 🚀
