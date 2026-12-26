#!/usr/bin/env bash
# ──────────────────────────────────────────────────────────────────────────────
# wallpaper-power-watcher.sh — Event-driven live wallpaper power optimizer
# ──────────────────────────────────────────────────────────────────────────────
# Listens to kernel power_supply uevents via udevadm (zero polling overhead)
# and pauses/resumes mpvpaper live wallpapers seamlessly via IPC.
# ──────────────────────────────────────────────────────────────────────────────

# Live wallpapers are an opt-in feature: exit quietly when mpvpaper is absent.
if ! command -v mpvpaper >/dev/null 2>&1; then
    exit 0
fi

# Settle delay on boot
sleep 3

SELECTOR_SCRIPT="$HOME/.config/hypr/scripts/wallpaper-selector.sh"
if [[ ! -x "$SELECTOR_SCRIPT" ]]; then
    # Fallback to script in same directory if running in repo context
    DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
    SELECTOR_SCRIPT="$DIR/wallpaper-selector.sh"
fi

# Initial synchronization on startup
"$SELECTOR_SCRIPT" --power-sync

# Event-driven watcher: blocks with 0% CPU on netlink socket until kernel emits power event
if command -v udevadm >/dev/null 2>&1; then
    udevadm monitor --subsystem-match=power_supply -u | while read -r line; do
        if [[ "$line" == *"change"* || "$line" == *"online"* ]]; then
            # Small settling buffer for AC state to settle in sysfs
            sleep 0.2
            "$SELECTOR_SCRIPT" --power-sync --notify
        fi
    done
fi
