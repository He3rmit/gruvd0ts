#!/bin/bash
# ==============================================================================
# GRUVD0TS — UNINSTALL
# Purpose: Safely remove all dotfile symlinks, caches, overrides, and
#          optionally uninstall non-default packages.
# ==============================================================================

cd "$(dirname "$0")" || exit 1
INSTALLER_DIR=$(pwd)
DOTFILES_DIR=$(dirname "$INSTALLER_DIR")
source "$INSTALLER_DIR/scripts/utils.sh"

# ── 0. ENSURE GUM ──────────────────────────────────────────────────────────────
if ! command -v gum &> /dev/null; then
    echo "gum is required for this UI. Install it with: paru -S gum"
    exit 1
fi

clear

# ── 1. SPLASH SCREEN ──────────────────────────────────────────────────────────
gum style \
    --border double \
    --border-foreground 196 \
    --foreground 196 \
    --bold \
    --margin "1 4" \
    --padding "1 8" \
    "███████╗     ██╗███████╗ ██████╗████████╗" \
    "██╔════╝     ██║██╔════╝██╔════╝╚══██╔══╝" \
    "█████╗       ██║█████╗  ██║        ██║   " \
    "██╔══╝  ██   ██║██╔══╝  ██║        ██║   " \
    "███████╗╚█████╔╝███████╗╚██████╗   ██║   " \
    "╚══════╝ ╚════╝ ╚══════╝ ╚═════╝   ╚═╝   "

gum style \
    --foreground 244 \
    --align center \
    --margin "0 4" \
    "GRUVD0TS  //  UNINSTALL  //  v1.0.0"

echo ""

# ── 2. AUTHORIZATION ──────────────────────────────────────────────────────────
gum style --foreground 214 --bold "[ AUTHORIZATION ]"
keep_sudo_alive || exit 1

# ── 3. MODULE SELECTION ───────────────────────────────────────────────────────
echo ""
gum style --foreground 51 --bold "Select Uninstall Modules:"
gum style --foreground 244 \
    "  Unstow Configs           — Remove all symlinks from ~/.config and ~/" \
    "  Clean Media & Wal Cache  — Purge all wallpaper/color caches" \
    "  Clean Wireplumber        — Remove audio config overrides" \
    "  Clean SDDM Theme         — Remove cinematic login override" \
    "  Uninstall Core Rice      — Remove WM (Hyprland), bars, and rice tools" \
    "  Uninstall Extra Apps     — Remove Kitty, Thunar, File-Roller, etc." \
    "  Uninstall Gum Engine     — Purge the UI tool itself after sign-off" \
    "  FULL PURGE               — Everything (Except system-critical items)"
echo ""
gum style --foreground 244 "(TAB or x to toggle selection, ENTER to confirm)"
echo ""

MODULES=$(gum choose --no-limit --show-help \
    "Unstow Configs" \
    "Clean Media & Wal Cache" \
    "Clean Wireplumber" \
    "Clean SDDM Theme" \
    "Uninstall Core Rice" \
    "Uninstall Extra Apps" \
    "Uninstall Gum Engine" \
    "FULL PURGE")

if [ -z "$MODULES" ]; then
    print_warning "No modules selected. Uninstall aborted."
    exit 0
fi

# Check for Full Purge
FULL_PURGE=false
[[ "$MODULES" == *"FULL PURGE"* ]] && FULL_PURGE=true

echo ""
gum style --foreground 196 --bold "Initiating Uninstall..."
if ! gum confirm --prompt.foreground 196 "Are you absolutely sure?"; then
    print_warning "Uninstall aborted."
    exit 0
fi

# ── 4. HELPER: Remove symlink safely ─────────────────────────────────────────
remove_link() {
    local target="$1"
    if [ -L "$target" ]; then
        rm "$target"
        echo "  󰩹  Removed symlink: $target"
    elif [ -f "$target" ]; then
        rm "$target"
        echo "  󰩹  Removed file: $target"
    fi
}

