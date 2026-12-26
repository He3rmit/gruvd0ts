#!/usr/bin/env bash

# ==============================================================================
# SCRIPT: gamemode.sh
# PURPOSE: Performance Optimizer Toggle for Hyprland
#          Temporarily strips compositor animations, blur, shadows, rounding,
#          and pauses hypridle to dedicate maximum GPU/CPU cycles to games.
# ==============================================================================

STATE_FILE="/tmp/hypr-gamemode.active"
PROFILE_FILE="/tmp/hypr-gamemode.profile"
VISUAL_SNAPSHOT="/tmp/hypr-gamemode.visuals"

notify_game() {
    local title="$1"
    local msg="$2"
    local urgency="${3:-low}"
    local icon="${4:-input-gaming}"
    # Delay the toast so it can't race the toggle command / notification daemon
    # still being handled (same crash/restart class as the mute/night-light
    # toasts). Detached subshell, so the caller never blocks.
    ( sleep 0.25; exec notify-send -a "Game Mode" -u "$urgency" -i "$icon" -h string:x-canonical-private-synchronous:sys-gamemode "$title" "$msg" ) >/dev/null 2>&1 &
}

get_option_value() {
    local name="$1"
    local out val
    out=$(hyprctl getoption "$name" 2>/dev/null) || return 1
    val=$(printf '%s\n' "$out" | sed -nE 's/^[[:space:]]*(int|float|bool|str):[[:space:]]*(.*)$/\2/p' | head -n1)
    if [[ -z "$val" ]]; then
        val=$(printf '%s\n' "$out" | tail -n1 | sed -E 's/^[[:space:]]+//; s/^[A-Za-z_]+:[[:space:]]*//')
    fi
    [[ -n "$val" ]] || return 1
    printf '%s\n' "$val"
}

normalize_bool() {
    case "$1" in
        1|true|True|TRUE)    printf 'true\n' ;;
        0|false|False|FALSE) printf 'false\n' ;;
        *)                   printf '%s\n' "$1" ;;
    esac
}

# Snapshot the live visual options before game mode mutates them, so disabling
# can restore the exact previous values (including gaps/rounding/opacity, which
# modules/visuals.lua does not set).
snapshot_visuals() {
    rm -f "$VISUAL_SNAPSHOT"
    local a_enabled b_enabled s_enabled rounding active_op inactive_op gaps_in gaps_out border_size
    a_enabled=$(get_option_value "animations:enabled") || return 0
    b_enabled=$(get_option_value "decoration:blur:enabled") || return 0
    s_enabled=$(get_option_value "decoration:shadow:enabled") || return 0
    rounding=$(get_option_value "decoration:rounding") || return 0
    active_op=$(get_option_value "decoration:active_opacity") || return 0
    inactive_op=$(get_option_value "decoration:inactive_opacity") || return 0
    gaps_in=$(get_option_value "general:gaps_in") || return 0
    gaps_out=$(get_option_value "general:gaps_out") || return 0
    border_size=$(get_option_value "general:border_size") || return 0

    {
        printf 'animations_enabled=%s\n' "$(normalize_bool "$a_enabled")"
        printf 'blur_enabled=%s\n' "$(normalize_bool "$b_enabled")"
        printf 'shadow_enabled=%s\n' "$(normalize_bool "$s_enabled")"
        printf 'rounding=%s\n' "$rounding"
        printf 'active_opacity=%s\n' "$active_op"
        printf 'inactive_opacity=%s\n' "$inactive_op"
        printf 'gaps_in=%s\n' "$gaps_in"
        printf 'gaps_out=%s\n' "$gaps_out"
        printf 'border_size=%s\n' "$border_size"
    } > "$VISUAL_SNAPSHOT"
}

restore_visuals_snapshot() {
    [[ -f "$VISUAL_SNAPSHOT" ]] || return 0
    local a_enabled="" b_enabled="" s_enabled="" rounding="" active_op="" inactive_op="" gaps_in="" gaps_out="" border_size=""
    local key val
    while IFS='=' read -r key val; do
        case "$key" in
            animations_enabled) a_enabled="$val" ;;
            blur_enabled)       b_enabled="$val" ;;
            shadow_enabled)     s_enabled="$val" ;;
            rounding)           rounding="$val" ;;
            active_opacity)     active_op="$val" ;;
            inactive_opacity)   inactive_op="$val" ;;
            gaps_in)            gaps_in="$val" ;;
            gaps_out)           gaps_out="$val" ;;
            border_size)        border_size="$val" ;;
        esac
    done < "$VISUAL_SNAPSHOT"
    rm -f "$VISUAL_SNAPSHOT"

    # Only apply if every captured value is a safe boolean/number literal.
    local v
    for v in "$a_enabled" "$b_enabled" "$s_enabled" "$rounding" "$active_op" "$inactive_op" "$gaps_in" "$gaps_out" "$border_size"; do
        [[ "$v" =~ ^(true|false|-?[0-9]+([.][0-9]+)?)$ ]] || return 0
    done

    hyprctl eval "hl.config({
        animations = { enabled = $a_enabled },
        decoration = {
            blur = { enabled = $b_enabled },
            shadow = { enabled = $s_enabled },
            rounding = $rounding,
            active_opacity = $active_op,
            inactive_opacity = $inactive_op,
        },
        general = {
            gaps_in = $gaps_in,
            gaps_out = $gaps_out,
            border_size = $border_size,
        }
    })" >/dev/null 2>&1
}

