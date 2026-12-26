#!/usr/bin/env bash
# ==============================================================================
# §F2 VM HARNESS — host-side KVM/QEMU clean-base installer test
#
# Provisions a CLEAN Arch Linux cloud VM, copies this repo in, runs
# installer module 00 (00-dependencies.sh — the part TASK-012 changed) with the
# optional tier ON and/or OFF, and verifies the resulting package state.
#
# This exercises the automatable core of §F2 (clean-base package install +
# tiers) ONLY — it does NOT deploy dotfiles or configure a graphical session,
# so graphical/audio/Bluetooth must be validated on real hardware instead.
#
# MUST RUN ON THE HOST: needs /dev/kvm, network (downloads the Arch cloud image),
# qemu, cloud-init tooling. It is NOT runnable inside the agent sandbox.
#
# Usage:
#   tests/vm-f2-provision.sh --optional no|yes|both [options]
#
# Options:
#   --optional MODE   no | yes | both   (default: no — the lean path is critical)
#   --work-dir DIR    scratch dir for images/disks/logs (default: ./.vm-f2)
#   --memory SIZE     guest RAM, e.g. 6G (default: 6G)
#   --cpus N          guest vCPUs (default: 4)
#   --disk-size SIZE  overlay disk size (default: 30G)
#   --ssh-port PORT   host->guest SSH forward (default: 2222)
#   --display MODE    none | gtk | sdl | vnc   (default: none; gtk = attach a console window)
#   --audio BACKEND   pipewire | pa | alsa | none   (default: pipewire)
#   --keep            leave the VM running on success (package-only; no GUI session)
#   --twice           re-run module 00 a second time to prove idempotency
#                     ("distro already has it" — second pass should skip, not fail)
#   --clean           wipe --work-dir first, then exit
#   --dry-run         print the QEMU command + steps without executing
#   -h, --help        show this help
#
# Requirement: run as a user in the `kvm` group (or root). Nothing is installed
# on the host; only $WORK_DIR and the image cache are written.
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# --- defaults -----------------------------------------------------------------
OPTIONAL="no"
WORK_DIR="$REPO_ROOT/.vm-f2"
MEM="6G"
CPUS="4"
DISK_SIZE="30G"
SSH_PORT="2222"
DISPLAY_MODE="none"
AUDIO_BACKEND="pipewire"
KEEP=0
CLEAN=0
DRY=0
TWICE=0
CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/arch-cloudimg"
IMAGE_URL="https://geo.mirror.pkgbuild.com/images/latest/Arch-Linux-x86_64-cloudimg.qcow2"
# Arch publishes the checksum sidecar with an UPPERCASE .SHA256 suffix (the
# lowercase URL returns HTTP 404). Same basename => same image/checksum pair;
# a rolling update between fetches fails closed on mismatch.
IMAGE_SHA_URL="$IMAGE_URL.SHA256"
GUEST_USER="tester"

# CORE packages that must be present after module 00
CORE_EXPECT=(hyprland waybar mako rofi kitty thunar pipewire wireplumber bluez gtk3 ffmpeg)
# Optional tier expectations are derived from the installer source (see below).

die()  { echo "󰅙 $*" >&2; exit 1; }
info() { echo "▶ $*"    ; }
okay() { echo "  󰄬 $*" ; }

# download_verified_image <url> <sha_url> <dest>
# Fail-closed: downloads to <dest>.part, fetches the checksum sidecar, requires a
# well-formed 64-hex SHA-256 that matches the payload, and only then atomically
# promotes the file to <dest>. Any failure removes the partial/unverified files.
download_verified_image() {
    local url="$1" sha_url="$2" dest="$3"
    local part="${dest}.part"
    local sha_file="${part}.sha256"
    local expected actual
    rm -f "$part" "$sha_file"
    if ! curl -fL "$url" -o "$part"; then
        rm -f "$part" "$sha_file"
        echo "cloud image download failed" >&2
        return 1
    fi
    if ! curl -fsSL "$sha_url" -o "$sha_file"; then
        rm -f "$part" "$sha_file"
        echo "could not fetch cloud image checksum — refusing to use an unverified image" >&2
        return 1
    fi
    expected="$(awk 'NR==1{print $1}' "$sha_file" 2>/dev/null)"
    actual="$(sha256sum "$part" | awk '{print $1}')"
    if [[ ! "$expected" =~ ^[0-9a-fA-F]{64}$ ]] || [[ -z "$actual" ]] || [[ "${expected,,}" != "${actual,,}" ]]; then
        rm -f "$part" "$sha_file"
        echo "cloud image checksum missing/malformed/mismatched — refusing to use it" >&2
        return 1
    fi
    rm -f "$sha_file"
    mv "$part" "$dest"
    return 0
}

