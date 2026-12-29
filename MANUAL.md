# 🚀 gruvd0ts — User Manual

> *"A modular, portable, Gruvbox-first desktop environment for Arch + Hyprland."*

## 1. Core Architecture — The Profile Standard
Your desktop is split into two layers so configuration stays portable and private:

- **Core (`core/`, `hyprland/`)**: The shared engine, visuals, and UI components. Hardware-agnostic and updated by the project.
- **Host (`hosts/`)**: Your machine-specific vault. Stores monitor calibration, scaling, capability flags, hardware drivers, and personal keybinds in a Git-ignored directory.

### 🛡️ The Golden Rule of Profiles
**Never edit files directly in `~/.config/`.**
The deployment engine performs automated cleanup before linking and will overwrite real files or manual overrides placed directly in `~/.config/`.
Always edit your vault under `~/gruvd0ts/hosts/[your-profile]/`; the installer links it for you.

---

## 1.5 The Modern "Atomic" Deployment Engine
The installer is designed to be plug-and-play on any existing environment.

1. **Automated Cleanup**: Before GNU Stow runs, the engine sweeps pre-existing symlinks and conflicts in `~/.config/`, guaranteeing a clean target and backing up your real `~/.zshrc`.
2. **Reliable Symlink Creation**: `hyprland.lua` and `user-keybinds.lua` are ignored by GNU Stow and swapped atomically via `mv -T` to defeat Hyprland's config watcher.
3. **Strict `--no-folding`**: GNU Stow always creates real directories and individual symlinks, protecting the repository from reverse-writes.
4. **No Runtime Config Mutation**: Waybar uses one canonical config/style and Mako one config; no switcher rewrites files at runtime. Legacy `~/.config/swaync` / `~/.config/wlogout` symlinks pointing into this repo are cleaned up automatically.
5. **Hardware Auto-Alignment**:
   - **Capabilities**: New profiles auto-detect `HAS_BATTERY`, `HAS_BACKLIGHT`, `HAS_TOUCHPAD`, and `HOST_TYPE` into `profile.conf`.
   - **Touchpad**: The installer inspects `hyprctl devices -j` and binds the detected touchpad name.
6. **Interactive SDDM Background**: On a TTY with `gum`, the `03-sddm-theme` module prompts to keep the current background, pick a starter wallpaper, or pick a personal `~/Pictures/Wallpapers` image; the choice is saved to `hosts/<profile>/sddm-background`. Non-interactive runs keep the current host vault/default. Cancelled/failed `sudo` authorization aborts immediately.

---

## 2. Keybind Lexicon (mainMod = SUPER)

Shortcuts use **physical keycodes**, keeping hand positions identical on QWERTY, AZERTY, QWERTZ, and more.

### 🧩 Learning the Shortcuts
1. Press `Super + Alt + /` to open the searchable **Keybinds Cheat Sheet**.
2. Click the **Question Mark** button in Waybar.
3. The cheat sheet parses your live configuration, so it always reflects active binds.

### 🚀 Group 1: Basic Launchers
| Key | Action |
|:---|:---|
| `Super + Q` | **Terminal** (Kitty) |
| `Super + E` | **File Manager** (Thunar) |
| `Super + Space` | **App Launcher** (`rofi -show drun`) |
| `Super + Tab` | **Window Switcher** (search and focus across all workspaces) |
| `Alt + Tab` | **Previous Window** (instant focus toggle, no menu) |
| `Super + Alt + W` | **Wallpaper Selector** |
| `Super + Alt + /` | **Keybinds Cheat Sheet** |

### 🎯 Group 2: Personal Workspaces
*The standard special workspace is global. Create custom workspaces in `hosts/[profile]/user-keybinds.lua`.*
| Key | Action |
|:---|:---|
| `Super + S` | **Standard** special workspace (scratchpad) |

