#!/usr/bin/env bash
# ==============================================================================
# SCRIPT: action-menu.sh
# PURPOSE: Single on-demand Rofi action menu (selector.rasi), replacing the
#          legacy control-center buttons.
#          Covers: Gamemode, Display Projection, Recorder, Presentation Mode,
#          Mic Mute, Night Light, Wi-Fi Hotspot, Network (nmtui),
#          Bluetooth (bluetoothctl), Notifications (makoctl).
# SUBCOMMANDS: notifications | presentation-mode | presentation-mode-status
#              | hotspot-status
# ==============================================================================

set -u

THEME="$HOME/.config/rofi/themes/selector.rasi"
ROFI_ARGS=()
[[ -f "$THEME" ]] && ROFI_ARGS=(-theme "$THEME")

# Session-local manual Presentation Mode state (read by media-idle-inhibit.sh).
PRESENTATION_STATE_FILE="${PRESENTATION_STATE_FILE:-${XDG_RUNTIME_DIR:-/tmp}/hypr-presentation-mode.${UID:-0}.state}"
SUNSET_STATE_FILE="/tmp/hypr-sunset.active"

rofi_pick() {
    local prompt="$1"; shift
    rofi -dmenu -i "${ROFI_ARGS[@]}" -p "$prompt" "$@"
}

notify() {
    local title="$1" message="$2" app="${3:-Actions}" urgency="${4:-low}"
    notify-send -a "$app" -u "$urgency" "$title" "$message" >/dev/null 2>&1 || true
}

# ─── STATE HELPERS ───────────────────────────────────────────────────────────

gamemode_state() {
    if ~/.config/hypr/scripts/gamemode.sh --check 2>/dev/null | grep -q '^true$'; then
        echo "ON"
    else
        echo "OFF"
    fi
}

presentation_state() {
    [[ -f "$PRESENTATION_STATE_FILE" ]] && echo "ON" || echo "OFF"
}

mic_state() {
    if ~/.config/hypr/scripts/mic.sh status 2>/dev/null | grep -q '^true$'; then
        echo "ON"
    else
        echo "OFF"
    fi
}

volume_state() {
    if ~/.config/hypr/scripts/volume.sh mute-status 2>/dev/null | grep -q '^true$'; then
        echo "ON"
    else
        echo "OFF"
    fi
}

sunset_state() {
    local pid
    pid=$(pgrep -u "$UID" -x hyprsunset 2>/dev/null | head -n1)
    if [[ -f "$SUNSET_STATE_FILE" ]] || { [[ -n "$pid" ]] && tr "\0" " " < "/proc/$pid/cmdline" 2>/dev/null | grep -q -- "-t"; }; then
        echo "ON"
    else
        echo "OFF"
    fi
}

has_wifi_device() {
    nmcli -t -f TYPE device status 2>/dev/null | grep -qx "wifi"
}

# Prints the active AP-mode connection name (empty when hotspot is off).
hotspot_connection() {
    local name
    while IFS= read -r name; do
        [[ -z "$name" ]] && continue
        if [[ "$(nmcli -g 802-11-wireless.mode connection show "$name" 2>/dev/null)" == "ap" ]]; then
            printf '%s\n' "$name"
            return 0
        fi
    done < <(nmcli -t -f NAME connection show --active 2>/dev/null)
    return 0
}

hotspot_status() {
    if ! has_wifi_device; then
        echo "false"
        return 0
    fi
    [[ -n "$(hotspot_connection)" ]] && echo "true" || echo "false"
}

# ─── ACTIONS ─────────────────────────────────────────────────────────────────

presentation_toggle() {
    if [[ -f "$PRESENTATION_STATE_FILE" ]]; then
        rm -f "$PRESENTATION_STATE_FILE"
        notify "Presentation Mode" "Disabled — idle restored" "Presentation Mode"
    else
        mkdir -p "$(dirname "$PRESENTATION_STATE_FILE")" && : > "$PRESENTATION_STATE_FILE"
        notify "Presentation Mode" "Enabled — idle inhibited" "Presentation Mode"
    fi
}

