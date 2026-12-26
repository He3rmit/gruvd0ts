#!/usr/bin/env bash
# ==============================================================================
# MIRROR-HOTPLUG REGRESSION TESTS
# Verifies mirror-hotplug.sh dispatches the correct hl.monitor(...) expressions
# for each projection mode, using a stubbed hyprctl with simulated monitors.
# Hardware-free: does not touch the real session (notify-send/pkill stubbed,
# FAKE_HOME isolates the wallpaper reload; /tmp cycle-state is saved/restored).
# ==============================================================================
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$REPO_ROOT/hyprland/scripts/mirror-hotplug.sh"

if ! command -v jq >/dev/null 2>&1; then
    echo "󰀦 jq not installed. Skipping mirror-hotplug tests."
    exit 0
fi

WORK="$(mktemp -d)"
BIN="$WORK/bin"; mkdir -p "$BIN"
LOG="$WORK/hypr.log"; : > "$LOG"
MON_JSON="$WORK/monitors.json"
STATE="/tmp/hypr-display-state"
SAVED_STATE=""
[[ -f "$STATE" ]] && SAVED_STATE="$(cat "$STATE")"

cleanup() {
    if [[ -n "$SAVED_STATE" ]]; then
        printf '%s\n' "$SAVED_STATE" > "$STATE"
    else
        rm -f "$STATE"
    fi
    rm -rf "$WORK"
}
trap cleanup EXIT

# --- Stubs (must never signal the real Waybar or notify the live session) ---
cat > "$BIN/hyprctl" <<'EOF'
#!/usr/bin/env bash
echo "hyprctl $*" >> "$HYPR_LOG"
if [[ "$1" == "monitors" ]]; then cat "$HYPR_MON_JSON"; exit 0; fi
exit 0
EOF
chmod +x "$BIN/hyprctl"
printf '#!/usr/bin/env bash\nexit 0\n' > "$BIN/notify-send"; chmod +x "$BIN/notify-send"
printf '#!/usr/bin/env bash\nexit 0\n' > "$BIN/pkill";       chmod +x "$BIN/pkill"

FAKE_HOME="$WORK/home"; mkdir -p "$FAKE_HOME"

fail() { echo "󰅙 $1"; exit 1; }

run_mode() {
    : > "$LOG"
    HOME="$FAKE_HOME" HYPR_LOG="$LOG" HYPR_MON_JSON="$MON_JSON" \
        PATH="$BIN:$PATH" bash "$SCRIPT" "$1" >/dev/null 2>&1
    cat "$LOG"
}

assert_has() { grep -qF "$1" "$LOG" || fail "expected command not dispatched: $1"; }

echo "▶ Testing mirror-hotplug dispatch logic..."

# --- Two displays: eDP-1 (laptop) + DP-1 (external) ---
cat > "$MON_JSON" <<'JSON'
[{"name":"eDP-1","scale":1.25},{"name":"DP-1","scale":1.0}]
JSON

run_mode --duplicate >/dev/null
assert_has 'hl.monitor({ output = "eDP-1", mode = "preferred", position = "auto", scale = 1.25, mirror = "", disabled = false })'
assert_has 'hl.monitor({ output = "DP-1", mode = "preferred", position = "auto", scale = 1.25, mirror = "eDP-1", disabled = false })'
echo "  󰄬 duplicate mirrors the external onto the laptop."

run_mode --extend >/dev/null
assert_has 'hl.monitor({ output = "DP-1", mode = "preferred", position = "auto-right", scale = 1.0, mirror = "", disabled = false })'
echo "  󰄬 extend places the external at auto-right."

run_mode --second-only >/dev/null
assert_has 'hyprctl monitors -j'
assert_has 'hl.monitor({ output = "eDP-1", disabled = true })'
echo "  󰄬 second-only handshakes, then disables the laptop panel."

run_mode --pc-only >/dev/null
assert_has 'hl.monitor({ output = "DP-1", disabled = true })'
echo "  󰄬 pc-only disables the external panel."

# --- Single display: duplicate must fall back cleanly (no external) ---
cat > "$MON_JSON" <<'JSON'
[{"name":"eDP-1","scale":1.0}]
JSON
single_out="$(run_mode --duplicate)"
if printf '%s\n' "$single_out" | grep -qF 'output = "DP-1"'; then
    fail "duplicate referenced an external monitor when none was present"
fi
printf '%s\n' "$single_out" | grep -qF 'output = "eDP-1"' \
    || fail "duplicate did not re-assert the laptop monitor"
echo "  󰄬 duplicate falls back cleanly with no external display."

# --- Desktop: no internal panel, single external display ---
cat > "$MON_JSON" <<'JSON'
[{"name":"DP-1","scale":1}]
JSON
desktop_out="$(run_mode --pc-only)"
printf '%s\n' "$desktop_out" | grep -qF 'output = "DP-1"' \
    || fail "desktop fallback did not activate the first connected display"
echo "  󰄬 no internal panel falls back to the first connected display."

# --- Desktop: two external displays (first primary, second external) ---
cat > "$MON_JSON" <<'JSON'
[{"name":"DP-1","scale":1},{"name":"HDMI-A-1","scale":1}]
JSON
run_mode --extend >/dev/null
assert_has 'hl.monitor({ output = "DP-1", mode = "preferred", position = "auto", scale = 1, mirror = "", disabled = false })'
assert_has 'hl.monitor({ output = "HDMI-A-1", mode = "preferred", position = "auto-right", scale = 1, mirror = "", disabled = false })'
echo "  󰄬 dual-desktop uses the first display as primary and the second as external."

echo "  󱁖 All mirror-hotplug tests passed."
