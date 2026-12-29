#!/bin/bash
# -----------------------------------------------------
# gruvd0ts Screenshot & Annotation Engine
# Prioritizes Satty, falls back to Swappy, or directly copies
# -----------------------------------------------------

# 1. Capture area with slurp (safely abort if cancelled with Esc)
GEOM=$(slurp)
[ -z "$GEOM" ] && exit 0

# 2.5. If the focused window is fullscreen, drop it so the annotator can
# surface above it and receive immediate keyboard focus.
if command -v jq >/dev/null 2>&1; then
    if [ "$(hyprctl activewindow -j 2>/dev/null | jq -r '.fullscreen // 0')" != "0" ]; then
        hyprctl dispatch fullscreen 0 >/dev/null 2>&1
        sleep 0.05
    fi
fi

# 3. Take screenshot and open annotator
if command -v satty >/dev/null 2>&1; then
    grim -g "$GEOM" - | satty --filename - --early-exit
elif command -v swappy >/dev/null 2>&1; then
    grim -g "$GEOM" - | swappy -f -
else
    grim -g "$GEOM" - | wl-copy --type image/png
    notify-send -u normal -a "Screenshot" -i "camera-photo" "Screenshot Captured" "Saved directly to clipboard." 2>/dev/null &
fi