#!/bin/bash
# ==============================================================================
# MODULE: 03-sddm-theme.sh
# Purpose: Deploys the Astronaut SDDM theme and configuring cinematic movies.
#          Hardened for Garuda Linux and Arch-based variety.
# ==============================================================================

source "$INSTALLER_DIR/scripts/utils.sh"

print_step "Installing SDDM theme..."

# --- 0. SDDM RUNTIME PACKAGES (only when this module is run) ---
SDDM_PACKAGES=(
    "sddm"
    "qt5-graphicaleffects"
    "qt5-quickcontrols2"
    "qt5-svg"
)
print_step ">> Ensuring SDDM runtime packages..."
for pkg in "${SDDM_PACKAGES[@]}"; do
    if ! pacman -Qi "$pkg" &>/dev/null && ! pacman -Qq "$pkg" &>/dev/null; then
        echo "Installing $pkg..."
        aur_install "$pkg"
    else
        echo "󰄬 $pkg is already installed."
    fi
done

# --- 1. THEME DETECTION ---
# Some users install 'sddm-astronaut-theme', others 'sddm-theme-astronaut'
POSSIBLE_THEMES=(
    "/usr/share/sddm/themes/sddm-astronaut-theme"
    "/usr/share/sddm/themes/sddm-theme-astronaut"
)

THEME_DIR=""
for dir in "${POSSIBLE_THEMES[@]}"; do
    if [ -d "$dir" ]; then
        THEME_DIR="$dir"
        break
    fi
done

if [ -z "$THEME_DIR" ]; then
    print_warning "Astronaut SDDM Theme not found in system directories. Attempting to install via AUR..."
    aur_install "sddm-astronaut-theme"
    
    # Re-check possible paths after installation
    for dir in "${POSSIBLE_THEMES[@]}"; do
        if [ -d "$dir" ]; then
            THEME_DIR="$dir"
            break
        fi
    done
    
    if [ -z "$THEME_DIR" ]; then
        print_error "Failed to install or locate Astronaut SDDM theme. Aborting."
        exit 1
    fi
fi

print_success "Theme located at: $THEME_DIR"

# --- 2. THE SWITCH (Priority Override) ---
# We use '00-theme.conf' to ensure it lexicographically overrides 
# 'garuda.conf' or 'default.conf' which usually start with higher numbers.
print_step ">> Linking sddm.conf override (High Priority)..."
sudo mkdir -p /etc/sddm.conf.d

# Find existing configs and warn if they might conflict
CONFLICTS=$(ls /etc/sddm.conf.d/ | grep -v "00-theme.conf")
if [ -n "$CONFLICTS" ]; then
    print_warning "Found existing SDDM configs: $CONFLICTS"
    print_warning "These may be overridden by our 00-theme.conf."
fi

# Link the theme override directly
sudo ln -sf "$DOTFILES_DIR/sddm/sddm.conf.d/00-theme.conf" "/etc/sddm.conf.d/00-theme.conf"

# --- 3. STARTER BACKGROUND (static Gruvbox image) ---
print_step ">> Deploying Gruvbox starter login background..."
sudo mkdir -p "$THEME_DIR/Movies"
LOCAL_BG="$DOTFILES_DIR/core/wallpapers/library/dusk.jpg"

if [ -f "$LOCAL_BG" ]; then
    sudo cp -u "$LOCAL_BG" "$THEME_DIR/Movies/dusk.jpg"
    print_success "Starter login background deployed."
else
    print_warning "Starter background not found; SDDM will use the theme default."
fi

