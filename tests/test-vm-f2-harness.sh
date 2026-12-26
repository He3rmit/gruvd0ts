#!/usr/bin/env bash
# ==============================================================================
# FOCUSED TESTS — tests/vm-f2-provision.sh
#   * --clean refuses dangerous / out-of-scope targets (/, HOME, repo root,
#     parent-of-repo, non-harness dirs) and only removes harness-owned scratch.
#   * --dry-run is truly read-only (creates nothing) and never claims completion.
#
# Uses an ISOLATED fake repo copy so the destructive-path cases can never touch
# the real repository even if a guard regressed.
# ==============================================================================
set -u

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="$REPO_ROOT/tests/vm-f2-provision.sh"
BASH_BIN="$(command -v bash)"

fail() { echo "󰅙 $*" >&2; exit 1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# --- isolated fake repo (so dangerous-path tests only ever hit $TMP) ----------
FAKE="$TMP/repo"
mkdir -p "$FAKE/tests" "$FAKE/installer/modules"
cp "$SRC" "$FAKE/tests/vm-f2-provision.sh"
printf 'OPTIONAL_PACKAGES=(\n    "foo"\n)\n' > "$FAKE/installer/modules/00-dependencies.sh"
SCRIPT="$FAKE/tests/vm-f2-provision.sh"

FAKEHOME="$TMP/fakehome"; mkdir -p "$FAKEHOME"
run_clean() { env HOME="$FAKEHOME" "$BASH_BIN" "$SCRIPT" --work-dir "$1" --clean; }

echo "▶ Running vm-f2 harness safety tests..."

# 1. --clean must refuse dangerous / out-of-scope targets.
run_clean "/"          >/dev/null 2>&1 && fail "--clean must refuse /"
run_clean "$FAKEHOME"  >/dev/null 2>&1 && fail "--clean must refuse HOME"
run_clean "$FAKE"      >/dev/null 2>&1 && fail "--clean must refuse the repository root"
run_clean "$TMP"       >/dev/null 2>&1 && fail "--clean must refuse a parent of the repository"
mkdir -p "$TMP/notowned"
run_clean "$TMP/notowned" >/dev/null 2>&1 && fail "--clean must refuse a non-harness directory"

# 2. --clean removes harness-owned scratch: a marker-owned dir, and the
#    documented default <repo>/.vm-f2 (allowed even without a marker for legacy).
mkdir -p "$TMP/owned"; : > "$TMP/owned/.harness-owner"
run_clean "$TMP/owned" >/dev/null 2>&1 || fail "--clean should remove a marker-owned dir"
[ -e "$TMP/owned" ] && fail "--clean did not remove the marker-owned dir"

mkdir -p "$FAKE/.vm-f2"
run_clean "$FAKE/.vm-f2" >/dev/null 2>&1 || fail "--clean should remove the repo-root .vm-f2 dir"
[ -e "$FAKE/.vm-f2" ] && fail "--clean did not remove the repo-root .vm-f2 dir"

# 2b. --clean must REFUSE an external .vm-f2 that is neither marker-owned nor
#     the repo-root default (the previously-reported destructive gap).
mkdir -p "$TMP/victim/.vm-f2"; : > "$TMP/victim/.vm-f2/important.txt"
run_clean "$TMP/victim/.vm-f2" >/dev/null 2>&1 && fail "--clean must refuse an external unowned .vm-f2 dir"
[ -e "$TMP/victim/.vm-f2/important.txt" ] || fail "external unowned .vm-f2 was modified"

# 3. --dry-run is read-only and does not claim completion.
WD="$TMP/dry-work"; CD="$TMP/dry-cache"
out="$(env HOME="$FAKEHOME" XDG_CACHE_HOME="$CD" "$BASH_BIN" "$SCRIPT" --optional no --dry-run --work-dir "$WD" 2>&1)"
rc=$?
[ "$rc" -eq 0 ] || fail "dry-run exited $rc"
[ -e "$WD" ] && fail "dry-run created the work dir: $WD"
[ -e "$CD" ] && fail "dry-run created the cache dir: $CD"
case "$out" in *"DRY-RUN only"*) : ;; *) fail "dry-run did not print the dry-run notice" ;; esac
case "$out" in *"package-install check complete"*) fail "dry-run falsely printed completion wording" ;; esac

# 4. Derived optional tier is sourced from the installer (not a stale list).
grep -q 'OPTIONAL_PACKAGES' "$SCRIPT" || fail "harness no longer derives OPTIONAL_PACKAGES from source"

