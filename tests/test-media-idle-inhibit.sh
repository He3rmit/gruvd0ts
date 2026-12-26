#!/usr/bin/env bash
# ==============================================================================
# MEDIA IDLE-INHIBIT WATCHER — MOCK/STATE TESTS
# Deterministic tests for hyprland/scripts/media-idle-inhibit.sh using fake
# playerctl and systemd-inhibit binaries. No live Hyprland session; never
# touches ~/.config. State transitions are driven via bounded iterations
# (MEDIA_IDLE_MAX_ITERATIONS) and an optional per-call status sequence.
# ==============================================================================

set -u

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$REPO_ROOT/hyprland/scripts/media-idle-inhibit.sh"

fail() { echo "󰅙 $*" >&2; exit 1; }

TMP="$(mktemp -d)"
WATCHERS=()
cleanup() {
    local p
    for p in "${WATCHERS[@]:-}"; do kill "$p" 2>/dev/null || true; done
    rm -rf "$TMP"
}
trap cleanup EXIT

BIN="$TMP/bin"; mkdir -p "$BIN"
STATE="$TMP/state"; : > "$STATE"
INHIBIT_LOG="$TMP/inhibit.log"; : > "$INHIBIT_LOG"

# Fake playerctl. MOCK_SEQUENCE=1 advances one status line per call (for
# transition tests); otherwise the whole file is emitted as one snapshot
# (for multi-player aggregation tests).
cat > "$BIN/playerctl" <<'EOF'
#!/usr/bin/env bash
if [ "${MOCK_PLAYERCTL_FAIL:-0}" = "1" ]; then exit 1; fi
f="${MOCK_STATE_FILE:-}"
[ -n "$f" ] || exit 0
if [ "${MOCK_SEQUENCE:-0}" = "1" ]; then
    ptr="${f}.ptr"; n=0
    [ -f "$ptr" ] && n="$(cat "$ptr" 2>/dev/null)"
    total="$(grep -c '' "$f" 2>/dev/null || true)"; total="${total:-0}"
    if [ "$total" -gt 0 ] && [ "$n" -ge "$total" ]; then n=$(( total - 1 )); fi
    sed -n "$(( n + 1 ))p" "$f"
    printf '%s' "$(( n + 1 ))" > "$ptr"
else
    cat "$f"
fi
exit 0
EOF

# Fake systemd-inhibit: logs its PID (an "acquire") then sleeps for the TTL.
cat > "$BIN/systemd-inhibit" <<'EOF'
#!/usr/bin/env bash
if [ "${MOCK_INHIBIT_FAIL:-0}" = "1" ]; then exit 1; fi
echo "$$" >> "${MOCK_INHIBIT_LOG:?}"
ttl="${!#}"
exec sleep "$ttl"
EOF
chmod +x "$BIN/playerctl" "$BIN/systemd-inhibit"

# Test knobs (overridden per case with plain assignments).
POLL=0
TTL=30
RENEW=1000
MAX_ITER=1
PC_BIN="$BIN/playerctl"
INH_FAIL=0
PC_FAIL=0
SEQ=0
LOCK_FILE="$TMP/lock"
MANUAL_STATE="$TMP/manual.state"

build_env() {
    ENVV=(
      MEDIA_IDLE_PLAYERCTL="$PC_BIN"
      MEDIA_IDLE_INHIBIT_BIN="$BIN/systemd-inhibit"
      MOCK_STATE_FILE="$STATE"
      MOCK_INHIBIT_LOG="$INHIBIT_LOG"
      MEDIA_IDLE_POLL_INTERVAL="$POLL"
      MEDIA_IDLE_HOLDER_TTL="$TTL"
      MEDIA_IDLE_RENEW_INTERVAL="$RENEW"
      MEDIA_IDLE_MAX_ITERATIONS="$MAX_ITER"
      MOCK_PLAYERCTL_FAIL="$PC_FAIL"
      MOCK_INHIBIT_FAIL="$INH_FAIL"
      MOCK_SEQUENCE="$SEQ"
      MEDIA_IDLE_LOCK_FILE="$LOCK_FILE"
      PRESENTATION_STATE_FILE="$MANUAL_STATE"
    )
}

