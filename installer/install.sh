#!/bin/bash
# ==============================================================================
# GRUVD0TS — DEPLOYMENT TERMINAL
# ==============================================================================

cd "$(dirname "$0")" || exit 1
INSTALLER_DIR=$(pwd)
DOTFILES_DIR=$(dirname "$INSTALLER_DIR")
export INSTALLER_DIR DOTFILES_DIR

source "$INSTALLER_DIR/scripts/utils.sh"

# ── 0. INTERACTIVE-ONLY GUARD ──────────────────────────────────────────────────
# The full installer is a guided TUI. For automated / non-interactive runs, invoke
# the module scripts directly (installer/modules/*.sh), which are TTY-safe. Fail fast
# instead of hanging on a gum prompt when stdin is not a terminal.
if [[ ! -t 0 ]]; then
    print_error "installer/install.sh is interactive-only. Run it from a terminal,"
    print_error "or run installer/modules/*.sh directly for automated deployments."
    exit 1
fi

# ── 0. ENSURE GUM ──────────────────────────────────────────────────────────────
if ! command -v gum &> /dev/null; then
    echo "Installing 'gum' for Deployment UI..."
    aur_install gum
fi

# ── 0c. HYPRLAND VERSION GUARD ────────────────────────────────────────────────
check_hyprland_version() {
    local ver ver_core
    if ! command -v pacman >/dev/null 2>&1; then
        print_warning "pacman unavailable; skipping Hyprland >= 0.57 version check."
        return 0
    fi
    ver=$(pacman -Q hyprland 2>/dev/null | awk '{print $2}')
    if [[ -z "$ver" ]]; then
        print_warning "Hyprland not detected; >= 0.57 is required for the native Lua config."
        return 0
    fi
    ver_core="${ver%%-*}"
    if printf '%s\n%s\n' "0.57.0" "$ver_core" | sort -V -C; then
        print_success "Hyprland $ver_core detected (>= 0.57)."
    else
        print_warning "Hyprland $ver_core detected; >= 0.57 is required for the native Lua config. Continuing anyway."
    fi
}

check_hyprland_version

clear

# ── 1. SPLASH SCREEN ───────────────────────────────────────────────────────────
gum style \
    --border double \
    --border-foreground 214 \
    --foreground 214 \
    --bold \
    --margin "1 4" \
    --padding "1 8" \
    "GRUVD0TS"

gum style \
    --foreground 244 \
    --align center \
    --margin "0 4" \
    "GRUVD0TS  //  DEPLOYMENT TERMINAL  //  v1.0.0"

echo ""

# ── 2. AUTHORIZATION ───────────────────────────────────────────────────────────
gum style --foreground 214 --bold "[ AUTHORIZATION ]"
keep_sudo_alive || exit 1

# ── 3. HOST PROFILE SELECTION ──────────────────────────────────────────────────
echo ""
gum style --foreground 51 --bold "Select Deployment Profile:"

