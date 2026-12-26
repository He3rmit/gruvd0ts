#!/usr/bin/env bash
# ==============================================================================
# MIC TOGGLE TESTS — mock wpctl/notify-send/brightnessctl; no real mic changes.
# Exercises hyprland/scripts/mic.sh mute/unmute/status/toggle and failure paths.
# ==============================================================================

set -u

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MIC="$REPO_ROOT/hyprland/scripts/mic.sh"
BASH_BIN="$(command -v bash)"

fail() { echo "󰅙 $*" >&2; exit 1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

BIN="$TMP/bin"; EMPTY="$TMP/empty"; mkdir -p "$BIN" "$EMPTY"
STATE="$TMP/mic.state"; echo 0 > "$STATE"
NOTIFY_LOG="$TMP/notify.log"; : > "$NOTIFY_LOG"

# Fake wpctl: get-volume reports state; set-mute 1/0/toggle mutates state file.
cat > "$BIN/wpctl" <<'EOF'
#!/usr/bin/env bash
sf="${MOCK_MIC_STATE:?}"; muted=0; [ -f "$sf" ] && muted="$(cat "$sf" 2>/dev/null)"
cmd="$1"; shift || true
case "$cmd" in
  get-volume)
    [ "${MOCK_WPCTL_EMPTY:-0}" = "1" ] && exit 0
    if [ "$muted" = "1" ]; then echo "Volume: 0.50 [MUTED]"; else echo "Volume: 0.50"; fi
    ;;
  set-mute)
    val="$2"
    case "$val" in
      1) echo 1 > "$sf" ;;
      0) echo 0 > "$sf" ;;
      toggle) if [ "$muted" = "1" ]; then echo 0 > "$sf"; else echo 1 > "$sf"; fi ;;
    esac
    ;;
esac
exit 0
EOF
cat > "$BIN/notify-send" <<'EOF'
#!/usr/bin/env bash
[ -n "${MOCK_NOTIFY_LOG:-}" ] && echo "$*" >> "$MOCK_NOTIFY_LOG"
exit 0
EOF
cat > "$BIN/brightnessctl" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
chmod +x "$BIN/wpctl" "$BIN/notify-send" "$BIN/brightnessctl"

run_mic() {
    env PATH="$BIN:$PATH" MOCK_MIC_STATE="$STATE" MOCK_NOTIFY_LOG="$NOTIFY_LOG" \
        MOCK_WPCTL_EMPTY="${WPCTL_EMPTY:-0}" "$BASH_BIN" "$MIC" "$@"
}
set_state() { echo "$1" > "$STATE"; }
get_state() { cat "$STATE"; }

echo "▶ Running mic toggle tests..."

# 1+2. Status reflects real mute state
set_state 0
[ "$(run_mic status)" = "false" ] || fail "status should be false when unmuted"
set_state 1
[ "$(run_mic status)" = "true" ] || fail "status should be true when muted"

# 3. Explicit mute: mutes, idempotent, status true
set_state 0
run_mic mute; [ "$(get_state)" = "1" ] || fail "mute did not mute"
run_mic mute; [ "$(get_state)" = "1" ] || fail "mute was not idempotent"
[ "$(run_mic status)" = "true" ] || fail "status not true after mute"

# 4. Explicit unmute: unmutes, idempotent, status false
set_state 1
run_mic unmute; [ "$(get_state)" = "0" ] || fail "unmute did not unmute"
run_mic unmute; [ "$(get_state)" = "0" ] || fail "unmute was not idempotent"
[ "$(run_mic status)" = "false" ] || fail "status not false after unmute"

# 5. Legacy toggle still toggles, and the feedback (notify) path fires
set_state 0; : > "$NOTIFY_LOG"
run_mic toggle; [ "$(get_state)" = "1" ] || fail "toggle did not mute"
run_mic toggle; [ "$(get_state)" = "0" ] || fail "toggle did not unmute"
sleep 0.2
[ -s "$NOTIFY_LOG" ] || fail "mic feedback notification was not invoked"
grep -q -- '-a Microphone' "$NOTIFY_LOG" || fail "mic notifications must pass -a Microphone"
grep -q 'Microphone muted' "$NOTIFY_LOG" && fail "mic notification body redundantly repeats the title"

# 6. Telemetry lost: empty get-volume -> non-zero exit, no boolean on stdout
WPCTL_EMPTY=1 run_mic status > "$TMP/out" 2>/dev/null
rc=$?
[ "$rc" -ne 0 ] || fail "status should fail when the source is unresponsive"
[ -s "$TMP/out" ] && fail "status printed a boolean on failure: $(cat "$TMP/out")"

# 7. Missing wpctl -> non-zero exit, no boolean on stdout
env PATH="$EMPTY" "$BASH_BIN" "$MIC" status > "$TMP/out2" 2>/dev/null
rc=$?
[ "$rc" -ne 0 ] || fail "status should fail when wpctl is missing"
[ -s "$TMP/out2" ] && fail "status printed a boolean without wpctl"

echo "  󱁖 All mic toggle tests passed."