### 🪟 Group 3: Window Controls
| Key | Action |
|:---|:---|
| `Super + C` | Close active window |
| `Super + V` | Toggle floating |
| `Super + F` | Toggle fullscreen |
| `Super + J` | Toggle split/join |
| `Super + P` | Toggle pseudo |
| `Super + Shift + Direction` | Swap/move window in direction |

### 🛰️ Group 4: System & UI
| Key | Action | Details |
|:---|:---|:---|
| `Super + N` | **Notification Menu** | Mako/Rofi menu: toggle DND, restore last, dismiss all, history. |
| `Super + L` | **Screen Lock** | Lock with Hyprlock. |
| `Super + B` | **Power Cycle** | Cycle Performance / Balanced / Power Saver. |
| `Super + Shift + A` | **Action Menu** | On-demand Rofi actions: gamemode, projection, recorder, presentation mode, mic mute, night light, hotspot, network, Bluetooth, notifications. |
| `Super + Shift + V` | **Clipboard History** | Browse and paste clipboard history (Rofi). |
| `Super + Shift + W` | **Network Manager** | Launch `nmtui` in a floating terminal (`gruvd0ts-tui`). |
| `Super + Shift + B` | **Bluetooth** | Launch `bluetoothctl` in a floating terminal (`gruvd0ts-tui`). |
| `Super + Shift + G` | **Game Mode** | Low-latency gaming mode (temporarily adjusts visual effects; restores on disable). |
| `Super + Shift + P` | **Power Menu** | Rofi session menu: logout, suspend, hibernate, reboot, shutdown (Lock is in the Actions menu or `Super + L`). |
| `Super + Alt + Space` | **Keyboard Layout** | Cycle configured layouts. |
| `Super + Alt + M` | **Display Project** | Projection menu (Duplicate / Extend / PC only / Second only). |
| `Print` | **Screenshot** | Full monitor screenshot to clipboard. |
| `Shift + Print` | **Screenshot & Annotate** | Region capture with Satty. |
| `Super + Shift + R` | **Screen Recorder** | Toggle region recording. |
| `Super + Alt + R` | **Fullscreen Recorder** | Toggle full monitor recording. |

### 🧩 Action Menu & Notifications
`Super + Shift + A` opens the compact 3×4 Rofi action menu (`selector.rasi`): Gamemode, Display Projection, Recorder (when `wf-recorder` is installed), Presentation Mode, Mute Microphone, Mute Volume, Night Light (when `hyprsunset` is installed), Wi-Fi Hotspot (`nmcli` AP mode), Network (`nmtui`), Bluetooth (`bluetoothctl`), Notifications, and Lock (`hyprlock`). All boolean toggles show `( ON )` / `( OFF )`. `Super + Shift + P` opens the 5×1 power bar.

Notifications render through **Mako** (`core/mako/config`, Gruvbox Dark + DND mode; toast `<b>%s</b>\n%b` header). `Super + N` opens the notification menu: Toggle DND, Restore Last, Dismiss All, and History (`makoctl history -j`).

---

## 3. 📺 Waybar & Theming

### 🧩 Canonical Waybar
- One bar: `core/waybar/config.jsonc` with a flat Gruvbox Dark `core/waybar/style.css`.
- Native modules: workspaces + keybinds pill + `mpris` media pill on the left (`mpris` auto-hides when stopped; hover expands the compact pill to the full title; left-click play/pause, middle-click previous, right-click next), time-only clock with calendar tooltip in the center; right side has `group/audio` (`wireplumber` + hover `pulseaudio/slider`), network (`nmtui`), `battery` (auto-hides on desktops), `group/tray` hover drawer (`󰀻` for tray icons), `group/extras` hover drawer (`󰒓` wrapping CPU/RAM, Bluetooth (`bluetoothctl`, battery % for connected devices), nested `group/brightness` with hover `backlight/slider`, keyboard language), and a power pill (`power-menu.sh`).
- **Host overrides:** place `config.jsonc` and/or `style.css` in `hosts/<profile>/waybar/`; the installer links them over the core files.