# Build profile list dynamically from hosts/ (exclude _template)
PROFILES=()
for dir in "$DOTFILES_DIR"/hosts/*/; do
    name=$(basename "$dir")
    [[ "$name" == "_template" ]] && continue
    # Read profile.conf for description if it exists
    if [[ -f "$dir/profile.conf" ]]; then
        source "$dir/profile.conf"
        PROFILES+=("$name  ($HOST_TYPE)")
    else
        PROFILES+=("$name")
    fi
done
PROFILES+=("+ Create New Profile")

SELECTION=$(printf '%s\n' "${PROFILES[@]}" | gum choose)

if [[ "$SELECTION" == "+ Create New Profile" ]]; then
    echo ""
    gum style --foreground 214 --bold "[ NEW PROFILE SETUP ]"
    
    PROFILE_NAME=$(gum input --placeholder "Enter a name for this profile (e.g., thinkpad-garuda)")

    if [[ -z "$PROFILE_NAME" ]]; then
        print_error "Profile name cannot be empty."
        exit 1
    fi

    # --- Hardware Capability Detection (unified template) ---
    HAS_BATTERY=false
    HAS_BACKLIGHT=false
    HAS_TOUCHPAD=false

    if compgen -G "/sys/class/power_supply/BAT*" >/dev/null 2>&1; then
        HAS_BATTERY=true
    fi
    if compgen -G "/sys/class/backlight/*" >/dev/null 2>&1; then
        HAS_BACKLIGHT=true
    fi
    if command -v hyprctl >/dev/null 2>&1 && \
       hyprctl devices -j 2>/dev/null | jq -e '.mice[]? | select(.name | test("touchpad|synaptics|elan|asif|asue"; "i"))' >/dev/null 2>&1; then
        HAS_TOUCHPAD=true
    elif compgen -G "/sys/class/input/*/name" >/dev/null 2>&1 && \
         grep -qiE 'touchpad|synaptics|elan' /sys/class/input/*/name 2>/dev/null; then
        HAS_TOUCHPAD=true
    fi

    if [[ "$HAS_BATTERY" == "true" ]]; then
        HOST_TYPE="laptop"
    else
        HOST_TYPE="desktop"
    fi

    print_step ">> Detected hardware: $HOST_TYPE (battery=$HAS_BATTERY backlight=$HAS_BACKLIGHT touchpad=$HAS_TOUCHPAD)"

    # Keyboard Layout Selection
    print_step ">> Configuring Input Methods..."
    KB_LAYOUT=$(gum input --placeholder "Enter Keyboard Layout (e.g. us, or us,de)" --value "us")
    KB_VARIANT=$(gum input --placeholder "Enter Keyboard Variant (optional, e.g. mac, dvorak)")
    KB_OPTIONS=$(gum input --placeholder "Enter Keyboard Options (e.g. grp:alt_shift_toggle,caps:escape)" --value "")
    
    NEW_DIR="$DOTFILES_DIR/hosts/$PROFILE_NAME"
    if [[ -d "$NEW_DIR" ]]; then
        print_error "Profile '$PROFILE_NAME' already exists."
        exit 1
    fi
    
    cp -r "$DOTFILES_DIR/hosts/_template/default" "$NEW_DIR"
    
    # Rename .example files recursively (including waybar, etc.)
    find "$NEW_DIR" -name "*.example" -exec bash -c 'mv "$1" "${1%.example}"' _ {} \;
    
    # Update the profile.conf with keyboard settings
    sed -i "s/^HOST_TYPE=.*/HOST_TYPE=\"$HOST_TYPE\"/" "$NEW_DIR/profile.conf"
    sed -i "s/^HAS_BATTERY=.*/HAS_BATTERY=$HAS_BATTERY/" "$NEW_DIR/profile.conf"
    sed -i "s/^HAS_BACKLIGHT=.*/HAS_BACKLIGHT=$HAS_BACKLIGHT/" "$NEW_DIR/profile.conf"
    sed -i "s/^HAS_TOUCHPAD=.*/HAS_TOUCHPAD=$HAS_TOUCHPAD/" "$NEW_DIR/profile.conf"
    sed -i "s/KB_LAYOUT=.*/KB_LAYOUT=\"$KB_LAYOUT\"/" "$NEW_DIR/profile.conf"
    sed -i "s/KB_VARIANT=.*/KB_VARIANT=\"$KB_VARIANT\"/" "$NEW_DIR/profile.conf"
    sed -i "s/KB_OPTIONS=.*/KB_OPTIONS=\"$KB_OPTIONS\"/" "$NEW_DIR/profile.conf"
    
    # --- Monitor & Scaling Wizard ---
    echo ""
    gum style --foreground 214 --bold "Display Calibration:"
    
    # Try to detect monitor name
    DETECTED_MONITOR=$(hyprctl monitors -j | jq -r '.[0].name' 2>/dev/null || echo "auto")
    MONITOR_NAME=$(gum input --placeholder "Monitor Name (e.g. eDP-1, DP-1 or auto)" --value "$DETECTED_MONITOR")
    
    # Scaling factor
    echo "Select Scaling Factor (1.0 = Default, 1.25+ = High DPI):"
    SCALE=$(gum choose "1.0" "1.25" "1.5" "2.0")
    
    sed -i "s/MONITOR_NAME=.*/MONITOR_NAME=\"$MONITOR_NAME\"/" "$NEW_DIR/profile.conf"
    sed -i "s/SCALE=.*/SCALE=\"$SCALE\"/" "$NEW_DIR/profile.conf"

    # Synchronize choices directly into monitor.lua
    if [[ -f "$NEW_DIR/monitor.lua" ]]; then
        [[ -n "$MONITOR_NAME" && "$MONITOR_NAME" != "auto" ]] && sed -i -E "s/output = \"[^\"]*\"/output = \"$MONITOR_NAME\"/" "$NEW_DIR/monitor.lua"
        sed -i -E "s/scale = \"[^\"]*\"/scale = \"$SCALE\"/" "$NEW_DIR/monitor.lua"
    fi
    
    print_success "Display Profile configured: $MONITOR_NAME at ${SCALE}x scaling."

    print_success "Profile '$PROFILE_NAME' created from the unified template ($HOST_TYPE)."
    gum style --foreground 214 "You can customize files in: hosts/$PROFILE_NAME/"
    TARGET="$PROFILE_NAME"
