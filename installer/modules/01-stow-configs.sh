#!/bin/bash
# ==============================================================================
# MODULE: 01-stow-configs.sh
# Purpose: Dynamically creates target directories, stows dotfiles safely,
#          and bootstraps first-run requirements (pywal, touchpad, shell.local).
# ==============================================================================

source "$INSTALLER_DIR/scripts/utils.sh"

# Source profile metadata if available
if [[ -f "$DOTFILES_DIR/hosts/$TARGET/profile.conf" ]]; then
    source "$DOTFILES_DIR/hosts/$TARGET/profile.conf"
fi

export KB_CONF="$HOME/.config/hypr/modules/keyboard.lua"

print_step "Stowing configurations..."

# 1. Link Home Files (No --adopt, safer)
print_step ">> Stowing Home Directory Files..."
if [ -f "$HOME/.zshrc" ] && [ ! -L "$HOME/.zshrc" ]; then
    print_warning "Real .zshrc detected. Backing up to .zshrc.bak..."
    mv "$HOME/.zshrc" "$HOME/.zshrc.bak"
fi
cd "$DOTFILES_DIR" || exit 1
stow -v -R --no-folding -t "$HOME" home || { print_error "Failed to stow home directory!"; exit 1; }

# 2. Dynamic Target Creation for Core
# This prevents GNU Stow from "folding" an entire directory if the target 
# doesn't exist, which causes conflicts later. We create every top-level 
# directory found in core/ inside ~/.config first.
print_step ">> Preparing ~/.config for Core Apps..."
find "$DOTFILES_DIR/core" -mindepth 1 -maxdepth 1 -type d -exec basename {} \; | while read -r dir; do
    mkdir -p "$HOME/.config/$dir"
done