### 🧩 Wallpaper & Pywal
- The **Wallpaper Selector** merges the tracked Gruvbox starter library with your private `~/Pictures/Wallpapers/` collection.
- Choices persist in `~/.config/wallpapers/.current_wallpaper`; missing/removed wallpapers fall back to the bundled default.
- Pywal extracts a palette from the selected wallpaper. A shared **contrast guard** then raises foreground/accent tokens to readable minimums and ensures `colors.json`, `colors.lua`, `colors-rofi-dark.rasi`, and `colors-kitty.conf` always exist.
- **Cold-boot fallback**: Gruvbox Dark ensures the desktop remains readable before Pywal has run.

---

## 4. 🛠️ Migration Guide

### Phase 1: Identify Your Vault Contents
Your personal data lives in `hosts/[profile]/`:
- `profile.conf`: Hardware manifest, display scaling, keyboard layout, capability flags.
- `user-keybinds.lua`: Personal workspaces and app shortcuts.
- `user-windowrules.lua`: Machine-specific app behavior and gaming rules.
- `user-visuals.lua`: Hardware-specific rendering and visual comfort.
- `monitor.lua`: Monitor resolution, refresh, and scaling rules.
- `nvidia.lua`: Optional NVIDIA driver variables.
- `hypr-host.lua`: Hardware triggers (volume, brightness, media keys, projection).
- `hypridle.conf` / `hyprlock.conf`: Optional host-specific idle and lock configuration.
- `shell.local`: Machine-specific shell aliases and variables.

### Phase 2: Deploy
```bash
cd ~/gruvd0ts
./installer/install.sh
```
The installer checks for Hyprland >= 0.57, detects GPUs and hardware capabilities, and can optionally install extra packages. Media/hardware and theming opt-ins (`wf-recorder`, `hyprpicker`, `hyprsunset`, `mpv`/`mpvpaper`, `ttf-sharetech-mono-nerd`, `gruvbox-plus-icon-theme`, `papirus-icon-theme`) are skipped by default; scripts guard for them with `command -v`. If `gruvbox-plus-icon-theme` is installed, GTK/Mako prefer `Gruvbox-Plus-Dark` before `Papirus`.

### Phase 3: Customize
- Edit `monitor.lua` to lock refresh rate and scaling.
- Edit `profile.conf` for keyboard layouts (`KB_LAYOUT="us,jp"`) and options (`KB_OPTIONS="grp:alt_shift_toggle"`).
- Edit `user-keybinds.lua` for personal shortcuts. `hypridle.conf` now ships hardware-guarded defaults in core; add a host override only if this machine needs different timeouts. `hyprsunset` is opt-in (requires `hyprsunset` installed and a non-empty `~/.config/hypr/hyprsunset.conf`).
- Re-run the installer (or module `01-stow-configs`) to propagate changes.


## 5. Display Calibration & Scaling
1. **Monitor Wizard**: During profile creation, select your monitor name and scaling factor; the installer writes `monitor.lua`.
2. **Resolution Agnostic**: Waybar and UI scale with your `monitor.lua` scale factor. On 4K, set `scale = "2"` in `monitor.lua`.
3. **Multi-Monitor**: Add explicit `hl.monitor(...)` entries per output in `monitor.lua`; a universal `output = ""` fallback keeps unexpected displays lit.

---

## 6. Security & Git Hygiene
The project uses a **black-hole `.gitignore`** strategy:
- All `hosts/*/` (except `_template`) are ignored.
- `hyprland/modules/colors.lua` (Pywal output) and runtime wallpaper/color caches are ignored.
- Video assets (`*.mp4`) and release archives (`*.tar.gz`) are ignored.
- **Result**: You can fork publicly without leaking hardware names, monitor setups, personal palettes, or large media files.

---

**Enjoy your custom desktop!** 🚀