run_env() { build_env; env "${ENVV[@]}" "$@"; }

# Launch the script directly (env execs in place, so $! is the real script PID).
start_bg() {
    build_env
    env "${ENVV[@]}" bash "$SCRIPT" &
    WATCHER_PID=$!
    WATCHERS+=("$WATCHER_PID")
}

set_players() {
    : > "$STATE"; rm -f "$STATE.ptr"
    local s
    for s in "$@"; do printf '%s\n' "$s" >> "$STATE"; done
}
reset_run() { : > "$INHIBIT_LOG"; rm -f "$STATE.ptr" "$LOCK_FILE" "$MANUAL_STATE"; }
manual_on() { : > "$MANUAL_STATE"; }
manual_off() { rm -f "$MANUAL_STATE"; }
holder_count() { wc -l < "$INHIBIT_LOG" | tr -d ' '; }
last_holder_pid() { tail -n1 "$INHIBIT_LOG" 2>/dev/null; }
is_alive() { [ -n "$1" ] && kill -0 "$1" 2>/dev/null; }

echo "▶ Running media idle-inhibit watcher tests..."

# 1. No players -> no acquisition
set_players; reset_run
run_env bash "$SCRIPT" || fail "run failed with no players"
[ "$(holder_count)" -eq 0 ] || fail "inhibitor acquired with no players"
echo "  󰄬 no players → no inhibitor"

# 2. --status detection seam
set_players Playing
[ "$(run_env bash "$SCRIPT" --status)" = "playing" ] || fail "--status not 'playing'"
set_players Paused
[ "$(run_env bash "$SCRIPT" --status)" = "idle" ] || fail "--status not 'idle'"
echo "  󰄬 --status detection correct"

# 3. Playing across several reconciles -> exactly one durable holder
set_players Playing; reset_run; MAX_ITER=3; RENEW=1000
run_env bash "$SCRIPT" || fail "run failed while Playing"
[ "$(holder_count)" -eq 1 ] || fail "expected 1 holder, got $(holder_count)"
echo "  󰄬 Playing → single holder, no duplicates"

# 4. Sequence Playing->Paused releases (and no re-acquire)
set_players Playing Paused; reset_run; SEQ=1; MAX_ITER=2; RENEW=1000
run_env bash "$SCRIPT" || fail "run failed on pause transition"
[ "$(holder_count)" -eq 1 ] || fail "expected 1 acquisition, got $(holder_count)"
is_alive "$(last_holder_pid)" && fail "holder still alive after pause"
echo "  󰄬 Pause → holder released"

# 5. Any-playing-wins: mixed snapshot keeps inhibition
set_players Playing Paused; reset_run; SEQ=0; MAX_ITER=2; RENEW=1000
run_env bash "$SCRIPT" || fail "run failed on mixed state"
[ "$(holder_count)" -eq 1 ] || fail "mixed state dropped inhibition"
echo "  󰄬 mixed Playing+Paused → held"

# 6. All paused -> no inhibition
set_players Paused Paused; reset_run; SEQ=0; MAX_ITER=2
run_env bash "$SCRIPT" || fail "run failed on all-paused"
[ "$(holder_count)" -eq 0 ] || fail "all-paused acquired inhibition"
echo "  󰄬 all paused → no inhibitor"

# 7. Missing playerctl -> no inhibition
set_players Playing; reset_run; PC_BIN="$TMP/missing-playerctl"; MAX_ITER=1
run_env bash "$SCRIPT" || fail "run failed without playerctl"
[ "$(holder_count)" -eq 0 ] || fail "inhibitor acquired without playerctl"
PC_BIN="$BIN/playerctl"
echo "  󰄬 missing playerctl → no inhibition"