# Derive the optional tier from the installer source (single source of truth),
# so this harness can never drift from the declared OPTIONAL_PACKAGES list.
DEPS_FILE="$REPO_ROOT/installer/modules/00-dependencies.sh"
parse_pkg_array() {
    local file="$1" name="$2"
    awk -v name="$name" '
        index($0, name "=(") == 1 { inarr = 1; next }
        inarr && /^\)/ { inarr = 0 }
        inarr {
            line = $0; sub(/#.*/, "", line)
            while (match(line, /"[^"]+"/)) {
                print substr(line, RSTART + 1, RLENGTH - 2)
                line = substr(line, RSTART + RLENGTH)
            }
        }
    ' "$file"
}
OPTIONAL_EXPECT=()
while IFS= read -r _p; do
    if [ -n "$_p" ]; then OPTIONAL_EXPECT+=("$_p"); fi
done < <(parse_pkg_array "$DEPS_FILE" OPTIONAL_PACKAGES)
[ "${#OPTIONAL_EXPECT[@]}" -gt 0 ] || die "could not parse OPTIONAL_PACKAGES from $DEPS_FILE"

# Global QEMU lifecycle so a failure/exit never leaks a VM unless --keep.
QEMU_PID=""
KEEP_RUNNING=0
cleanup() { if [ -n "${QEMU_PID:-}" ] && [ "${KEEP_RUNNING:-0}" != 1 ]; then kill "$QEMU_PID" 2>/dev/null || true; fi; }
trap cleanup EXIT

usage() { sed -n '2,45p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0; }

# --- arg parse ----------------------------------------------------------------
while [ $# -gt 0 ]; do
    case "$1" in
        --optional)   OPTIONAL="${2:?}"; shift 2 ;;
        --work-dir)   WORK_DIR="${2:?}"; shift 2 ;;
        --memory)     MEM="${2:?}"; shift 2 ;;
        --cpus)       CPUS="${2:?}"; shift 2 ;;
        --disk-size)  DISK_SIZE="${2:?}"; shift 2 ;;
        --ssh-port)   SSH_PORT="${2:?}"; shift 2 ;;
        --display)    DISPLAY_MODE="${2:?}"; shift 2 ;;
        --audio)      AUDIO_BACKEND="${2:?}"; shift 2 ;;
        --keep)       KEEP=1; shift ;;
        --twice)      TWICE=1; shift ;;
        --clean)      CLEAN=1; shift ;;
        --dry-run)    DRY=1; shift ;;
        -h|--help)    usage ;;
        *) die "unknown option: $1 (see --help)" ;;
    esac
done

case "$OPTIONAL" in no|yes|both) ;; *) die "--optional must be no|yes|both";; esac
case "$DISPLAY_MODE" in none|gtk|sdl|vnc) ;; *) die "--display must be none|gtk|sdl|vnc";; esac

