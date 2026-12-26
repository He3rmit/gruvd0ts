#!/usr/bin/env bash
# ==============================================================================
# SCRIPT SMOKE TESTS
# Runs non-interactive functional tests against core dotfiles helper scripts.
# ==============================================================================

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

echo "▶ Running Functional Smoke Tests on Scripts..."

# 1. Test gamemode.sh contract
echo "  [1/6] Testing gamemode.sh (--status & --check)..."
status_out=$("$REPO_ROOT/hyprland/scripts/gamemode.sh" --status)
if [[ "$status_out" != *"tooltip"* ]]; then
    echo "󰅙 gamemode.sh --status returned unexpected output: $status_out"
    exit 1
fi

check_out=$("$REPO_ROOT/hyprland/scripts/gamemode.sh" --check)
if [[ "$check_out" != "true" && "$check_out" != "false" ]]; then
    echo "󰅙 gamemode.sh --check returned non-boolean: $check_out"
    exit 1
fi
echo "  󰄬 gamemode.sh CLI contract verified."

# 2. Test lib-bind-engine AST parser
echo "  [2/5] Testing lib-bind-engine AST parser on keybinds.lua..."
parsed_count=$(bash -c "source '$REPO_ROOT/hyprland/scripts/lib-bind-engine.sh' && parse_bind_file '$REPO_ROOT/hyprland/modules/keybinds.lua' && print_bind_list | wc -l")
if [ "$parsed_count" -lt 15 ]; then
    echo "󰅙 lib-bind-engine only parsed $parsed_count bindings from keybinds.lua (expected >= 15)"
    exit 1
fi
echo "  󰄬 lib-bind-engine successfully parsed $parsed_count bindings."

# 3. Test mic.sh safe error contract
echo "  [3/5] Testing mic.sh usage safety..."
set +e
mic_err=$("$REPO_ROOT/hyprland/scripts/mic.sh" 2>&1)
mic_code=$?
set -e
if [ $mic_code -eq 0 ] || [[ "$mic_err" != *"Usage"* && "$mic_err" != *"wpctl not found"* ]]; then
    echo "󰅙 mic.sh did not fail safely: $mic_err"
    exit 1
fi
echo "  󰄬 mic.sh safe fallback verified."

# 4. Test wallpaper-selector.sh --power-sync contract
echo "  [4/5] Testing wallpaper-selector.sh power synchronization..."
"$REPO_ROOT/hyprland/scripts/wallpaper-selector.sh" --power-sync
echo "  󰄬 wallpaper-selector.sh power synchronization contract verified."

echo "  [5/5] Testing UI regression coverage..."
python3 "$REPO_ROOT/tests/test-ui-regressions.py"
echo "  󰄬 UI regression tests passed."
echo "  󱁖 All script smoke tests passed successfully!"
