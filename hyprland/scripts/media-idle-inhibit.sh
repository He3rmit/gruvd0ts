#!/usr/bin/env bash
# ==============================================================================
# SCRIPT: media-idle-inhibit.sh
# PURPOSE: Presentation mode. While any MPRIS player reports "Playing", hold a
#          logind idle inhibitor so hypridle does not dim / lock / suspend.
#
#          TASK-008 "Option 1": a player-driven inhibitor client. This script
#          owns ONLY MPRIS-derived idle inhibitors. It never starts, stops,
#          kills, or probes the hypridle process — gamemode.sh remains the sole
#          owner of hypridle's lifecycle.
#
# MODES:
#   (default)   Poll loop. Reconcile MPRIS state every MEDIA_IDLE_POLL_INTERVAL.
#   --status    Print "playing" or "idle" once and exit (diagnostic; no holder).
#   --once      Reconcile once, release, and exit (diagnostic; no leak).
# ==============================================================================

set -u

PLAYERCTL_BIN="${MEDIA_IDLE_PLAYERCTL:-playerctl}"
INHIBIT_BIN="${MEDIA_IDLE_INHIBIT_BIN:-systemd-inhibit}"
POLL_INTERVAL="${MEDIA_IDLE_POLL_INTERVAL:-5}"
HOLDER_TTL="${MEDIA_IDLE_HOLDER_TTL:-45}"
RENEW_INTERVAL="${MEDIA_IDLE_RENEW_INTERVAL:-15}"
# 0 = run forever. >0 = reconcile N times then exit (deterministic test seam).
MAX_ITERATIONS="${MEDIA_IDLE_MAX_ITERATIONS:-0}"
# Per-user kernel lock; kept out of the repo and ~/.config.
LOCK_FILE="${MEDIA_IDLE_LOCK_FILE:-${XDG_RUNTIME_DIR:-/tmp}/hypr-media-idle-inhibit.${UID:-0}.lock}"
# Manual Presentation Mode state, set by the action-menu toggle. The
# watcher remains the sole inhibitor owner; it only reads this flag.
PRESENTATION_STATE_FILE="${PRESENTATION_STATE_FILE:-${XDG_RUNTIME_DIR:-/tmp}/hypr-presentation-mode.${UID:-0}.state}"

MODE="loop"
case "${1:-}" in
    --status)  MODE="status" ;;
    --once)    MODE="once" ;;
    --help|-h)
        echo "Usage: $0 [--status|--once]"
        exit 0
        ;;
    "")        ;;
    *)
        echo "Unknown option: $1" >&2
        exit 2
        ;;
esac

HOLDER_PID=""
HOLDER_START=0
SPAWNED_PID=""
ITER=0

# True (0) if at least one player status is exactly "Playing".
# No players, an empty snapshot, or a playerctl failure all mean "not playing".
any_playing() {
    command -v "$PLAYERCTL_BIN" >/dev/null 2>&1 || return 1
    local out
    out="$("$PLAYERCTL_BIN" -a status 2>/dev/null)" || return 1
    [ -n "$out" ] || return 1
    local line
    while IFS= read -r line; do
        [ "$line" = "Playing" ] && return 0
    done <<< "$out"
    return 1
}

# Manual Presentation Mode override (session-local file created by the toggle).
manual_presentation_enabled() {
    [ -f "$PRESENTATION_STATE_FILE" ]
}

# The inhibitor is required whenever manual mode is on OR any player is Playing.
inhibit_requested() {
    manual_presentation_enabled || any_playing
}

holder_alive() {
    [ -n "$HOLDER_PID" ] && kill -0 "$HOLDER_PID" 2>/dev/null
}

# Hold an exclusive, non-blocking flock for the process lifetime. The kernel
# releases it when this process exits or is killed. Returns 1 if another
# instance already holds it; returns 0 if acquired (or flock is unavailable).
acquire_lock() {
    command -v flock >/dev/null 2>&1 || return 0
    exec 9>"$LOCK_FILE" 2>/dev/null || return 0
    if flock -n 9 2>/dev/null; then
        return 0
    fi
    exec 9>&-
    return 1
}

spawn_holder() {
    "$INHIBIT_BIN" --what=idle --mode=block \
        --who="Hyprland Media Inhibitor" --why="MPRIS media is playing" \
        sleep "$HOLDER_TTL" >/dev/null 2>&1 9>&- &
    SPAWNED_PID=$!
}

acquire_holder() {
    spawn_holder
    sleep 0.1 9>&-
    if kill -0 "$SPAWNED_PID" 2>/dev/null; then
        HOLDER_PID="$SPAWNED_PID"
        HOLDER_START=$SECONDS
        return 0
    fi
    HOLDER_PID=""
    return 1
}

release_holder() {
    if [ -n "$HOLDER_PID" ]; then
        kill "$HOLDER_PID" 2>/dev/null || true
        wait "$HOLDER_PID" 2>/dev/null || true
    fi
    HOLDER_PID=""
    HOLDER_START=0
}

reconcile() {
    if inhibit_requested; then
        if ! holder_alive; then
            acquire_holder || true
        elif [ $(( SECONDS - HOLDER_START )) -ge "$RENEW_INTERVAL" ]; then
            # Renew: start the replacement before killing the old holder so the
            # inhibitor never drops mid-playback. A hard kill during this window
            # leaves at most two short-lived holders, both bounded by HOLDER_TTL.
            local old="$HOLDER_PID"
            spawn_holder
            sleep 0.1 9>&-
            if kill -0 "$SPAWNED_PID" 2>/dev/null; then
                HOLDER_PID="$SPAWNED_PID"
                HOLDER_START=$SECONDS
                kill "$old" 2>/dev/null || true
                wait "$old" 2>/dev/null || true
            fi
        fi
    else
        release_holder
    fi
}

# --- single-instance lock (kernel-held; auto-released on exit or hard kill) ---
# A duplicate invocation exits cleanly without touching the active watcher.
if [ "$MODE" != "status" ]; then
    acquire_lock || exit 0
fi

cleanup() { release_holder; }
trap cleanup EXIT
trap 'cleanup; exit 0' TERM INT HUP

case "$MODE" in
    status)
        if any_playing; then echo playing; else echo idle; fi
        exit 0
        ;;
    once)
        reconcile
        exit 0
        ;;
esac

while :; do
    reconcile
    ITER=$(( ITER + 1 ))
    if [ "$MAX_ITERATIONS" -gt 0 ] && [ "$ITER" -ge "$MAX_ITERATIONS" ]; then
        break
    fi
    sleep "$POLL_INTERVAL" 9>&- &
    wait $! 2>/dev/null || true
done