hotspot_toggle() {
    if ! has_wifi_device; then
        notify "Wi-Fi Hotspot" "No Wi-Fi device found" "Hotspot"
        return
    fi
    local active
    active="$(hotspot_connection)"
    if [[ -n "$active" ]]; then
        nmcli connection down "$active" >/dev/null 2>&1 || true
        notify "Wi-Fi Hotspot" "Disabled" "Hotspot"
        return
    fi
    nmcli device wifi hotspot >/dev/null 2>&1 || true
    active="$(hotspot_connection)"
    if [[ -z "$active" ]]; then
        notify "Wi-Fi Hotspot" "Failed to start hotspot" "Hotspot" "critical"
        return
    fi
    local ssid psk
    ssid="$(nmcli -g 802-11-wireless.ssid connection show "$active" 2>/dev/null)"
    [[ -z "$ssid" ]] && ssid="$active"
    psk="$(nmcli -s -g 802-11-wireless-security.psk connection show "$active" 2>/dev/null)"
    if [[ -n "$psk" ]]; then
        notify "Wi-Fi Hotspot" "Enabled — SSID: $ssid · Password: $psk" "Hotspot"
    else
        notify "Wi-Fi Hotspot" "Enabled — SSID: $ssid" "Hotspot"
    fi
}

sunset_args() {
    local conf="$HOME/.config/hypr/hyprsunset.conf"
    local args="-t 4500" temp gamma pct
    if [[ -f "$conf" ]]; then
        temp=$(sed -n 's/^[[:space:]]*temperature[[:space:]]*=[[:space:]]*\([0-9]*\).*/\1/p' "$conf" 2>/dev/null | tail -n1)
        gamma=$(sed -n 's/^[[:space:]]*gamma[[:space:]]*=[[:space:]]*\([0-9.]*\).*/\1/p' "$conf" 2>/dev/null | tail -n1)
        [[ -n "$temp" ]] && args="-t $temp"
        if [[ -n "$gamma" ]]; then
            # hyprsunset CLI gamma is a percentage; accept 0-1 or 0-100 in conf.
            pct=$(awk -v g="$gamma" 'BEGIN { if (g + 0 <= 1.0) printf "%d", g * 100; else printf "%d", g }')
            [[ -n "$pct" ]] && args="$args -g $pct"
        fi
    fi
    printf '%s' "$args"
}

sunset_toggle() {
    if ! command -v hyprsunset >/dev/null 2>&1; then
        notify "Night Light" "hyprsunset is not installed" "Night Light"
        return
    fi
    local was_on args
    was_on="$(sunset_state)"
    args="$(sunset_args)"
    pkill -x hyprsunset 2>/dev/null || true
    while pgrep -u "$UID" -x hyprsunset >/dev/null 2>&1; do sleep 0.05; done
    if [[ "$was_on" == "ON" ]]; then
        hyprctl dispatch 'hl.dsp.exec_cmd("hyprsunset")' >/dev/null 2>&1 || true
        rm -f "$SUNSET_STATE_FILE"
        notify "Night Light" "Disabled (Schedule Restored)" "Night Light"
    else
        hyprctl dispatch "hl.dsp.exec_cmd(\"hyprsunset $args\")" >/dev/null 2>&1 || true
        touch "$SUNSET_STATE_FILE"
        notify "Night Light" "Engaged" "Night Light"
    fi
}