# --- --clean: constrained, harness-owned scratch only -------------------------
if [ "$CLEAN" = 1 ]; then
    target="$(realpath -m -- "$WORK_DIR")"
    home_r="$(realpath -m -- "$HOME")"
    repo_r="$(realpath -m -- "$REPO_ROOT")"
    [ "$target" = "/" ]      && die "--clean refuses to remove '/'"
    [ "$target" = "$home_r" ] && die "--clean refuses to remove HOME ($target)"
    [ "$target" = "$repo_r" ] && die "--clean refuses to remove the repository root ($target)"
    case "$repo_r/" in "$target"/*) die "--clean refuses '$target': it is a parent of the repository" ;; esac
    case "$home_r/" in "$target"/*) die "--clean refuses '$target': it is a parent of HOME" ;; esac
    if [ -e "$target" ] && [ ! -f "$target/.harness-owner" ] && [ "$target" != "$repo_r/.vm-f2" ]; then
        die "--clean refuses '$target': not a harness-owned scratch dir (need a .harness-owner marker, or be the repo-root .vm-f2)"
    fi
    if [ ! -e "$target" ]; then
        info "Nothing to clean at $target"
        exit 0
    fi
    info "Cleaning harness scratch: $target"
    [ "$DRY" = 1 ] && { echo "rm -rf $target"; exit 0; }
    rm -rf -- "$target"
    okay "Removed $target"
    exit 0
fi

# --- validate the work dir BEFORE creating/marking anything -------------------
# Never claim (stamp a marker on) a pre-existing, non-empty dir we do not own.
# Accept only: a new/empty dir, a harness-owned dir (.harness-owner), or the
# default <repo>/.vm-f2. This runs before qemu is required, so --clean can never
# later delete unrelated data that a run merely happened to sit next to.
work_r="$(realpath -m -- "$WORK_DIR")"
default_work_r="$(realpath -m -- "$REPO_ROOT")/.vm-f2"
if [ -d "$work_r" ] && [ ! -f "$work_r/.harness-owner" ] && [ "$work_r" != "$default_work_r" ] && [ -n "$(ls -A -- "$work_r" 2>/dev/null || true)" ]; then
    die "refusing to use a pre-existing, non-empty, unowned work dir: $work_r (use an empty dir, a harness-owned dir, or the default repo-root .vm-f2)"
fi

# --- host prerequisites (relaxed under --dry-run: it only prints a plan) ------
need() {
    command -v "$1" >/dev/null 2>&1 && return 0
    if [ "$DRY" = 1 ]; then info "[dry-run] would require '$1'"; return 0; fi
    die "missing '$1' — install it first (e.g. sudo pacman -S $2)"
}
need qemu-system-x86_64 "qemu-full"
need qemu-img "qemu-img"
need ssh "openssh"
need ssh-keygen "openssh"
need curl "curl"
if [ ! -e /dev/kvm ]; then
    if [ "$DRY" = 1 ]; then info "[dry-run] /dev/kvm not present (required for a real run)"; else die "/dev/kvm not present — enable KVM (AMD-V/SVM) and add yourself to the 'kvm' group"; fi
fi

SEED_TOOL=""
if command -v cloud-localds >/dev/null 2>&1; then SEED_TOOL="cloud-localds"
elif command -v genisoimage >/dev/null 2>&1; then SEED_TOOL="genisoimage"
elif command -v xorriso >/dev/null 2>&1; then SEED_TOOL="xorriso"
elif [ "$DRY" = 1 ]; then SEED_TOOL="cloud-localds"
else die "need cloud-localds (cloud-utils) or genisoimage or xorriso for the cloud-init seed"; fi

# --- OVMF (UEFI) firmware -----------------------------------------------------
OVMF_CODE=""; OVMF_VARS_SYS=""
for c in /usr/share/edk2/x64/OVMF_CODE.4m.fd /usr/share/edk2-ovmf/x64/OVMF_CODE.fd /usr/share/OVMF/OVMF_CODE.fd; do
    [ -f "$c" ] && { OVMF_CODE="$c"; break; }
done
for v in /usr/share/edk2/x64/OVMF_VARS.4m.fd /usr/share/edk2-ovmf/x64/OVMF_VARS.fd /usr/share/OVMF/OVMF_VARS.fd; do
    [ -f "$v" ] && { OVMF_VARS_SYS="$v"; break; }
done
if [ -z "$OVMF_CODE" ] || [ -z "$OVMF_VARS_SYS" ]; then
    if [ "$DRY" = 1 ]; then
        info "[dry-run] OVMF firmware not found (required for a real run)"
        OVMF_CODE="${OVMF_CODE:-/usr/share/edk2/x64/OVMF_CODE.4m.fd}"
        OVMF_VARS_SYS="${OVMF_VARS_SYS:-/usr/share/edk2/x64/OVMF_VARS.4m.fd}"
    else
        die "OVMF firmware not found — install 'edk2-ovmf'"
    fi
fi

# --- cloud image (downloaded once; integrity is REQUIRED) ----------------------
# Never create work/cache dirs or download anything under --dry-run.
BASE_IMG="$CACHE_DIR/Arch-Linux-x86_64-cloudimg.qcow2"
if [ "$DRY" != 1 ]; then
    mkdir -p "$WORK_DIR" "$CACHE_DIR"
    : > "$WORK_DIR/.harness-owner"
fi
if [ ! -f "$BASE_IMG" ]; then
    info "Downloading Arch cloud image (~400MB) to $BASE_IMG"
    if [ "$DRY" = 1 ]; then
        echo "curl -fL $IMAGE_URL -o $BASE_IMG"
        echo "curl -fL $IMAGE_SHA_URL -o $BASE_IMG.part.sha256   # checksum is REQUIRED (fail-closed)"
    else
        download_verified_image "$IMAGE_URL" "$IMAGE_SHA_URL" "$BASE_IMG" \
            || die "cloud image could not be verified — refusing to use an unverified image"
        okay "cloud image downloaded and checksum-verified"
    fi
fi

# --- shared SSH key -----------------------------------------------------------
KEY="$WORK_DIR/id_ed25519"
if [ ! -f "$KEY" ]; then
    info "Generating ephemeral SSH key"
    [ "$DRY" = 1 ] || ssh-keygen -t ed25519 -N '' -f "$KEY" -q
fi
PUBKEY="$(cat "$KEY.pub" 2>/dev/null || echo '<pubkey>')"

# --- helpers ------------------------------------------------------------------
SSH_OPTS=(-p "$SSH_PORT" -i "$KEY" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=5 -o LogLevel=ERROR)
gs() { ssh "${SSH_OPTS[@]}" "$GUEST_USER@127.0.0.1" "$@"; }

wait_ssh() {
    local pid="$1" timeout="${2:-300}" i=0
    info "Waiting for guest SSH on 127.0.0.1:$SSH_PORT (up to ${timeout}s)"
    while [ "$i" -lt "$timeout" ]; do
        if ! kill -0 "$pid" 2>/dev/null; then
            die "QEMU exited early — see $RUN_DIR/console.log and $RUN_DIR/serial.log"
        fi
        if gs true >/dev/null 2>&1; then okay "SSH is up (${i}s)"; return 0; fi
        if [ "$i" -gt 0 ] && [ $((i % 20)) -eq 0 ]; then info "  …still waiting (${i}s)"; fi
        sleep 2; i=$((i+2))
    done
    echo "  --- diagnostic: last SSH attempt ---" >&2
    gs true 2>&1 | sed 's/^/    /' >&2 || true
    echo "  --- guest serial tail ($RUN_DIR/serial.log) ---" >&2
    tail -n 25 "$RUN_DIR/serial.log" 2>/dev/null | sed 's/^/    /' >&2 || echo "    (no serial log captured)" >&2
    die "guest SSH did not come up within ${timeout}s"
}

verify() {
    local mode="$1" fail=0 pkg
    info "Verifying packages (optional=$mode)"
    for pkg in "${CORE_EXPECT[@]}"; do
        if gs "pacman -Q $pkg >/dev/null 2>&1"; then okay "core present: $pkg"; else echo "  󰅙 core MISSING: $pkg" >&2; fail=1; fi
    done
    for pkg in "${OPTIONAL_EXPECT[@]}"; do
        if gs "pacman -Q $pkg >/dev/null 2>&1"; then
            [ "$mode" = "yes" ] && okay "optional present: $pkg" || { echo "  󰅙 optional UNEXPECTEDLY present (lean run): $pkg" >&2; fail=1; }
        else
            [ "$mode" = "no" ] && okay "optional absent: $pkg" || { echo "  󰅙 optional MISSING (requested yes): $pkg" >&2; fail=1; }
        fi
    done
    return "$fail"
}

run_one() {
    local mode="$1"
    RUN_DIR="$WORK_DIR/run-$mode"
    local disk="$RUN_DIR/disk.qcow2" seed="$RUN_DIR/seed.iso" vars="$RUN_DIR/OVMF_VARS.fd"
    local userdata="$RUN_DIR/user-data" metadata="$RUN_DIR/meta-data"
    local console="$RUN_DIR/console.log" report="$WORK_DIR/report-$mode.log"
    [ "$DRY" = 1 ] || mkdir -p "$RUN_DIR"

    # audio + video devices (quote args containing commas so ShellCheck's
    # SC2054 doesn't mistake an in-argument comma for an array separator)
    local -a audio_args=() video_args=()
    case "$AUDIO_BACKEND" in
        pipewire) audio_args=(-audiodev "pipewire,id=snd0") ;;
        pa)       audio_args=(-audiodev "pa,id=snd0") ;;
        alsa)     audio_args=(-audiodev "alsa,id=snd0") ;;
        none)     audio_args=() ;;
    esac
    if [ "$AUDIO_BACKEND" != none ]; then
        audio_args+=(-device intel-hda -device "hda-duplex,audiodev=snd0")
    fi
    if [ "$DISPLAY_MODE" = none ]; then
        video_args=(-display none -device virtio-gpu-pci)
    else
        video_args=(-display "${DISPLAY_MODE},gl=on" -device virtio-gpu-gl-pci)
    fi

    local -a qemu=(
        qemu-system-x86_64
        -enable-kvm -machine "q35,accel=kvm" -cpu host
        -m "$MEM" -smp "$CPUS"
        -drive "if=pflash,format=raw,readonly=on,file=$OVMF_CODE"
        -drive "if=pflash,format=raw,file=$vars"
        -drive "file=$disk,if=virtio,format=qcow2"
        -drive "file=$seed,if=virtio,format=raw,readonly=on"
        -serial "file:$RUN_DIR/serial.log"
        "${video_args[@]}"
        "${audio_args[@]}"
        -netdev "user,id=net0,hostfwd=tcp:127.0.0.1:${SSH_PORT}-:22"
        -device "virtio-net-pci,netdev=net0"
        -name "dotfiles-f2-$mode"
    )

    # Dry run: print the plan only — never touch the filesystem or require the image.
    if [ "$DRY" = 1 ]; then
        info "[dry-run] optional=$mode -> $RUN_DIR"
        echo "  base image : $BASE_IMG (must exist for a real run)"
        echo "  qemu-img create -f qcow2 -F qcow2 -b $BASE_IMG $disk $DISK_SIZE"
        echo "  seed ($SEED_TOOL): $seed"
        echo "  ${qemu[*]}"
        return 0
    fi

    # cloud-init identity + NOPASSWD sudo + sshd
    cat > "$userdata" <<EOF
#cloud-config
users:
  - name: $GUEST_USER
    sudo: ALL=(ALL) NOPASSWD:ALL
    shell: /bin/bash
    ssh_authorized_keys:
      - $PUBKEY
ssh_pwauth: false
runcmd:
  - systemctl enable --now sshd.service
EOF
    printf 'instance-id: f2-%s\nlocal-hostname: f2-%s\n' "$mode" "$mode" > "$metadata"

    # overlay disk + firmware vars (clear any prior run's artifacts for a clean re-run)
    rm -f "$disk" "$seed" "$vars"
    qemu-img create -f qcow2 -F qcow2 -b "$BASE_IMG" "$disk" "$DISK_SIZE" >/dev/null
    cp "$OVMF_VARS_SYS" "$vars"

    # seed iso
    if [ "$SEED_TOOL" = cloud-localds ]; then cloud-localds "$seed" "$userdata" "$metadata"
    elif [ "$SEED_TOOL" = genisoimage ]; then genisoimage -quiet -output "$seed" -volid cidata -joliet -rock "$userdata" "$metadata"
    else xorriso -as mkisofs -quiet -output "$seed" -volid cidata -joliet -rock "$userdata" "$metadata"; fi

    info "QEMU (optional=$mode): ${qemu[*]}"
    "${qemu[@]}" >"$console" 2>&1 &
    local pid=$!
    QEMU_PID=$pid

    wait_ssh "$pid"
    # clean base: prerequisites for the module + AUR bootstrap
    info "Installing guest prerequisites (base-devel git gum)"
    gs "sudo pacman -Syu --needed --noconfirm base-devel git gum" >"$RUN_DIR/prereq.log" 2>&1 || die "failed to install guest prerequisites (see $RUN_DIR/prereq.log)"

    info "Copying repo into guest"
    ( cd "$REPO_ROOT" && tar -czf - --exclude=.git --exclude=hosts --exclude=.vm-f2 . ) \
        | gs "mkdir -p ~/dotfiles && tar -C ~/dotfiles -xzf -"

    info "Running module 00-dependencies.sh (DOTFILES_INSTALL_OPTIONAL=$mode)"
    set +e
    gs "env INSTALLER_DIR=\$HOME/dotfiles/installer DOTFILES_DIR=\$HOME/dotfiles DOTFILES_INSTALL_OPTIONAL=$mode DOTFILES_AUR_HELPER=yay bash \$HOME/dotfiles/installer/modules/00-dependencies.sh" \
        >"$report" 2>&1
    local rc=$?
    set -e
    if [ "$rc" -ne 0 ]; then
        echo "  󰅙 module 00 failed (exit $rc)" >&2
        tail -n 40 "$report" >&2
        die "installer module failed — full log: $report"
    fi
    okay "module 00 finished (log: $report)"

    if ! verify "$mode" 2>&1 | tee "$RUN_DIR/verify-$mode.log"; then
        echo "FAIL optional=$mode $(date -Is)" >> "$WORK_DIR/status.txt"
        die "package verification FAILED for optional=$mode (see $RUN_DIR/verify-$mode.log)"
    fi
    okay "verification passed for optional=$mode"
    echo "PASS optional=$mode $(date -Is)" >> "$WORK_DIR/status.txt"

    # --- Idempotency pass (--twice): an already-populated system must no-op -----
    if [ "$TWICE" = 1 ]; then
        info "Idempotency pass: re-running module 00 (packages already installed)"
        set +e
        gs "env INSTALLER_DIR=\$HOME/dotfiles/installer DOTFILES_DIR=\$HOME/dotfiles DOTFILES_INSTALL_OPTIONAL=$mode DOTFILES_AUR_HELPER=yay bash \$HOME/dotfiles/installer/modules/00-dependencies.sh" \
            >"$RUN_DIR/report-$mode-2nd.log" 2>&1
        local rc2=$?
        set -e
        [ "$rc2" -eq 0 ] || die "second run FAILED (exit $rc2) — installer is not idempotent; see $RUN_DIR/report-$mode-2nd.log"
        okay "idempotency pass succeeded (second run exited 0)"
    fi

    if [ "$KEEP" = 1 ]; then
        KEEP_RUNNING=1
        info "Leaving VM running (pid $pid) for manual GUI checks. SSH: ssh -p $SSH_PORT -i $KEY $GUEST_USER@127.0.0.1"
    else
        info "Shutting down guest"
        gs "sudo poweroff" >/dev/null 2>&1 || true
        sleep 3
        kill "$pid" 2>/dev/null || true
        QEMU_PID=""
    fi
}

# --- main ---------------------------------------------------------------------
info "Repo: $REPO_ROOT"
info "Work dir: $WORK_DIR"
case "$OPTIONAL" in
    no)   run_one no ;;
    yes)  run_one yes ;;
    both) run_one no; run_one yes ;;
esac

if [ "$DRY" = 1 ]; then
    echo ""
    echo "󰂓 DRY-RUN only: printed the plan above. No directories were created and NO VM/test was run."
    exit 0
fi

echo ""
okay "§F2 automated package-install check complete (requested tier(s))."
echo "  Scope: clean-base PACKAGE INSTALL + tier presence ONLY."
echo "  This harness does NOT deploy dotfiles or configure a graphical session, so it"
echo "  cannot validate Hyprland/Waybar/Mako/audio/Bluetooth. Validate those on real"
echo "  hardware using the §F2 checklist (.ai/tasks/archive/TASK-013-F2-checklist.md)."