# Resolve a symlink target even when it is dangling (relative Stow links whose
# repo target was deleted would make `readlink -f` return empty).
resolve_link_target() {
    local link="$1" raw
    raw=$(readlink "$link" 2>/dev/null || true)
    [[ -z "$raw" ]] && return 0
    if [[ "$raw" != /* ]]; then
        raw="$(dirname "$link")/$raw"
    fi
    realpath -m "$raw" 2>/dev/null || printf '%s' "$raw"
}

# PRE-STOW SWEEPER: Remove generated caches and explicit overrides that block GNU Stow
print_step ">> Sweeping pre-existing core conflicts..."
find "$HOME/.config" -type l 2>/dev/null | while read -r link; do
    target=$(resolve_link_target "$link")
    if [[ "$target" == "$DOTFILES_DIR/core"* || "$target" == "$DOTFILES_DIR/hosts"* ]]; then
        rm -f "$link"
    fi
done
rm -f "$HOME/.config/waybar/config.jsonc" "$HOME/.config/waybar/style.css"
# Remove legacy swaync/wlogout paths only when they point into this dotfiles repo.
for legacy in "$HOME/.config/swaync" "$HOME/.config/wlogout"; do
    if [[ -L "$legacy" ]]; then
        target=$(resolve_link_target "$legacy")
        [[ "$target" == "$DOTFILES_DIR"* ]] && rm -f "$legacy"
    elif [[ -d "$legacy" ]]; then
        find "$legacy" -type l 2>/dev/null | while read -r legacy_link; do
            target=$(resolve_link_target "$legacy_link")
            [[ "$target" == "$DOTFILES_DIR"* ]] && rm -f "$legacy_link"
        done
    fi
done
# Preserve active wallpaper state across installer sweeps
SAVED_WALL=""
[[ -f "$HOME/.config/wallpapers/.current_wallpaper" ]] && SAVED_WALL=$(cat "$HOME/.config/wallpapers/.current_wallpaper")
rm -rf "$HOME/.config/wallpapers"

print_step ">> Stowing Core Configs..."
stow -v -R --no-folding -t "$HOME/.config" core || { print_error "Failed to stow core directory!"; exit 1; }

# 3. Handle Host-Specific Config Overrides (Dynamic Engine)
print_step ">> Applying Global Intelligence with Host Overrides for $TARGET..."

# Dynamically link any XDG overrides found in the host vault
HOST_CONFIG_DIR="$DOTFILES_DIR/hosts/$TARGET/.config"
if [[ -d "$HOST_CONFIG_DIR" ]]; then
    print_step ">> Deploying dynamic XDG overrides from host vault..."
    find "$HOST_CONFIG_DIR" -type f | while read -r override_file; do
        rel_path="${override_file#$HOST_CONFIG_DIR/}"
        target_path="$HOME/.config/$rel_path"
        mkdir -p "$(dirname "$target_path")"
        safe_link "$override_file" "$target_path"
    done
fi

# 3.1 LEGACY HOST AUTO-BRIDGE
# Automatically compile legacy .conf files in the host vault to modern .lua
print_step ">> Auditing host vault for legacy configurations..."
for mod in hypr-host monitor nvidia user-keybinds user-windowrules user-visuals; do
    host_lua="$DOTFILES_DIR/hosts/$TARGET/${mod}.lua"
    host_conf="$DOTFILES_DIR/hosts/$TARGET/${mod}.conf"
    if [[ ! -f "$host_lua" && -f "$host_conf" ]]; then
        if ! command -v hyprlang2lua &>/dev/null; then
            print_step ">> hyprlang2lua not found. Attempting installation from AUR..."
            aur_install hyprlang2lua
        fi

        if command -v hyprlang2lua &>/dev/null; then
            print_step ">> Auto-bridging legacy ${mod}.conf -> ${mod}.lua for $TARGET..."
            hyprlang2lua "$host_conf" > "$host_lua" 2>/dev/null

            if [[ -s "$host_lua" ]]; then
                # Post-processing adjustments for Lua compatibility
                perl -pi -e 's|hl\.config\(\{\s*source\s*=\s*"~/\.config/hypr/(.*?)\.conf"\s*\}\)|require("\1")|g' "$host_lua"
                perl -pi -e 's|source\s*=\s*"~/\.config/hypr/(.*?)\.conf"|require("\1")|g' "$host_lua"
                perl -pi -e 's/^local\s+(mainMod|terminal|fileManager|menu|runner)\s*=\s*/\1 = /g' "$host_lua"
                perl -pi -e 's/\["tap-to-click"\]/tap_to_click/g' "$host_lua"
                perl -pi -e 's/active_border\s*=\s*(\w+)\s*\.\.\s*" "\s*\.\.\s*(\w+)\s*\.\.\s*"\s*(\d+)deg"/active_border = { colors = { \1, \2 }, angle = \3 }/g' "$host_lua"
                perl -pi -e 's/hl\.dsp\.exec_cmd\("\$(\w+)"\)/hl.dsp.exec_cmd(\1)/g' "$host_lua"
                mv "$host_conf" "${host_conf}.bak"
                print_success "Migrated ${mod}.conf to ${mod}.lua (backup saved as ${mod}.conf.bak)"
            else
                rm -f "$host_lua"
                print_warning "Conversion of ${mod}.conf produced empty output. Preserving original."
            fi
        else
            print_warning "hyprlang2lua unavailable. Cannot auto-convert ${mod}.conf."
        fi
    fi
done

# 4. Link Hyprland Environment
# PRE-STOW SWEEPER: Remove explicit overrides that block GNU Stow from deploying hyprland
print_step ">> Sweeping pre-existing hyprland conflicts..."
find "$HOME/.config/hypr" -type l 2>/dev/null | while read -r link; do
    target=$(readlink -f "$link" 2>/dev/null || true)
    if [[ "$target" == "$DOTFILES_DIR/hyprland"* || "$target" == "$DOTFILES_DIR/hosts"* ]]; then
        rm -f "$link"
    fi
done
rm -f "$HOME/.config/hypr/host.lua"
rm -f "$HOME/.config/hypr/hypridle.conf"
rm -f "$HOME/.config/hypr/hypridle-host.conf"
rm -f "$HOME/.config/hypr/hyprlock.conf"
rm -f "$HOME/.config/hypr/hyprlock-host.conf"
rm -f "$HOME/.config/hypr/xdph.conf"
rm -f "$HOME/.config/hypr/user-keybinds.lua"
rm -f "$HOME/.config/hypr/user-windowrules.lua"
rm -f "$HOME/.config/hypr/user-visuals.lua"
rm -f "$HOME/.config/hypr/hyprland.lua"

print_step ">> Stowing Hyprland Environment..."
stow -v -R --no-folding -t "$HOME/.config/hypr" hyprland || { print_error "Failed to stow hyprland directory!"; exit 1; }

# Atomically link hyprland.lua to defeat the race condition
print_step ">> Atomically linking Hyprland main config..."
ln -s "$DOTFILES_DIR/hyprland/hyprland.lua" "$HOME/.config/hypr/hyprland.lua.tmp"
mv -T "$HOME/.config/hypr/hyprland.lua.tmp" "$HOME/.config/hypr/hyprland.lua"

# 4.1 HYPRIDLE PROTOCOL (Host First, Default Fallback)
HOST_HYPRIDLE="$DOTFILES_DIR/hosts/$TARGET/hypridle.conf"
if [[ -f "$HOST_HYPRIDLE" ]]; then
    print_step ">> Linking Host-Specific Hypridle Configuration..."
    safe_link "$HOST_HYPRIDLE" "$HOME/.config/hypr/hypridle.conf"
else
    print_step ">> Linking Default Core Hypridle Configuration..."
    safe_link "$DOTFILES_DIR/hyprland/hypridle.conf" "$HOME/.config/hypr/hypridle.conf"
fi

# 4.2 HYPRLOCK PROTOCOL (Host First, Default Fallback)
HOST_HYPRLOCK="$DOTFILES_DIR/hosts/$TARGET/hyprlock.conf"
if [[ -f "$HOST_HYPRLOCK" ]]; then
    print_step ">> Linking Host-Specific Hyprlock Configuration..."
    safe_link "$HOST_HYPRLOCK" "$HOME/.config/hypr/hyprlock.conf"
else
    print_step ">> Linking Default Core Hyprlock Configuration..."
    safe_link "$DOTFILES_DIR/hyprland/hyprlock.conf" "$HOME/.config/hypr/hyprlock.conf"
fi

# 4.3 XDPH PROTOCOL (Host First, Default Fallback)
HOST_XDPH="$DOTFILES_DIR/hosts/$TARGET/xdph.conf"
if [[ -f "$HOST_XDPH" ]]; then
    print_step ">> Linking Host-Specific xdph.conf..."
    safe_link "$HOST_XDPH" "$HOME/.config/hypr/xdph.conf"
else
    print_step ">> Linking Default Core xdph.conf..."
    safe_link "$DOTFILES_DIR/hyprland/xdph.conf" "$HOME/.config/hypr/xdph.conf"
fi

# 4.4 HYPRSUNSET (opt-in): link host config only when the user provided one;
# never create/touch an empty file (autostart requires a non-empty conf).
HOST_HYPRSUNSET="$DOTFILES_DIR/hosts/$TARGET/hyprsunset.conf"
if [[ -f "$HOST_HYPRSUNSET" ]]; then
    print_step ">> Linking Host-Specific Hyprsunset Configuration..."
    safe_link "$HOST_HYPRSUNSET" "$HOME/.config/hypr/hyprsunset.conf"
fi

# Helper to link or touch required source files
link_or_touch() {
    local source_file="$1"
    local target_file="$2"
    if [[ -f "$source_file" ]]; then
        safe_link "$source_file" "$target_file"
    else
        touch "$target_file"
    fi
}

link_or_touch "$DOTFILES_DIR/hosts/$TARGET/hypr-host.lua" "$HOME/.config/hypr/host.lua"
link_or_touch "$DOTFILES_DIR/hosts/$TARGET/kitty-host.conf" "$HOME/.config/kitty/host.conf"
# 5. Waybar Deployment
print_step ">> Configuring Waybar..."
check_fonts

# Core bar is stowed from core/waybar (config.jsonc + style.css).
# Optional host overrides replace the whole file when present.
HOST_WAYBAR_CONFIG="$DOTFILES_DIR/hosts/$TARGET/waybar/config.jsonc"
if [[ -f "$HOST_WAYBAR_CONFIG" ]]; then
    print_step ">> Linking Custom Host Waybar Config..."
    safe_link "$HOST_WAYBAR_CONFIG" "$HOME/.config/waybar/config.jsonc"
fi
HOST_WAYBAR_STYLE="$DOTFILES_DIR/hosts/$TARGET/waybar/style.css"
if [[ -f "$HOST_WAYBAR_STYLE" ]]; then
    print_step ">> Linking Custom Host Waybar Style..."
    safe_link "$HOST_WAYBAR_STYLE" "$HOME/.config/waybar/style.css"
fi

# Fix script permissions
chmod +x "$DOTFILES_DIR/core/waybar/scripts/"* 2>/dev/null || true
chmod +x "$DOTFILES_DIR/hyprland/scripts/"* 2>/dev/null || true

# 6. FIRST-RUN BOOTSTRAP — Touchpad State File
# The template hypr-host.lua requires touchpad.lua, which doesn't exist
# until the toggle script creates it. Create a sane default.
if [[ "$HAS_TOUCHPAD" == "true" ]]; then
    TOUCHPAD_CONF="$HOME/.config/hypr/touchpad.lua"
    if [[ ! -f "$TOUCHPAD_CONF" ]]; then
        print_step ">> Creating default touchpad state file..."
        DETECTED_TP=$(hyprctl devices -j 2>/dev/null | jq -r '.mice[] | select(.name | test("touchpad"; "i")) | .name' | head -1)
        if [[ -z "$DETECTED_TP" ]]; then
            DETECTED_TP=$(hyprctl devices -j 2>/dev/null | jq -r '.mice[] | select(.name | test("synaptics|asif|elan|asue"; "i")) | .name' | head -1)
        fi
        [[ -z "$DETECTED_TP" ]] && DETECTED_TP="touchpad"
        cat > "$TOUCHPAD_CONF" << EOF
-- Auto-generated by installer — touchpad enabled by default
hl.device({
    name = "$DETECTED_TP",
    enabled = true
})
EOF
    fi
fi

print_step ">> Configuring Hardware Modules (Keyboard & Monitor)..."

# Ensure target modules directory exists for hardware links
mkdir -p "$HOME/.config/hypr/modules"

# --- 7.1 KEYBOARD CONFIG ---
cat > "$KB_CONF" << EOF
-- Auto-generated by installer based on profile.conf
hl.config({
    input = {
        kb_layout = "${KB_LAYOUT:-us}",
        kb_variant = "${KB_VARIANT:-}",
        kb_options = "${KB_OPTIONS:-}"
    }
})
EOF

# --- 7.2 MONITOR CONFIG (Vault Link) ---
MONITOR_VAULT="$DOTFILES_DIR/hosts/$TARGET/monitor.lua"
if [[ -f "$MONITOR_VAULT" ]]; then
    print_step ">> Linking Host-Specific Monitor Calibration..."
    # Keep monitor.lua aligned with profile.conf SCALE if defined
    if [[ -n "$SCALE" ]]; then
        sed -i -E "s/scale = \"[0-9.]+\"/scale = \"$SCALE\"/" "$MONITOR_VAULT" 2>/dev/null || true
    fi
    safe_link "$MONITOR_VAULT" "$HOME/.config/hypr/modules/monitor.lua"
else
    print_warning "No monitor calibration found in vault. Generating default fallback..."
    cat > "$HOME/.config/hypr/modules/monitor.lua" << EOF
-- FALLBACK MONITOR CONFIG
hl.monitor({
    output = "${MONITOR_NAME:-}",
    mode = "preferred",
    position = "auto",
    scale = "${SCALE:-1.0}"
})
EOF
fi

# --- 7.3 NVIDIA AUTO-DETECTION ---
if lspci | grep -i nvidia &>/dev/null; then
    print_step ">> NVIDIA GPU Detected. Commencing Hardware Alignment..."
    NVIDIA_VAULT="$DOTFILES_DIR/hosts/$TARGET/nvidia.lua"
    if [[ -f "$NVIDIA_VAULT" ]]; then
        safe_link "$NVIDIA_VAULT" "$HOME/.config/hypr/modules/nvidia.lua"
    else
        print_warning "NVIDIA hardware found but no nvidia.lua exists in your host vault!"
        # Create a blank fallback to prevent Hyprland source errors
        touch "$HOME/.config/hypr/modules/nvidia.lua"
    fi
else
    # Ensure the file exists to satisfy Hyprland's 'require' command if not NVIDIA
    touch "$HOME/.config/hypr/modules/nvidia.lua"
fi


# 8. FIRST-RUN BOOTSTRAP — Pywal Color Generation
# Rofi themes, Kitty, and Hyprland all import colors from ~/.cache/wal/
# which only exists after pywal runs at least once. Bootstrap it now.
DEFAULT_WALL="$DOTFILES_DIR/core/wallpapers/library/dusk.jpg"

if [[ ! -f "$HOME/.cache/wal/colors.lua" ]]; then
    print_step ">> Bootstrapping Pywal color scheme..."

    # First-timer friendly initial wallpaper selection (interactive only).
    # Non-TTY / automated runs silently keep the default wallpaper.
    SELECTED_WALL="$DEFAULT_WALL"
    if [[ -t 0 ]] && command -v gum >/dev/null 2>&1; then
        WALL_LIB="$DOTFILES_DIR/core/wallpapers/library"
        wall_names=()
        [[ -f "$DEFAULT_WALL" ]] && wall_names+=("$(basename "$DEFAULT_WALL")")
        while IFS= read -r wp; do
            [[ -n "$wp" ]] && wall_names+=("$wp")
        done < <(find "$WALL_LIB" -maxdepth 1 -type f \
            \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' \) \
            ! -name "$(basename "$DEFAULT_WALL")" -printf '%f\n' 2>/dev/null | sort)
        if (( ${#wall_names[@]} > 0 )); then
            chosen_wall=$(printf '%s\n' "${wall_names[@]}" | gum choose --header "Initial wallpaper (first = default)")
            if [[ -n "$chosen_wall" && -f "$WALL_LIB/$chosen_wall" ]]; then
                SELECTED_WALL="$WALL_LIB/$chosen_wall"
            fi
        fi
    fi

    if [[ -f "$SELECTED_WALL" ]]; then
        if command -v wal &>/dev/null; then
            wal -q -n -i "$SELECTED_WALL"
        else
            print_warning "pywal not found; using Gruvbox Dark fallback palette."
        fi

        # Save explicit wallpaper state using a universal path relative to HOME
        mkdir -p "$HOME/.config/wallpapers"
        echo "$HOME/.config/wallpapers/library/$(basename "$SELECTED_WALL")" > "$HOME/.config/wallpapers/.current_wallpaper"
    else
        print_warning "Default wallpaper not found. Using Gruvbox Dark fallback palette."
    fi

    # Contrast guard: raises low-contrast tokens and (re)generates all Pywal
    # consumers, bootstrapping Gruvbox Dark when pywal could not run.
    if [[ -f "$DOTFILES_DIR/core/wal/contrast-guard.py" ]]; then
        if ! guard_err=$(python3 "$DOTFILES_DIR/core/wal/contrast-guard.py" 2>&1); then
            print_warning "Pywal contrast guard failed: ${guard_err:-unknown error}"
        fi
    fi

    if [[ -f "$HOME/.cache/wal/colors.lua" ]]; then
        cp "$HOME/.cache/wal/colors.lua" "$HOME/.config/hypr/modules/colors.lua"
        print_success "Pywal color scheme ready."
    fi
else
    # Safeguard: Even if colors exist, ensure the state file exists for a fresh clone
    if [[ ! -f "$HOME/.config/wallpapers/.current_wallpaper" ]]; then
        mkdir -p "$HOME/.config/wallpapers"
        if [[ -n "$SAVED_WALL" && -f "$SAVED_WALL" ]]; then
            echo "$SAVED_WALL" > "$HOME/.config/wallpapers/.current_wallpaper"
        else
            echo "$HOME/.config/wallpapers/library/$(basename "$DEFAULT_WALL")" > "$HOME/.config/wallpapers/.current_wallpaper"
        fi
    fi
    print_success "Pywal cache already exists. Skipping bootstrap."
fi

# Ensure colors.lua is deployed to hypr modules if it exists in the Pywal cache
if [[ -f "$HOME/.cache/wal/colors.lua" ]]; then
    cp "$HOME/.cache/wal/colors.lua" "$HOME/.config/hypr/modules/colors.lua"
fi

# 8. USER VAULT — Link personal modules (Keybinds, Rules, Visuals)
print_step ">> Linking user overrides for $TARGET..."

link_or_touch "$DOTFILES_DIR/hosts/$TARGET/user-keybinds.lua" "$HOME/.config/hypr/user-keybinds.lua"
link_or_touch "$DOTFILES_DIR/hosts/$TARGET/user-windowrules.lua" "$HOME/.config/hypr/user-windowrules.lua"
link_or_touch "$DOTFILES_DIR/hosts/$TARGET/user-visuals.lua" "$HOME/.config/hypr/user-visuals.lua"


# 9. SHELL PERSONALIZATION — Link host shell.local
SHELL_LOCAL="$DOTFILES_DIR/hosts/$TARGET/shell.local"
if [[ -f "$SHELL_LOCAL" ]]; then
    print_step ">> Linking shell personalization for $TARGET..."
    safe_link "$SHELL_LOCAL" "$HOME/.zshrc.local"
fi

# 10. WIREPLUMBER AUDIO PROTOCOL — Cache Wipe for Priority Updates
# We clear the wireplumber cache so that the universal 50-common-priorities.conf is recognized.
print_step ">> Clearing Wireplumber cache to force priority updates..."
systemctl --user stop wireplumber 2>/dev/null || true
rm -rf ~/.local/state/wireplumber/* 2>/dev/null || true
systemctl --user start wireplumber 2>/dev/null || true

# 9. Live Interface Reload
if pgrep Hyprland > /dev/null; then
    print_step ">> Reloading Hyprland interface elements..."
    hyprctl reload &> /dev/null
    
    # Force Kill & Restart Waybar
    pkill waybar || true
    waybar -c "$HOME/.config/waybar/config.jsonc" -s "$HOME/.config/waybar/style.css" &> /dev/null & disown
    
    # Reload Mako
    if command -v makoctl &> /dev/null; then
        makoctl reload &> /dev/null || true
    fi
fi

print_success "Configs Stowed Successfully."