notification_menu() {
    local dnd_state choice history modes history_json
    if ! command -v makoctl >/dev/null 2>&1; then
        notify "Notifications" "makoctl is not installed" "Notifications"
        return 0
    fi
    if ! modes=$(makoctl mode 2>/dev/null); then
        notify "Notifications" "mako is not running" "Notifications"
        return 0
    fi
    if printf '%s\n' "$modes" | grep -qw "dnd"; then
        dnd_state="ON"
    else
        dnd_state="OFF"
    fi
    choice=$(printf '%s\n' \
        "󰂚  Toggle DND (${dnd_state})" \
        "󰃉  Restore Last" \
        "󰅖  Dismiss All" \
        "󰋼  History" \
        | rofi_pick "󰂚 Notifications")
    [[ -z "$choice" ]] && return 0
    case "$choice" in
        *"Toggle DND"*) makoctl mode -t dnd ;;
        *"Restore Last"*) makoctl restore ;;
        *"Dismiss All"*) makoctl dismiss -a ;;
        *"History"*)
            if ! history_json=$(makoctl history -j 2>/dev/null); then
                notify "Notifications" "mako is not running" "Notifications"
                return 0
            fi
            history=$(printf '%s' "$history_json" \
                | jq -r '.[]? | (.app_name // "") as $app
                    | (.summary // "") as $sum
                    | (.body // "") as $body
                    | (if $app != "" and $app != "notify-send" and $app != $sum then "\($app): " else "" end)
                      + $sum
                      + (if $body != "" then " — " + $body else "" end)' 2>/dev/null)
            if [[ -z "$history" ]]; then
                notify "Notifications" "History is empty" "Notifications"
                return 0
            fi
            choice=$(printf '%s\n' "$history" | rofi -dmenu -i "${ROFI_ARGS[@]}" -p "󰂚 History")
            if [[ -n "$choice" ]]; then
                printf '%s' "$choice" | wl-copy
            fi
            ;;
    esac
}

show_menu() {
    local hs items=() choice
    hs=$(hotspot_status)
    [[ "$hs" == "true" ]] && hs="ON" || hs="OFF"

    items+=("󰊗  Gamemode ( $(gamemode_state) )")
    items+=("󰍺  Display Projection")
    if command -v wf-recorder >/dev/null 2>&1; then
        items+=("󰑋  Record Screen")
    fi
    items+=("󰐨  Presentation Mode ( $(presentation_state) )")
    items+=("󰍬  Mute Microphone ( $(mic_state) )")
    items+=("󰕾  Mute Volume ( $(volume_state) )")
    if command -v hyprsunset >/dev/null 2>&1; then
        items+=("󰖔  Night Light ( $(sunset_state) )")
    fi
    items+=("󰀃  Wi-Fi Hotspot ( $hs )")
    items+=("󰖩  Network (nmtui)")
    items+=("󰂯  Bluetooth (bluetoothctl)")
    items+=("󰂚  Notifications")
    items+=("󰌾  Lock")

    choice=$(printf '%s\n' "${items[@]}" | rofi_pick "󰒓 Actions" \
        -theme-str 'window { width: 860px; } listview { columns: 3; lines: 4; }')
    [[ -z "$choice" ]] && exit 0

    case "$choice" in
        *Gamemode*)           (~/.config/hypr/scripts/gamemode.sh --toggle >/dev/null 2>&1 &) ;;
        *"Display Projection"*) ~/.config/hypr/scripts/mirror-hotplug.sh ;;
        *"Record Screen"*)    ~/.config/hypr/scripts/recorder.sh ;;
        *"Presentation Mode"*) presentation_toggle ;;
        *"Mute Microphone"*)  (~/.config/hypr/scripts/mic.sh toggle >/dev/null 2>&1 &) ;;
        *"Mute Volume"*)      (~/.config/hypr/scripts/volume.sh toggle >/dev/null 2>&1 &) ;;
        *"Night Light"*)      sunset_toggle ;;
        *"Wi-Fi Hotspot"*)    hotspot_toggle ;;
        *"Network"*)          (kitty --class gruvd0ts-tui -e nmtui >/dev/null 2>&1 &) ;;
        *"Bluetooth"*)        (kitty --class gruvd0ts-tui -e bluetoothctl >/dev/null 2>&1 &) ;;
        *"Notifications"*)    notification_menu ;;
        *Lock)                hyprlock ;;
    esac
}

# ─── CLI ─────────────────────────────────────────────────────────────────────

case "${1:-}" in
    notifications)            notification_menu ;;
    presentation-mode)        presentation_toggle ;;
    presentation-mode-status) [[ -f "$PRESENTATION_STATE_FILE" ]] && echo "true" || echo "false" ;;
    hotspot-status)           hotspot_status ;;
    *)                        show_menu ;;
esac
