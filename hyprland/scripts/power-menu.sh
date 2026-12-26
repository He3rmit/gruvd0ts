#!/usr/bin/env bash
# ==============================================================================
# SCRIPT: power-menu.sh
# PURPOSE: Minimal Rofi session/power menu (replaces wlogout).
#          Uses core/rofi/themes/selector.rasi.
# ==============================================================================

set -u

THEME="$HOME/.config/rofi/themes/selector.rasi"
ROFI_ARGS=()
[[ -f "$THEME" ]] && ROFI_ARGS=(-theme "$THEME")

selection=$(printf '%s\n' \
    "󰍃  Logout" \
    "󰒲  Suspend" \
    "󰤄  Hibernate" \
    "󰜉  Reboot" \
    "󰐥  Shutdown" \
    | rofi -dmenu -i -p "󰐥 Power" "${ROFI_ARGS[@]}" \
        -theme-str 'window { width: 900px; } listview { columns: 5; lines: 1; }')

[[ -z "$selection" ]] && exit 0

case "$selection" in
    *Logout)    hyprctl dispatch 'hl.dsp.exit()' 2>/dev/null || hyprctl dispatch exit ;;
    *Suspend)   systemctl suspend ;;
    *Hibernate) systemctl hibernate ;;
    *Reboot)    systemctl reboot ;;
    *Shutdown)  systemctl poweroff ;;
esac
