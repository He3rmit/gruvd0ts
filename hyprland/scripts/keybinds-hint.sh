#!/bin/bash
# ==============================================================================
# SCRIPT: keybinds-hint.sh [THIN CLIENT]
# PURPOSE: A refined, searchable Keybinds Cheat Sheet for all HUD keybinds.
#          Parses bindings from lib-bind-engine.sh and handles display.
#          Read-only navigation guide (no action execution).
# ==============================================================================

# Source the bind engine
# Use absolute paths for reliability within Hyprland env
LIB_PATH="$HOME/.config/hypr/scripts/lib-bind-engine.sh"

if [[ -f "$LIB_PATH" ]]; then
    source "$LIB_PATH"
else
    # Fallback if bind engine is missing
    notify-send "Keybinds Error" "Bind Engine Library Not Found" -u critical
    exit 1
fi

# Define Search Paths
GLOBAL_BINDS="$HOME/.config/hypr/modules/keybinds.lua"
HOST_BINDS="$HOME/.config/hypr/host.lua"
USER_BINDS="$HOME/.config/hypr/user-keybinds.lua"

# Generate cheat-sheet data (category, key, hint) — read-only navigation guide
raw_list=$(
    parse_bind_file "$GLOBAL_BINDS"
    parse_bind_file "$HOST_BINDS"
    parse_bind_file "$USER_BINDS"
    print_bind_list
)

# Render the read-only cheat sheet and hand it directly to Rofi.
echo "$raw_list" | awk -F '\t' '
function short(cat) {
    if (cat == "UI SWITCHERS & THEMING") return "THEMING"
    if (cat == "CAPTURE & MEDIA TOOLS")  return "CAPTURE"
    if (cat == "SPECIAL WORKSPACES")    return "SPECIAL"
    if (cat == "SYSTEM CONTROLS")       return "SYS CTRL"
    if (cat == "MOUSE & WINDOW")        return "MOUSE"
    if (cat == "WINDOW STATE")          return "WINDOW"
    if (cat == "SYSTEM HUBS")           return "SYS HUBS"
    if (cat == "USER WORKFLOW")         return "USER"
    return cat
}
BEGIN {c_max=10; k_max=16; count=0} {
    cat = short($1)
    c[count] = cat; k[count] = $2; d[count] = $3
    if (length(cat) > c_max) c_max = length(cat)
    if (length($2) > k_max) k_max = length($2)
    count++
} END {
    for (i = 0; i < count; i++) {
        printf "%-*s %-*s 󰁔  %s\n", (c_max + 2), "[" c[i] "]", k_max, k[i], d[i]
    }
}' | rofi -dmenu -i -p "Keybinds" \
    -theme-str 'window {width: 1000px; height: 600px;}
                listview {columns: 1; lines: 15; spacing: 2px; scrollbar: true;}
                element {padding: 4px 10px;}
                element-text {font: "JetBrainsMono Nerd Font 11";}'
