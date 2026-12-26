#!/bin/bash
# ==============================================================================
# MODULE: 00-dependencies.sh
# Purpose: Installs core system dependencies early on. This checklist ensures
#          a "Pure Hyprland" install has everything it needs (like polkit)
#          even if run on a base Arch Linux install without KDE Plasma.
# ==============================================================================

source "$INSTALLER_DIR/scripts/utils.sh"

print_step "Validating Core Dependencies for Pure Hyprland..."

# Core packages needed regardless of base environment
CORE_PACKAGES=(
    # --- CORE INSTALLER DEPS ---
    "stow"
    "less" # for yay diff build
    "unzip"
    "wget"
    "curl"
    "xdg-utils"

    # --- HYPRLAND SYSTEM DEPS ---
    # xdg-desktop-portal is pulled by -hyprland/-gtk; gtk3 by waybar/portal-gtk;
    # pipewire by pipewire-pulse. Installed transitively, not explicit.
    "hyprland"
    "xdg-desktop-portal-hyprland"
    "xdg-desktop-portal-gtk"  # Essential for file pickers & settings

    # --- GUI COMPONENTS ---
    "waybar"
    "mako"
    "rofi"
    "kitty"
    "thunar"                  # File manager (Rofi action menu / direct use)
    "ffmpegthumbnailer"       # Rofi video thumbnails
    "libnotify"
    "imagemagick"             # Required by cliphist-rofi for image previews
    "imv"                     # Required by cliphist-rofi for floating image previews
    "wtype"                   # Required by cliphist-rofi for active-window paste

    # --- HYPRLAND DAEMONS & SYSTEM UTILS ---
    "hypridle"
    "hyprlock"
    "wl-clipboard"
    "cliphist"
    "xorg-xhost"
    "xdg-user-dirs"
    "jq"

    # --- THEMING ENGINE ---
    "python-pywal"            # Global Theming Engine (Extracts wallpaper colors)
    "xorg-xrdb"               # Required by Pywal (even on Wayland)

    # --- SHELL ---
    "zsh"
    "zsh-autosuggestions"
    "zsh-syntax-highlighting"
    "zsh-history-substring-search"

    # --- SCREENSHOT, RECORDING & WALLPAPER ---
    "grim"
    "slurp"
    "satty"
    "swaybg"

    # --- HARDWARE CONTROL ---
    "upower"
    "brightnessctl"
    "power-profiles-daemon"
    "playerctl"
    "networkmanager"
    "nss-mdns"                # .local mDNS resolution (kept: not transitive)

    # --- AUDIO & BLUETOOTH ---
    # wireplumber + bluez are NOT pulled transitively (pipewire-pulse only pulls
    # the pipewire-session-manager virtual; bluez-utils does not depend on bluez).
    "pipewire-pulse"          # pulls pipewire
    "wireplumber"             # provides pipewire-session-manager
    "bluez"                   # Bluetooth daemon (keep: not pulled by bluez-utils)
    "bluez-utils"             # Bluetooth CLI (bluetoothctl)
    "alsa-utils"

    # --- THEME & FONTS ---
    "ttf-jetbrains-mono-nerd"
    "ttf-nerd-fonts-symbols"  # Keep: NOT pulled by the -nerd fonts (Depends: None)
    "noto-fonts-emoji"
)

# Fallback packages only needed if we are NOT running alongside KDE Plasma
STANDALONE_PACKAGES=(
    "hyprpolkitagent"        # Native Hyprland polkit agent for sudo prompts in GUI apps
    "gnome-keyring"          # Required for managing secrets/passwords
)

# Opt-in desktop apps, tray apps, Qt Wayland and theming extras.
# These are covered by Rofi hubs / action menu, or are preference-level; skipped by default.
OPTIONAL_PACKAGES=(
    # Media & hardware opt-ins (scripts guard with command -v)
    "wf-recorder"             # Screen recording (recorder.sh)
    "hyprpicker"              # Color picker
    "hyprsunset"              # Night Light / blue-light filter
    "mpv"                     # Video wallpaper playback (pulls ffmpeg)
    "mpvpaper"                # Live .mp4 wallpapers (pulls mpv)
    # Thunar extras
    "thunar-archive-plugin"
    "thunar-volman"
    "tumbler"                 # Thunar thumbnails
    "gvfs"                    # File manager trash & mount support
    "file-roller"             # Archives (zip/unzip from GUI)
    # Redundant GUI/tray apps (Rofi hubs / action menu cover these)
    "network-manager-applet"
    "nm-connection-editor"
    "blueman"
    "pavucontrol"
    # Theming & extras
    "orchis-theme"
    "nwg-look"
    "qt5-wayland"
    "qt6-wayland"
    "starship"
    "fastfetch"
    "nano"
    # Optional theming/desktop extras (flatpak kept out of CORE)
    "flatpak"
    "papirus-icon-theme"
    "gruvbox-plus-icon-theme"     # AUR stable release (Gruvbox-Plus-Dark; not -git)
    "bibata-cursor-theme"         # AUR — Material cursor theme
    "ttf-sharetech-mono-nerd"     # Optional display font
)

# Function to check and install
install_pkg() {
    local pkg=$1
    if ! pacman -Qi "$pkg" &> /dev/null && ! pacman -Qq "$pkg" &> /dev/null; then
        echo "Installing $pkg..."
        aur_install "$pkg"
    else
        echo "󰄬 $pkg is already installed."
    fi
}

print_step "Installing Core Packages..."
for pkg in "${CORE_PACKAGES[@]}"; do
    install_pkg "$pkg"
done