# 5. A normal run must NOT claim a pre-existing, non-empty, unowned work dir
#    (no marker written), and --clean then refuses it; unrelated data survives.
mkdir -p "$TMP/foreign"; printf 'keep me\n' > "$TMP/foreign/important.txt"
env HOME="$FAKEHOME" "$BASH_BIN" "$SCRIPT" --optional no --work-dir "$TMP/foreign" >/dev/null 2>&1 && fail "run must refuse a pre-existing non-empty unowned work dir"
[ -e "$TMP/foreign/.harness-owner" ] && fail "run wrongly stamped a marker on a foreign work dir"
run_clean "$TMP/foreign" >/dev/null 2>&1 && fail "--clean must refuse the foreign dir after a refused run"
[ -e "$TMP/foreign/important.txt" ] || fail "foreign important.txt was deleted"

# 6. Cloud image download + checksum verification (network-independent, fail-closed).
# Extract the real function from the harness and drive it with a stub curl.
sed -n '/^download_verified_image() {/,/^}/p' "$SRC" > "$TMP/fetch-func.sh"
[ -s "$TMP/fetch-func.sh" ] || fail "could not extract download_verified_image from harness"
# shellcheck source=/dev/null
. "$TMP/fetch-func.sh"

mkdir -p "$TMP/bin"
cat > "$TMP/bin/curl" <<'EOF'
#!/usr/bin/env bash
out=""; url=""
while [ "$#" -gt 0 ]; do
    case "$1" in
        -o) out="$2"; shift 2 ;;
        -*) shift ;;
        *) url="$1"; shift ;;
    esac
done
case "$url" in
    *.SHA256)
        case "${FAKE_CURL_SHA:-ok}" in
            fail) exit 22 ;;
            malformed) printf 'not-a-valid-checksum\n' > "$out"; exit 0 ;;
            mismatch) printf '%064d  x\n' 0 > "$out"; exit 0 ;;
            *) printf '%s  %s\n' "$FAKE_CURL_EXPECTED" "Arch-Linux-x86_64-cloudimg.qcow2" > "$out"; exit 0 ;;
        esac
        ;;
    *)
        if [ "${FAKE_CURL_IMAGE:-ok}" = fail ]; then exit 22; fi
        if [ -n "${FAKE_CURL_PAYLOAD_FILE:-}" ]; then cp "$FAKE_CURL_PAYLOAD_FILE" "$out"; else printf 'payload' > "$out"; fi
        exit 0 ;;
esac
EOF
chmod +x "$TMP/bin/curl"
PATH="$TMP/bin:$PATH"
export PATH

PAYLOAD="$TMP/image-payload"
printf 'deterministic-arch-image-payload' > "$PAYLOAD"
EXPECTED="$(sha256sum "$PAYLOAD" | awk '{print $1}')"
IMG_URL="https://example.invalid/Arch-Linux-x86_64-cloudimg.qcow2"
SHA_URL="https://example.invalid/Arch-Linux-x86_64-cloudimg.qcow2.SHA256"

DEST="$TMP/img-valid.qcow2"
FAKE_CURL_SHA=ok FAKE_CURL_EXPECTED="$EXPECTED" FAKE_CURL_PAYLOAD_FILE="$PAYLOAD" \
    download_verified_image "$IMG_URL" "$SHA_URL" "$DEST" \
    || fail "valid checksum case was rejected"
[ -f "$DEST" ] || fail "valid checksum case did not produce verified image"
cmp -s "$DEST" "$PAYLOAD" || fail "verified image payload mismatch"
[ -e "$DEST.part" ] && fail "valid case left partial image"
[ -e "$DEST.part.sha256" ] && fail "valid case left checksum file"

run_bad_case() {
    local name="$1" sha_mode="$2" img_mode="${3:-ok}"
    local dest="$TMP/img-$name.qcow2"
    if ( FAKE_CURL_SHA="$sha_mode" FAKE_CURL_IMAGE="$img_mode" \
           FAKE_CURL_EXPECTED="$EXPECTED" FAKE_CURL_PAYLOAD_FILE="$PAYLOAD" \
           download_verified_image "$IMG_URL" "$SHA_URL" "$dest" ) >/dev/null 2>&1; then
        fail "checksum case '$name' unexpectedly succeeded"
    fi
    [ -e "$dest" ] && fail "failed case '$name' left a verified image"
    [ -e "$dest.part" ] && fail "failed case '$name' left partial data"
    [ -e "$dest.part.sha256" ] && fail "failed case '$name' left checksum data"
    return 0
}
run_bad_case unavailable-checksum fail ok
run_bad_case malformed-checksum malformed ok
run_bad_case mismatched-checksum mismatch ok
run_bad_case image-download-failed ok fail

echo "  󰄬 Cloud image checksum cases (valid, unavailable, malformed, mismatch, image failure)."

echo "  󱁖 All vm-f2 harness safety tests passed."