is_active() {
    # Check live compositor state first to prevent desync across reloads
    local opt
    opt=$(hyprctl getoption animations:enabled 2>/dev/null)
    if [[ -n "$opt" ]]; then
        [[ "$opt" == *"false"* || "$opt" == *"int: 0"* ]]
        return $?
    fi
    [[ -f "$STATE_FILE" ]]
}

enable_gamemode() {
    # Capture the current visual values BEFORE mutating them.
    snapshot_visuals

    # 1. Native Lua Parser (Hyprland v0.50+ / bilingual runtime)
    hyprctl eval "hl.config({
        animations = { enabled = false },
        decoration = {
            blur = { enabled = false },
            shadow = { enabled = false },
            rounding = 0,
            active_opacity = 1.0,
            inactive_opacity = 1.0,
        },
        general = {
            gaps_in = 0,
            gaps_out = 0,
            border_size = 1,
        }
    })" >/dev/null 2>&1

    # Terminate hypridle so gamepad/controller sessions don't get screens timed out
    # (avoid SIGSTOP which buffers Wayland idle timeout events and triggers hyprlock on resume)
    killall -q hypridle 2>/dev/null || true

    # Switch CPU power profile to performance (if available)
    if command -v powerprofilesctl >/dev/null 2>&1; then
        powerprofilesctl get > "$PROFILE_FILE" 2>/dev/null
        powerprofilesctl set performance 2>/dev/null || true
    fi

    touch "$STATE_FILE"
    pkill -RTMIN+8 waybar 2>/dev/null || true

    notify_game "Game Mode Engaged 󱐋" "Maximum CPU performance, zero animations, and idle sleep disabled." "low" "input-gaming"
}

disable_gamemode() {
    # 1. Re-run visuals and host overrides live (clear BOTH caches so user-visuals
    #    overrides like blur/tearing are re-applied, not served from module cache).
    hyprctl eval "package.loaded['modules.visuals'] = nil; package.loaded['user-visuals'] = nil; require('modules.visuals'); pcall(require, 'user-visuals')" >/dev/null 2>&1

    # 2. Restore exact pre-gamemode gaps/rounding/opacity/border/toggles.
    restore_visuals_snapshot

    # 3. Cleanly restart hypridle with fresh timers (prevents stale idle lock events)
    if ! pgrep -x hypridle >/dev/null 2>&1; then
        (nohup hypridle </dev/null >/dev/null 2>&1 &)
    fi

    # 4. Restore previous power profile (with fallback to balanced)
    if command -v powerprofilesctl >/dev/null 2>&1; then
        local prev_profile="balanced"
        if [[ -f "$PROFILE_FILE" ]]; then
            local saved_profile
            saved_profile=$(< "$PROFILE_FILE")
            [[ -n "$saved_profile" ]] && prev_profile="$saved_profile"
            rm -f "$PROFILE_FILE"
        fi
        powerprofilesctl set "$prev_profile" 2>/dev/null || true
    fi

    rm -f "$STATE_FILE"
    pkill -RTMIN+8 waybar 2>/dev/null || true

    notify_game "Game Mode Disengaged 󱕅" "Desktop visuals, power profile, and idle timers restored." "low" "preferences-desktop-theme"
}

# --- CLI DISPATCH ---
case "$1" in
    --status)
        if is_active; then
            echo '{"text":"󰊖 GAME","class":"active","tooltip":"Game Mode: ACTIVE (Performance Boosted)\nClick to restore desktop visuals"}'
        else
            echo '{"text":"","class":"inactive","tooltip":"Game Mode: Inactive"}'
        fi
        exit 0
        ;;
    --check|--is-active)
        if is_active; then
            echo true
        else
            echo false
        fi
        exit 0
        ;;
    --enable|-e)
        enable_gamemode
        ;;
    --disable|-d)
        disable_gamemode
        ;;
    --toggle|-t|"")
        if is_active; then
            disable_gamemode
        else
            enable_gamemode
        fi
        ;;
    *)
        echo "Usage: $0 [--toggle|--enable|--disable|--status]"
        exit 1
        ;;
esac