else
    # Extract just the profile name (strip the description)
    TARGET=$(echo "$SELECTION" | awk '{print $1}')
fi

export TARGET

if [[ -z "$TARGET" ]]; then
    print_error "Host selection failed or was empty. Aborting."
    exit 1
fi

if [ ! -d "$DOTFILES_DIR/hosts/$TARGET" ]; then
    print_error "Host configuration for '$TARGET' not found."
    exit 1
fi

if [[ -f "$DOTFILES_DIR/hosts/$TARGET/profile.conf" ]]; then
    source "$DOTFILES_DIR/hosts/$TARGET/profile.conf"
    export HOST_TYPE HAS_BATTERY HAS_BACKLIGHT HAS_TOUCHPAD KB_LAYOUT KB_VARIANT KB_OPTIONS MONITOR_NAME SCALE
fi

print_success "Target locked: $TARGET ($HOST_TYPE)"

# ── 4. MODULE SELECTION ────────────────────────────────────────────────────────
echo ""
gum style --foreground 51 --bold "Select Modules to Deploy:"
gum style --foreground 244 \
    "  00-dependencies   — Install all system and AUR packages" \
    "  01-stow-configs   — Symlink dotfiles into ~/.config" \
    "  02-system-identity— Configure Shell (ZSH) and Core Services" \
    "  03-sddm-theme     — Install the Astronaut SDDM login theme"
echo ""
gum style --foreground 244 "(TAB or x to toggle selection, ENTER to confirm)"
echo ""

MODULES=$(gum choose --no-limit --show-help --selected="*" \
    "00-dependencies" \
    "01-stow-configs" \
    "02-system-identity" \
    "03-sddm-theme")

if [ -z "$MODULES" ]; then
    print_warning "No modules selected. Aborting."
    exit 0
fi

# ── 5. CONFIRMATION ────────────────────────────────────────────────────────────
echo ""
gum style --foreground 51 --bold "Deployment Manifest:"
echo "$MODULES" | while read -r m; do
    gum style --foreground 46 "  󰄬 $m"
done
echo ""

if ! gum confirm "Initiate deployment to [$TARGET]?"; then
    print_warning "Deployment aborted."
    exit 0
fi


# ── 6. EXECUTION ───────────────────────────────────────────────────────────────
echo ""
IFS=$'\n' read -rd '' -a SELECTED_MODULES <<< "$MODULES"

for module in "${SELECTED_MODULES[@]}"; do
    module_script="$INSTALLER_DIR/modules/${module}.sh"

    if [ -f "$module_script" ]; then
        echo ""
        print_step ">> Deploying $module..."
        # Run the module directly (no 'gum spin'). gum spin swallows the module's
        # stdout/stderr, which hid the true failure cause behind a generic message.
        bash "$module_script"
        module_status=$?

        if [ "$module_status" -ne 0 ]; then
            print_error "Module '$module' failed (exit $module_status). Aborting."
            print_warning "Review the module output above for the exact failing step."
            exit 1
        fi
        print_success "$module deployed."
    else
        print_error "Module script not found: $module_script"
    fi
done

# ── 7. SIGN-OFF ────────────────────────────────────────────────────────────────
echo ""
gum style \
    --border rounded \
    --border-foreground 46 \
    --foreground 46 \
    --bold \
    --padding "1 4" \
    --margin "1 2" \
    "DEPLOYMENT COMPLETE" \
    "Welcome back." < /dev/null

