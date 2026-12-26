#!/usr/bin/env bash
# ==============================================================================
# INSTALLER FIRST-RUN REGRESSION TESTS (TASK-016 / TASK-022)
# Validates the canonical Waybar base position, TTY-gated prompts, and that the
# full installer fails fast on non-interactive runs — all without requiring a
# TTY, gum, or a network.
# ==============================================================================
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

INSTALL_SH="installer/install.sh"
STOW_SH="installer/modules/01-stow-configs.sh"
SDDM_SH="installer/modules/03-sddm-theme.sh"
WAYBAR_CONFIG="core/waybar/config.jsonc"

fail() { echo "󰅙 $1"; exit 1; }

echo "▶ Testing installer first-run configuration..."

# 1. Canonical bar base position must be 'top'
grep -qE '^[[:space:]]*"position":[[:space:]]*"top"' "$WAYBAR_CONFIG" \
    || fail "canonical Waybar config position is not 'top'"
echo "  󰄬 Canonical Waybar base position is 'top'."

# 2. Interactive prompts must be TTY-gated so automated runs never block
grep -qF '[[ ! -t 0 ]]' "$INSTALL_SH" || fail "install.sh lacks non-TTY guard"
grep -qF '[[ -t 0 ]]' "$STOW_SH"    || fail "01-stow-configs.sh wallpaper picker lacks TTY guard"
grep -qF 'SELECTED_WALL="$DEFAULT_WALL"' "$STOW_SH" \
    || fail "wallpaper picker lacks default wallpaper fallback"
grep -qF '[[ -t 0 ]]' "$SDDM_SH" || fail "03-sddm-theme.sh background picker lacks TTY guard"
grep -qF 'gum choose' "$SDDM_SH" || fail "03-sddm-theme.sh lacks gum background picker"
echo "  󰄬 Interactive prompts are TTY-gated with sane defaults."

# 3. Single canonical Waybar bar: no legacy 5x3 wizard or layout matrix
if grep -qE 'configure_waybar|WAYBAR_LAYOUT|WAYBAR_STYLE|WAYBAR_POSITION' "$INSTALL_SH"; then
    fail "install.sh still contains the legacy Waybar wizard/profile keys"
fi
[[ -f "$WAYBAR_CONFIG" ]] || fail "canonical Waybar config missing"
[[ -f "core/waybar/style.css" ]] || fail "canonical Waybar style missing"
[[ ! -d "core/waybar/layouts" && ! -d "core/waybar/styles" ]] \
    || fail "legacy Waybar layout/style matrix still present"
echo "  󰄬 Single canonical Waybar config/style (no legacy 5x3 wizard)."

# 4. The full installer must fail fast (never hang) when stdin is not a TTY
set +e
noninteractive_out=$(bash "$INSTALL_SH" </dev/null 2>&1)
noninteractive_rc=$?
set -e
[[ "$noninteractive_rc" -ne 0 ]] || fail "install.sh should refuse a non-TTY run, but it exited 0"
printf '%s' "$noninteractive_out" | grep -qF 'interactive-only' \
    || fail "non-TTY install.sh did not print a clear interactive-only message"
# Guard against malformed lines (e.g. a '--#' typo) executing as commands
# before the TTY guard is reached, even where ShellCheck is unavailable.
if printf '%s' "$noninteractive_out" | grep -qF 'command not found'; then
    fail "non-TTY install.sh emitted an unexpected 'command not found' error"
fi
echo "  󰄬 Non-TTY full-installer run fails fast with a clear message."

# 5. Cancelled/failed sudo authorization must abort before the next prompt
if ! grep -qF 'keep_sudo_alive || exit 1' "$INSTALL_SH"; then
    fail "install.sh does not abort when sudo authorization is cancelled"
fi
if ! grep -qF 'keep_sudo_alive || exit 1' "installer/uninstall.sh"; then
    fail "uninstall.sh does not abort when sudo authorization is cancelled"
fi
TMP_SUDO_BIN=$(mktemp -d)
printf '#!/usr/bin/env bash\nexit 0\n' > "$TMP_SUDO_BIN/gum"
printf '#!/usr/bin/env bash\nexit 1\n' > "$TMP_SUDO_BIN/sudo"
chmod +x "$TMP_SUDO_BIN/gum" "$TMP_SUDO_BIN/sudo"
if ( source "$REPO_ROOT/installer/scripts/utils.sh"; PATH="$TMP_SUDO_BIN:$PATH" keep_sudo_alive ) >/dev/null 2>&1; then
    rm -rf "$TMP_SUDO_BIN"
    fail "keep_sudo_alive returned success when sudo -v failed"
fi
rm -rf "$TMP_SUDO_BIN"
echo "  󰄬 Cancelled sudo authorization aborts immediately."

echo "  󱁖 Installer first-run tests passed."