# --- OPTIONAL DESKTOP APPS (opt-in) ---
print_step "Optional Desktop Apps & Theming Extras"
# Non-interactive override for automation/CI: DOTFILES_INSTALL_OPTIONAL=yes|no.
# Unset => ask via gum (TTY only; a non-TTY defaults to skip for safety).
_optional_choice="skip"
case "${DOTFILES_INSTALL_OPTIONAL:-ask}" in
    yes|true|1) _optional_choice="install" ;;
    no|false|0) _optional_choice="skip" ;;
    *)
        if command -v gum >/dev/null 2>&1 && [ -t 0 ] && gum confirm "Install optional desktop apps & theming extras (Thunar plugins, tray apps, Qt Wayland, themes)?"; then
            _optional_choice="install"
        fi
        ;;
esac
if [ "$_optional_choice" = "install" ]; then
    for pkg in "${OPTIONAL_PACKAGES[@]}"; do
        install_pkg "$pkg"
    done
    print_success "Optional desktop apps installed."
else
    print_warning "Skipped optional desktop apps (lean core install)."
fi

# --- GPU HARDWARE TRINITY (Acceleration Essentials) ---
HAS_MULTILIB=false
if pacman -Sl multilib &>/dev/null; then
    HAS_MULTILIB=true
fi

if lspci | grep -qi "nvidia"; then
    print_warning "NVIDIA GPU detected. Enhancing with hardware acceleration..."
    install_pkg "nvidia-utils"
    install_pkg "libva-nvidia-driver"
    install_pkg "nvidia-settings"
    print_success "NVIDIA Essentials deployed."
fi
if lspci | grep -qi "intel"; then
    print_warning "Intel GPU detected. Enhancing with low-latency acceleration..."
    [[ "$HAS_MULTILIB" == true ]] && install_pkg "lib32-vulkan-intel"
    install_pkg "vulkan-intel"
    install_pkg "intel-media-driver"
    print_success "Intel Essentials deployed."
fi
if lspci | grep -qi "amd" || lspci | grep -qi "ati"; then
    print_warning "AMD GPU detected. Enhancing with Vulkan & VA-API..."
    [[ "$HAS_MULTILIB" == true ]] && install_pkg "lib32-vulkan-radeon"
    install_pkg "vulkan-radeon"
    install_pkg "libva-mesa-driver"
    print_success "AMD Essentials deployed."
fi

# Smart Detection: Are we running alongside Plasma?
if pacman -Qi "plasma-desktop" &> /dev/null; then
    print_success "KDE Plasma detected. Skipping redundant daemons (Polkit, Keyring)."
else
    print_warning "Naked Arch install detected. Installing standalone daemons..."
    for pkg in "${STANDALONE_PACKAGES[@]}"; do
        install_pkg "$pkg"
    done
fi

# Rebuild font cache after installing all font packages
print_step ">> Rebuilding font cache..."
fc-cache -fv > /dev/null 2>&1

# Apply GTK defaults. Icons are opt-in (Gruvbox-Plus-Dark preferred, then
# Papirus); Orchis-Dark is opt-in too, so only select themes that are installed
# (never point GTK at a missing theme).
print_step ">> Applying GTK theme & icon defaults..."
if [ -d /usr/share/themes/Orchis-Dark ] || pacman -Qq orchis-theme >/dev/null 2>&1; then
    gsettings set org.gnome.desktop.interface gtk-theme 'Orchis-Dark' 2>/dev/null || true
    [ -f "$HOME/.config/gtk-3.0/settings.ini" ] && sed -i 's/^gtk-theme-name=.*/gtk-theme-name=Orchis-Dark/' "$HOME/.config/gtk-3.0/settings.ini"
    [ -f "$HOME/.config/gtk-4.0/settings.ini" ] && sed -i 's/^gtk-theme-name=.*/gtk-theme-name=Orchis-Dark/' "$HOME/.config/gtk-4.0/settings.ini"
    gtk_theme_banner="Orchis-Dark"
else
    gtk_theme_banner="system default (Orchis-Dark not installed)"
fi
gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark' 2>/dev/null || true
if [ -d /usr/share/icons/Gruvbox-Plus-Dark ] || pacman -Qq gruvbox-plus-icon-theme >/dev/null 2>&1; then
    gtk_icon_name="Gruvbox-Plus-Dark"
elif [ -d /usr/share/icons/Papirus ] || pacman -Qq papirus-icon-theme >/dev/null 2>&1; then
    gtk_icon_name="Papirus"
else
    gtk_icon_name=""
fi
if [ -n "$gtk_icon_name" ]; then
    gsettings set org.gnome.desktop.interface icon-theme "$gtk_icon_name" 2>/dev/null || true
    [ -f "$HOME/.config/gtk-3.0/settings.ini" ] && sed -i "s/^gtk-icon-theme-name=.*/gtk-icon-theme-name=$gtk_icon_name/" "$HOME/.config/gtk-3.0/settings.ini"
    [ -f "$HOME/.config/gtk-4.0/settings.ini" ] && sed -i "s/^gtk-icon-theme-name=.*/gtk-icon-theme-name=$gtk_icon_name/" "$HOME/.config/gtk-4.0/settings.ini"
    gtk_icon_banner="$gtk_icon_name"
else
    gtk_icon_banner="system default (Gruvbox-Plus-Dark / Papirus not installed)"
fi
print_success "GTK theme: $gtk_theme_banner; icon theme: $gtk_icon_banner."

# Flatpak apps inherit the host GTK config for consistent theming (best-effort).
if command -v flatpak >/dev/null 2>&1; then
    flatpak override --user --filesystem=xdg-config/gtk-3.0:ro --filesystem=xdg-config/gtk-4.0:ro 2>/dev/null || true
    print_success "Flatpak GTK theme sync configured."
fi

print_success "Dependencies nominal. System is ready for deployment."