# --- 3b. OPTIONAL INTERACTIVE BACKGROUND PICKER ---
# Only runs on a TTY with gum available. Non-interactive runs keep the existing
# host vault choice (if any) or fall back to the shipped dusk.jpg.
choose_sddm_background() {
    local host_dir="$DOTFILES_DIR/hosts/${TARGET:-}"
    local host_state="$host_dir/sddm-background"
    local choices=() paths=() f choice idx selected

    if [[ -f "$host_state" ]]; then
        choices+=("Keep current")
        paths+=("__KEEP__")
    fi
    while IFS= read -r f; do
        choices+=("$(basename "$f")  [starter]")
        paths+=("$f")
    done < <(find "$DOTFILES_DIR/core/wallpapers/library" -maxdepth 1 -type f \
        \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' \) 2>/dev/null | sort)
    if [[ -d "$HOME/Pictures/Wallpapers" ]]; then
        while IFS= read -r f; do
            choices+=("$(basename "$f")  [personal]")
            paths+=("$f")
        done < <(find "$HOME/Pictures/Wallpapers" -maxdepth 1 -type f \
            \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' \) 2>/dev/null | sort)
    fi
    if [[ ${#choices[@]} -eq 0 ]]; then
        print_warning "No SDDM background candidates found; using shipped default."
        return 0
    fi

    choice=$(printf '%s\n' "${choices[@]}" | gum choose --header "Select SDDM login background") || return 0
    [[ -z "$choice" ]] && return 0
    for idx in "${!choices[@]}"; do
        if [[ "${choices[$idx]}" == "$choice" ]]; then
            selected="${paths[$idx]}"
            if [[ "$selected" == "__KEEP__" ]]; then
                print_step ">> Keeping current SDDM background."
                return 0
            fi
            if [[ -n "${TARGET:-}" && -d "$host_dir" ]]; then
                # Pointer file consumed by the overlay step below.
                printf '%s\n' "$selected" > "$host_state"
                print_success "Saved SDDM background choice: $(basename "$selected")."
            else
                print_warning "TARGET host profile missing; background choice is not persisted."
            fi
            return 0
        fi
    done
}

if [[ -t 0 ]] && command -v gum >/dev/null 2>&1; then
    print_step ">> Choose SDDM login background..."
    choose_sddm_background
fi

# --- 4. THE HUD (Dual Deployment) ---
# We copy to BOTH potential locations to support all theme versions (v1.x and v2.x)
print_step ">> Applying Theme Override Preferences (Dual-Path)..."

# Target A: Root folder (Standard)
sudo cp "$DOTFILES_DIR/sddm/astronaut/theme.conf.user" "$THEME_DIR/theme.conf.user"

# Target B: Themes subfolder (Specific Astronaut structure)
if [ -d "$THEME_DIR/Themes" ]; then
    sudo cp "$DOTFILES_DIR/sddm/astronaut/theme.conf.user" "$THEME_DIR/Themes/astronaut.conf.user"
fi

# --- 4b. OVERLAY HOST-VAULT BACKGROUND ---
# The tracked template stays at its shipped default. A user's chosen background
# is stored privately in hosts/$TARGET/sddm-background and overlaid here so it
# survives redeploys without polluting the repository.
HOST_BG_STATE="$DOTFILES_DIR/hosts/${TARGET:-}/sddm-background"
if [ -f "$HOST_BG_STATE" ]; then
    HOST_BG_SRC=$(sed -n '1p' "$HOST_BG_STATE" | tr -d '\r')
    if [ -n "$HOST_BG_SRC" ] && [ -f "$HOST_BG_SRC" ]; then
        print_step ">> Restoring saved SDDM background from host vault..."
        HOST_BG_DEST="$THEME_DIR/Movies/$(basename "$HOST_BG_SRC")"
        sudo mkdir -p "$THEME_DIR/Movies"
        sudo cp -f "$HOST_BG_SRC" "$HOST_BG_DEST"
        for target in "$THEME_DIR/theme.conf.user" "$THEME_DIR/Themes/astronaut.conf.user"; do
            [ -f "$target" ] && sudo sed -i -E "s|^Background=.*|Background=\"$HOST_BG_DEST\"|" "$target"
        done
        print_success "Restored login background: $(basename "$HOST_BG_SRC")."
    else
        print_warning "Saved SDDM background in host vault is missing; using shipped default."
    fi
fi

# --- 5. Permissions ---
print_step ">> Securing file permissions for sddm user..."
sudo chown -R sddm:sddm "$THEME_DIR/Movies"
[ -f "$THEME_DIR/theme.conf.user" ] && sudo chown sddm:sddm "$THEME_DIR/theme.conf.user"
[ -f "$THEME_DIR/Themes/astronaut.conf.user" ] && sudo chown sddm:sddm "$THEME_DIR/Themes/astronaut.conf.user"

[ -f "$THEME_DIR/Movies/dusk.jpg" ] && sudo chmod 644 "$THEME_DIR/Movies/dusk.jpg"
[ -f "$THEME_DIR/theme.conf.user" ] && sudo chmod 644 "$THEME_DIR/theme.conf.user"
[ -f "$THEME_DIR/Themes/astronaut.conf.user" ] && sudo chmod 644 "$THEME_DIR/Themes/astronaut.conf.user"

print_success "SDDM Astronaut Configuration Deployed."
