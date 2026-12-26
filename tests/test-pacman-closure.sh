#!/usr/bin/env bash
# ==============================================================================
# §F1 — OFFLINE EMPTY-ROOT PACMAN CLOSURE CHECK
#
# Proves, without installing anything and without network, that the packages
# pruned from CORE_PACKAGES (xdg-desktop-portal, pipewire, gtk3, ffmpeg) are
# pulled in transitively on a clean base, and that the KEPT explicit packages
# (wireplumber, bluez) resolve. Uses an empty local DB + the host's sync DBs.
#
# Skips gracefully (exit 0) on non-Arch hosts / missing pacman or sync DBs.
# ==============================================================================

set -u

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEPS="$REPO_ROOT/installer/modules/00-dependencies.sh"
SYNC_SRC="/var/lib/pacman/sync"

fail() { echo "󰅙 $*" >&2; exit 1; }

echo "▶ Running pacman closure test (§F1)..."

# --- Environment gate ---------------------------------------------------------
if ! command -v pacman >/dev/null 2>&1; then
    echo "  󰀦 pacman not found, skipping pacman closure check."
    exit 0
fi

shopt -s nullglob
SYNC_DBS=("$SYNC_SRC"/*.db)
shopt -u nullglob
if [ "${#SYNC_DBS[@]}" -eq 0 ]; then
    echo "  󰀦 No pacman sync databases at $SYNC_SRC, skipping closure check."
    exit 0
fi

# --- Build an empty-root pacman DB from a copy of the sync DBs ----------------
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
TMPDB="$TMP/root"
mkdir -p "$TMPDB/var/lib/pacman/sync" "$TMPDB/var/lib/pacman/local"
cp "${SYNC_DBS[@]}" "$TMPDB/var/lib/pacman/sync/"

# --- Parse CORE_PACKAGES from the installer (pure text, never sourced) --------
mapfile -t CORE_PKGS < <(
    awk '
        /^CORE_PACKAGES=\(/ { inarr = 1; next }
        inarr && /^\)/       { inarr = 0 }
        inarr {
            line = $0
            sub(/#.*/, "", line)                     # drop trailing comments
            while (match(line, /"[^"]+"/)) {
                print substr(line, RSTART + 1, RLENGTH - 2)
                line = substr(line, RSTART + RLENGTH)
            }
        }
    ' "$DEPS"
)
[ "${#CORE_PKGS[@]}" -gt 0 ] || fail "could not parse CORE_PACKAGES from $DEPS"

# --- Keep only packages that exist in the configured pacman repos ------------
REPO_PKGS=()
SKIPPED=()
for pkg in "${CORE_PKGS[@]}"; do
    if pacman -Si "$pkg" >/dev/null 2>&1; then
        REPO_PKGS+=("$pkg")
    else
        SKIPPED+=("$pkg")
    fi
done
[ "${#REPO_PKGS[@]}" -gt 0 ] || fail "no CORE_PACKAGES resolve from pacman sync repos"
if [ "${#SKIPPED[@]}" -gt 0 ]; then
    echo "  󰋼 Skipped AUR/unknown targets: ${SKIPPED[*]}"
fi

# --- Resolve the full transaction against an EMPTY local DB ------------------
CLOSURE="$(pacman -Sp --print-format '%n' \
    --root "$TMPDB" --dbpath "$TMPDB/var/lib/pacman" \
    --noconfirm "${REPO_PKGS[@]}" 2>"$TMP/pacman.err")"
rc=$?
if [ "$rc" -ne 0 ]; then
    echo "  --- pacman stderr ---" >&2
    cat "$TMP/pacman.err" >&2
    fail "pacman failed to resolve the CORE_PACKAGES transaction (exit $rc)"
fi

# --- Assert the kept-explicit packages resolve -------------------------------
REQUIRED=(xdg-desktop-portal pipewire gtk3 ffmpeg wireplumber bluez)
MISSING=()
for req in "${REQUIRED[@]}"; do
    printf '%s\n' "$CLOSURE" | grep -qxF "$req" || MISSING+=("$req")
done
if [ "${#MISSING[@]}" -gt 0 ]; then
    echo "  󰅙 Resolved closure is missing expected packages: ${MISSING[*]}"
    printf '%s\n' "$CLOSURE" | sort
    fail "clean-base dependency closure is incomplete"
fi

# --- Assert the pruned packages are NOT explicit yet still transitively present
PRUNED=(xdg-desktop-portal pipewire gtk3 ffmpeg)

# Returns non-zero (and explains why) if a pruned package is explicit in the
# given CORE list, or is missing from the resolved closure. Kept as a function
# so the self-check below can prove the guard actually trips.
check_pruned() {
    local closure="$1"; shift
    local -a explicit=("$@")
    local p rc=0
    for p in "${PRUNED[@]}"; do
        if printf '%s\n' "${explicit[@]}" | grep -qxF "$p"; then
            echo "  󰅙 $p is explicit in CORE_PACKAGES; the transitive prune regressed." >&2
            rc=1
        fi
        if ! printf '%s\n' "$closure" | grep -qxF "$p"; then
            echo "  󰅙 $p missing from the transitive closure (prune would break install)." >&2
            rc=1
        fi
    done
    return "$rc"
}

check_pruned "$CLOSURE" "${CORE_PKGS[@]}" || fail "pruned-package assertions failed (see above)"

# --- Self-check: the guard must REFUSE a re-added pruned package -------------
# Feed a doctored explicit list that re-adds gtk3; the guard must return non-zero.
# This keeps the assertion provably effective rather than silently inert.
doctored=("${CORE_PKGS[@]}" "gtk3")
if check_pruned "$CLOSURE" "${doctored[@]}" >/dev/null 2>&1; then
    fail "self-check: guard did not refuse a re-added pruned package (assertion is inert)"
fi
# --- Assert trimmed AUR packages are no longer explicit in CORE ---------------
for removed in linux-wifi-hotspot ttf-orbitron; do
    if printf '%s\n' "${CORE_PKGS[@]}" | grep -qxF "$removed"; then
        fail "$removed must not be explicit in CORE_PACKAGES"
    fi
done
echo "  󰄬 Trimmed AUR packages absent from CORE_PACKAGES: linux-wifi-hotspot ttf-orbitron"

echo "  󰄬 Clean-base closure resolves without network or install."
echo "  󰄬 Pruned deps pulled transitively: ${PRUNED[*]}"
echo "  󰄬 Kept-explicit deps resolve: wireplumber bluez"
echo "  󱁖 All pacman closure tests passed."
