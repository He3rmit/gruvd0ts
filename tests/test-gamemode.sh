#!/usr/bin/env bash
# ==============================================================================
# GAMEMODE VISUAL RESTORE REGRESSION TESTS
# Uses a stubbed hyprctl to verify gamemode.sh snapshots visual options before
# mutating them, re-applies the exact values on disable, and clears BOTH Lua
# module caches so user-visuals overrides are restored.
# Session-safe: notify-send/killall/pkill/pgrep/powerprofilesctl/hypridle stubbed;
# /tmp gamemode state files are backed up and restored.
# ==============================================================================
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GAMEMODE="$REPO_ROOT/hyprland/scripts/gamemode.sh"

WORK="$(mktemp -d)"
BIN="$WORK/bin"; mkdir -p "$BIN"
LOG="$WORK/hypr.log"; : > "$LOG"
FAKE_HOME="$WORK/home"; mkdir -p "$FAKE_HOME"

STATE="/tmp/hypr-gamemode.active"
PROF="/tmp/hypr-gamemode.profile"
SNAP="/tmp/hypr-gamemode.visuals"
BACKUP="$WORK/state-backup"; mkdir -p "$BACKUP"
for f in "$STATE" "$PROF" "$SNAP"; do
    if [[ -e "$f" ]]; then cp -p "$f" "$BACKUP/$(basename "$f")"; fi
done
rm -f "$STATE" "$PROF" "$SNAP"

cleanup() {
    rm -f "$STATE" "$PROF" "$SNAP"
    local f
    for f in "$BACKUP"/*; do
        if [[ -e "$f" ]]; then cp -p "$f" "/tmp/$(basename "$f")"; fi
    done
    rm -rf "$WORK"
}
trap cleanup EXIT

# --- Stubs ---
cat > "$BIN/hyprctl" <<'EOF'
#!/usr/bin/env bash
case "$1" in
    eval)
        { echo "EVAL"; printf '%s\n' "$2"; } >> "$HYPR_LOG"
        exit 0 ;;
    getoption)
        if [[ "${FAIL_GETOPTION:-0}" == "1" ]]; then exit 1; fi
        case "$2" in
            animations:enabled)          printf '%s\n\tint: %s\n' "$2" "${FAKE_ANIM:-1}" ;;
            decoration:blur:enabled)     printf '%s\n\tint: %s\n' "$2" "${FAKE_BLUR:-1}" ;;
            decoration:shadow:enabled)   printf '%s\n\tint: %s\n' "$2" "${FAKE_SHADOW:-1}" ;;
            decoration:rounding)         printf '%s\n\tint: %s\n' "$2" "${FAKE_ROUNDING:-10}" ;;
            decoration:active_opacity)   printf '%s\n\tfloat: %s\n' "$2" "${FAKE_ACTIVE_OP:-0.90}" ;;
            decoration:inactive_opacity) printf '%s\n\tfloat: %s\n' "$2" "${FAKE_INACTIVE_OP:-0.80}" ;;
            general:gaps_in)             printf '%s\n\tint: %s\n' "$2" "${FAKE_GAPS_IN:-5}" ;;
            general:gaps_out)            printf '%s\n\tint: %s\n' "$2" "${FAKE_GAPS_OUT:-15}" ;;
            general:border_size)         printf '%s\n\tint: %s\n' "$2" "${FAKE_BORDER:-2}" ;;
            *) exit 1 ;;
        esac
        exit 0 ;;
    *) exit 0 ;;
esac
EOF
printf '#!/usr/bin/env bash\nexit 0\n' > "$BIN/notify-send"
printf '#!/usr/bin/env bash\nexit 0\n' > "$BIN/killall"
printf '#!/usr/bin/env bash\nexit 0\n' > "$BIN/pkill"
printf '#!/usr/bin/env bash\nexit 0\n' > "$BIN/hypridle"
printf '#!/usr/bin/env bash\nexit 1\n' > "$BIN/pgrep"
cat > "$BIN/powerprofilesctl" <<'EOF'
#!/usr/bin/env bash
if [[ "$1" == "get" ]]; then echo balanced; fi
exit 0
EOF
chmod +x "$BIN"/hyprctl "$BIN"/notify-send "$BIN"/killall "$BIN"/pkill "$BIN"/hypridle "$BIN"/pgrep "$BIN"/powerprofilesctl

fail() { echo "󰅙 $1"; exit 1; }
assert_log_has() { grep -qF "$1" "$LOG" || fail "expected log to contain: $1"; }

run_gm() {
    : > "$LOG"
    HOME="$FAKE_HOME" HYPR_LOG="$LOG" PATH="$BIN:$PATH" bash "$GAMEMODE" "$1" >/dev/null 2>&1
}

echo "▶ Testing gamemode visual restore..."

# --- Enable: apply perf config and snapshot pre-values ---
run_gm --enable
assert_log_has 'animations = { enabled = false }'
assert_log_has 'blur = { enabled = false }'
assert_log_has 'shadow = { enabled = false }'
assert_log_has 'rounding = 0'
assert_log_has 'active_opacity = 1.0'
assert_log_has 'inactive_opacity = 1.0'
assert_log_has 'gaps_in = 0'
assert_log_has 'gaps_out = 0'
assert_log_has 'border_size = 1'
[[ -f "$SNAP" ]] || fail "visual snapshot was not written on enable"
for expect in 'animations_enabled=true' 'blur_enabled=true' 'shadow_enabled=true' 'rounding=10' \
              'active_opacity=0.90' 'inactive_opacity=0.80' 'gaps_in=5' 'gaps_out=15' 'border_size=2'; do
    grep -qF "$expect" "$SNAP" || fail "snapshot missing '$expect'"
done
echo "  󰄬 enable applies perf config and snapshots pre-gamemode values."

# --- Disable: clear both caches and restore exact snapshot ---
run_gm --disable
assert_log_has "package.loaded['modules.visuals'] = nil"
assert_log_has "package.loaded['user-visuals'] = nil"
assert_log_has 'animations = { enabled = true }'
assert_log_has 'blur = { enabled = true }'
assert_log_has 'shadow = { enabled = true }'
assert_log_has 'rounding = 10'
assert_log_has 'active_opacity = 0.90'
assert_log_has 'inactive_opacity = 0.80'
assert_log_has 'gaps_in = 5'
assert_log_has 'gaps_out = 15'
assert_log_has 'border_size = 2'
[[ ! -f "$SNAP" ]] || fail "snapshot was not cleaned up after disable"
echo "  󰄬 disable clears both module caches and restores exact visual values."

# --- Fallback: getoption unavailable -> no snapshot, disable still safe ---
run_gm --disable
: > "$LOG"
FAIL_GETOPTION=1 HOME="$FAKE_HOME" HYPR_LOG="$LOG" PATH="$BIN:$PATH" bash "$GAMEMODE" --enable >/dev/null 2>&1
[[ ! -f "$SNAP" ]] || fail "snapshot should not be written when getoption fails"
run_gm --disable
assert_log_has "package.loaded['user-visuals'] = nil"
[[ ! -f "$SNAP" ]] || fail "stale snapshot present when getoption failed"
echo "  󰄬 degrade gracefully when hyprctl getoption is unavailable."

echo "  󱁖 All gamemode restore tests passed."