# ── 5. UNSTOW CONFIGS ────────────────────────────────────────────────────────
if [[ "$MODULES" == *"Unstow Configs"* ]] || [ "$FULL_PURGE" = true ]; then
    print_step ">> Removing Stowed Configurations..."

    cd "$DOTFILES_DIR" || exit 1
    stow -D -t "$HOME" home 2>/dev/null
    stow -D -t "$HOME/.config" core 2>/dev/null
    stow -D -t "$HOME/.config/hypr" hyprland 2>/dev/null

    print_step ">> Removing Dynamic XDG Host Overrides..."
    for host_dir in "$DOTFILES_DIR"/hosts/*/; do
        HOST_CONFIG_DIR="$host_dir/.config"
        if [[ -d "$HOST_CONFIG_DIR" ]]; then
            find "$HOST_CONFIG_DIR" -type f | while read -r override_file; do
                rel_path="${override_file#$HOST_CONFIG_DIR/}"
                rm -f "$HOME/.config/$rel_path"
                echo "  󰩹  Removed override: $HOME/.config/$rel_path"
            done
        fi
    done

    print_step ">> Removing explicit overrides..."
    rm -f "$HOME/.config/hypr/host.lua"
    rm -f "$HOME/.config/kitty/host.conf"
    rm -f "$HOME/.config/waybar/config.jsonc"
    rm -f "$HOME/.config/waybar/style.css"
    rm -f "$HOME/.config/hypr/modules/monitor.lua"
    rm -f "$HOME/.config/hypr/modules/nvidia.lua"
    rm -f "$HOME/.config/hypr/user-keybinds.lua"
    rm -f "$HOME/.config/hypr/user-windowrules.lua"
    rm -f "$HOME/.config/hypr/user-visuals.lua"
    rm -f "$HOME/.config/hypr/hypridle.conf"
    rm -f "$HOME/.config/hypr/hypridle-host.conf"
    rm -f "$HOME/.config/hypr/hyprlock.conf"
    rm -f "$HOME/.config/hypr/hyprlock-host.conf"
    rm -f "$HOME/.config/hypr/hyprsunset.conf"
    rm -f "$HOME/.config/hypr/xdph.conf"
    rm -f "$HOME/.config/hypr/hyprland.lua"
    rm -f "$HOME/.zshrc.local"

    print_step ">> Removing generated state files..."
    rm -f "$HOME/.config/hypr/modules/keyboard.lua"
    rm -f "$HOME/.config/hypr/touchpad.lua"
    rm -f "$HOME/.config/hypr/modules/colors.lua"
    rm -rf "$HOME/.config/wallpapers"

    # Restore a minimal .zshrc
    if [ ! -f "$HOME/.zshrc" ]; then
        print_step ">> Restoring minimal .zshrc fallback..."
        cat > "$HOME/.zshrc" << 'FALLBACK'
HISTSIZE=10000
SAVEHIST=10000
HISTFILE=~/.zsh_history
setopt HIST_IGNORE_ALL_DUPS
setopt SHARE_HISTORY
PROMPT='%F{cyan}%n@%m%f:%F{blue}%~%f$ '
export EDITOR=nano
FALLBACK
    fi
fi

# ── 6. CLEAN CACHES ──────────────────────────────────────────────────────────
if [[ "$MODULES" == *"Clean Media & Wal Cache"* ]] || [ "$FULL_PURGE" = true ]; then
    print_step ">> Purging Framework Caches..."
    rm -rf "$HOME/.cache/wal" 2>/dev/null
    rm -rf "$HOME/.cache/wallpaper-thumbnails" 2>/dev/null
    rm -rf "$HOME/.cache/waybar" 2>/dev/null
    rm -rf /tmp/cliphist-thumbnails 2>/dev/null
    echo "  󰩹  Cleaned all wallpaper and color caches."
fi

# ── 7. CLEAN WIREPLUMBER ─────────────────────────────────────────────────────
if [[ "$MODULES" == *"Clean Wireplumber"* ]] || [ "$FULL_PURGE" = true ]; then
    print_step ">> Removing Wireplumber overrides..."
    WP_DIR="$HOME/.config/wireplumber/wireplumber.conf.d"
    remove_link "$WP_DIR/50-common-priorities.conf"
    systemctl --user stop wireplumber 2>/dev/null
    rm -rf ~/.local/state/wireplumber/* 2>/dev/null
    systemctl --user start wireplumber 2>/dev/null
fi

# ── 8. CLEAN SDDM THEME ──────────────────────────────────────────────────────
if [[ "$MODULES" == *"Clean SDDM Theme"* ]] || [ "$FULL_PURGE" = true ]; then
    print_step ">> Removing SDDM theme..."
    sudo systemctl disable sddm.service 2>/dev/null
    sudo rm -f "/etc/sddm.conf.d/00-theme.conf" 2>/dev/null
    sudo rm -f "/usr/share/sddm/themes/sddm-astronaut-theme/Movies/dusk.jpg" 2>/dev/null
    sudo rm -f "/usr/share/sddm/themes/sddm-astronaut-theme/theme.conf.user" 2>/dev/null
    print_success "SDDM reverted."
fi

# ── 9. UNINSTALL PACKAGES ────────────────────────────────────────────────────
# Core rice components (removed by "Uninstall Core Rice"). Must mirror CORE_PACKAGES
# in 00-dependencies.sh: kitty (terminal), thunar (file manager), and
# ffmpegthumbnailer (previews) are CORE, so they live here, not in EXTRA_APPS.
REMOVABLE_CORE=(
    "hyprland" "xdg-desktop-portal-hyprland" "hypridle" "hyprlock"
    "waybar" "mako" "rofi" "kitty" "wl-clipboard" "cliphist" "wtype" "grim" "slurp" "satty"
    "swaybg" "python-pywal" "xorg-xrdb" "thunar" "ffmpegthumbnailer"
    "qt5-graphicaleffects" "qt5-quickcontrols2" "qt5-svg" "nss-mdns"
    "imv"
)

# Opt-in extras (removed by "Uninstall Extra Apps"). Must mirror OPTIONAL_PACKAGES
# in 00-dependencies.sh (media/hardware opt-ins, Thunar plugins, tray apps, Qt Wayland, themes/extras).
EXTRA_APPS=(
    "wf-recorder" "hyprpicker" "hyprsunset" "mpv" "mpvpaper"
    "thunar-archive-plugin" "thunar-volman" "tumbler" "gvfs" "file-roller"
    "network-manager-applet" "nm-connection-editor" "blueman" "pavucontrol"
    "orchis-theme" "nwg-look" "qt5-wayland" "qt6-wayland" "starship" "fastfetch" "nano"
    "flatpak" "papirus-icon-theme" "gruvbox-plus-icon-theme" "bibata-cursor-theme" "ttf-sharetech-mono-nerd"
)

if [[ "$MODULES" == *"Uninstall Core Rice"* ]] || [ "$FULL_PURGE" = true ]; then
    print_step ">> Removing Core Rice Components..."
    for pkg in "${REMOVABLE_CORE[@]}"; do
        if pacman -Qi "$pkg" &>/dev/null; then
            echo "  󰏖 Removing: $pkg"
            sudo pacman -Rns --noconfirm "$pkg" 2>/dev/null
        fi
    done
fi

if [[ "$MODULES" == *"Uninstall Extra Apps"* ]] || [ "$FULL_PURGE" = true ]; then
    print_step ">> Analyzing Extra Apps for removal..."
    TARGET_EXTRAS=("${EXTRA_APPS[@]}")
    if pacman -Qi "plasma-desktop" &>/dev/null; then
        print_warning "KDE Plasma detected. Protecting shared Qt/Wayland and file-manager packages."
        PROTECTED_EXTRAS=("qt5-wayland" "qt6-wayland" "gvfs" "file-roller")
        FILTERED_EXTRAS=()
        for pkg in "${TARGET_EXTRAS[@]}"; do
            [[ " ${PROTECTED_EXTRAS[*]} " == *" $pkg "* ]] || FILTERED_EXTRAS+=("$pkg")
        done
        TARGET_EXTRAS=("${FILTERED_EXTRAS[@]}")
    fi

    for pkg in "${TARGET_EXTRAS[@]}"; do
        if pacman -Qi "$pkg" &>/dev/null; then
            echo "  󰏖 Removing extra: $pkg"
            sudo pacman -Rns --noconfirm "$pkg" 2>/dev/null
        fi
    done
fi

# ── 10. SIGN-OFF & GUM PURGE ──────────────────────────────────────────────────
echo ""
gum style \
    --border rounded --border-foreground 214 --foreground 214 --bold \
    --padding "1 4" --margin "1 2" \
    "UNINSTALL COMPLETE" "Welcome to your clean slate." < /dev/null


if [[ "$MODULES" == *"Uninstall Gum Engine"* ]] || [ "$FULL_PURGE" = true ]; then
    echo ">> Final Sweep: Removing Gum Engine..."
    # This must be the very last command.
    sleep 1 && sudo pacman -Rns --noconfirm gum 2>/dev/null &
fi