# 8. systemd-inhibit failure -> safe fallback, no holder
set_players Playing; reset_run; INH_FAIL=1; MAX_ITER=2
run_env bash "$SCRIPT" || fail "run crashed on inhibit failure"
[ "$(holder_count)" -eq 0 ] || fail "holder recorded despite inhibit failure"
INH_FAIL=0
echo "  󰄬 systemd-inhibit failure → safe no-op"

# 9. Normal loop end (EXIT) releases the holder
set_players Playing; reset_run; MAX_ITER=1; RENEW=1000
run_env bash "$SCRIPT" || fail "run failed on exit-release case"
[ "$(holder_count)" -eq 1 ] || fail "expected acquisition before exit"
is_alive "$(last_holder_pid)" && fail "holder survived normal exit"
echo "  󰄬 EXIT → holder released"

# 10. Renewal while Playing (renew every iteration)
set_players Playing; reset_run; MAX_ITER=4; RENEW=0; TTL=30
run_env bash "$SCRIPT" || fail "run failed on renewal case"
[ "$(holder_count)" -ge 2 ] || fail "holder did not renew ($(holder_count))"
is_alive "$(last_holder_pid)" && fail "holder survived exit after renewals"
echo "  󰄬 renewal while Playing"

# 11. TERM releases holders (background watcher)
set_players Playing; reset_run; MAX_ITER=0; POLL=0.2; RENEW=1000
start_bg
sleep 0.5
PID_BEFORE="$(last_holder_pid)"
kill "$WATCHER_PID" 2>/dev/null || true
wait "$WATCHER_PID" 2>/dev/null || true
sleep 0.2
is_alive "$PID_BEFORE" && fail "holder $PID_BEFORE survived TERM"
echo "  󰄬 TERM → holder released"

# 12. Hard kill is bounded by the holder TTL (no cleanup trap)
set_players Playing; reset_run; MAX_ITER=0; POLL=0.2; RENEW=1000; TTL=1
start_bg
sleep 0.3
PID_BEFORE="$(last_holder_pid)"
kill -9 "$WATCHER_PID" 2>/dev/null || true
wait "$WATCHER_PID" 2>/dev/null || true
sleep 1.5
is_alive "$PID_BEFORE" && fail "orphaned holder outlived its TTL"
echo "  󰄬 hard kill → holder expires within TTL"

# 13. Concurrent launches -> exactly one holder (single-instance flock)
set_players Playing; reset_run; SEQ=0; POLL=0.2; RENEW=1000; TTL=30; MAX_ITER=0
start_bg
A_PID="$WATCHER_PID"
sleep 0.4
[ "$(holder_count)" -eq 1 ] || fail "active watcher did not acquire a holder"
# Second instance must exit cleanly (lock held) without adding a holder.
MAX_ITER=1
build_env
env "${ENVV[@]}" bash "$SCRIPT" >/dev/null 2>&1
B_RC=$?
[ "$B_RC" -eq 0 ] || fail "duplicate watcher exited non-zero ($B_RC)"
sleep 0.3
[ "$(holder_count)" -eq 1 ] || fail "concurrent launches created $(holder_count) holders (expected 1)"
# Owning watcher exit must clean up its holder.
kill "$A_PID" 2>/dev/null || true
wait "$A_PID" 2>/dev/null || true
sleep 0.2
is_alive "$(last_holder_pid)" && fail "holder not released after owning watcher exit"
echo "  󰄬 concurrent launches → single holder"

# 14. Lock is released on hard kill -> a fresh watcher can acquire it
set_players Paused; reset_run; SEQ=0; POLL=0.2; RENEW=1000; TTL=30; MAX_ITER=0
start_bg; K1="$WATCHER_PID"
sleep 0.3
kill -9 "$K1" 2>/dev/null || true
wait "$K1" 2>/dev/null || true
sleep 0.1
# Media now plays; a fresh instance must acquire the lock (not be a duplicate).
set_players Playing
MAX_ITER=1
build_env
env "${ENVV[@]}" bash "$SCRIPT" >/dev/null 2>&1
[ "$?" -eq 0 ] || fail "fresh watcher failed after hard kill"
[ "$(holder_count)" -eq 1 ] || fail "lock not released after hard kill (count=$(holder_count))"
echo "  󰄬 lock released on hard kill"

