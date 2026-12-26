#!/bin/bash

# Get current profile
current=$(powerprofilesctl get)

# Cycle Logic: Performance -> Balanced -> Power Saver -> Performance
case "$current" in
    "performance")
        next="balanced"
        icon=""  # Battery Balanced Icon
        msg="SYSTEM BALANCED"
        ;;
    "balanced")
        next="power-saver"
        icon=""  # Battery Low/Saver Icon
        msg="ENERGY SAVER ENGAGED"
        ;;
    "power-saver")
        next="performance"
        icon=""  # Lightning/Performance Icon
        msg="MAX PERFORMANCE ENGAGED"
        ;;
    *)
        next="balanced"
        icon=""
        msg="SYSTEM BALANCED"
        ;;
esac

# Apply the new profile
powerprofilesctl set "$next"

# Send HUD Notification (asynchronous & tagged replacement)
notify-send -u low -i "$icon" -h string:x-canonical-private-synchronous:sys-power "Power Profile" "$msg" 2>/dev/null &

# Sync live wallpaper power state (pause on battery, resume on AC)
~/.config/hypr/scripts/wallpaper-selector.sh --power-sync 2>/dev/null &