# 15. Manual on + no players -> acquire (single reconcile)
set_players; reset_run; MAX_ITER=1; manual_on
run_env bash "$SCRIPT" || fail "manual-only run failed"
[ "$(holder_count)" -eq 1 ] || fail "manual on did not acquire ($(holder_count))"
echo "  󰄬 manual on + no players → acquire"

# 16. Manual off + no players -> no inhibitor
set_players; reset_run; MAX_ITER=1; manual_off
run_env bash "$SCRIPT" || fail "manual-off run failed"
[ "$(holder_count)" -eq 0 ] || fail "manual off acquired an inhibitor"
echo "  󰄬 manual off + no players → no inhibitor"

# 17. Manual off during playback keeps the media-driven inhibitor (no duplicate)
set_players Playing; reset_run; SEQ=0; POLL=0.1; RENEW=1000; TTL=30; MAX_ITER=0
manual_on
start_bg; sleep 0.5
[ "$(holder_count)" -eq 1 ] || fail "manual+Playing did not acquire"
P1="$(last_holder_pid)"
manual_off; sleep 0.5
is_alive "$P1" || fail "manual-off released the media-driven inhibitor"
[ "$(holder_count)" -eq 1 ] || fail "unexpected reacquire/duplicate ($(holder_count))"
kill "$WATCHER_PID" 2>/dev/null || true; wait "$WATCHER_PID" 2>/dev/null || true
echo "  󰄬 manual off during playback keeps media inhibitor"

# 18. Manual holds through pause; releases only when manual turns off
set_players Playing; reset_run; SEQ=0; POLL=0.1; RENEW=1000; TTL=30; MAX_ITER=0
manual_on
start_bg; sleep 0.5
[ "$(holder_count)" -eq 1 ] || fail "manual+Playing did not acquire"
P1="$(last_holder_pid)"
set_players; sleep 0.5
is_alive "$P1" || fail "holder released while manual still on"
manual_off; sleep 0.5
is_alive "$P1" && fail "holder not released after manual off + no players"
kill "$WATCHER_PID" 2>/dev/null || true; wait "$WATCHER_PID" 2>/dev/null || true
echo "  󰄬 manual holds through pause; releases when manual off"

# 19. Manual-only acquire and release (dynamic)
set_players; reset_run; POLL=0.1; RENEW=1000; TTL=30; MAX_ITER=0
manual_on
start_bg; sleep 0.5
[ "$(holder_count)" -eq 1 ] || fail "manual-only did not acquire"
P1="$(last_holder_pid)"
manual_off; sleep 0.5
is_alive "$P1" && fail "manual-only holder not released"
kill "$WATCHER_PID" 2>/dev/null || true; wait "$WATCHER_PID" 2>/dev/null || true
echo "  󰄬 manual-only acquire/release"

# 20. action-menu presentation-mode toggle/status (manual only)
PC="$REPO_ROOT/hyprland/scripts/action-menu.sh"
reset_run; manual_off
status() { PRESENTATION_STATE_FILE="$MANUAL_STATE" bash "$PC" presentation-mode-status; }
[ "$(status)" = "false" ] || fail "default status not false"
PRESENTATION_STATE_FILE="$MANUAL_STATE" bash "$PC" presentation-mode
[ "$(status)" = "true" ] || fail "toggle enable failed"
PRESENTATION_STATE_FILE="$MANUAL_STATE" bash "$PC" presentation-mode
[ "$(status)" = "false" ] || fail "toggle disable failed"
set_players Playing
[ "$(status)" = "false" ] || fail "status leaked playback state"
manual_off
[ "$(status)" = "false" ] || fail "session reset not off"
echo "  󰄬 Action menu manual status/toggle correct"

echo "  󱁖 All media idle-inhibit tests passed."
