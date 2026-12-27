#!/bin/sh
# Build a minimal Fedora aarch64 root filesystem for marble.
#
# Usage: sudo ./rootfs/build-fedora.sh <target-dir>
#
# Environment:
#   ROOT_PASSWORD      root password (default: password)
#   HOSTNAME           hostname (default: marble)
#   KDIR               built kernel tree for modules (default: linux-kernel-marble)
#   CROSS_COMPILE      toolchain prefix (default: .toolchain/bin/aarch64-none-linux-gnu-)
#   FEDORA_RELEASEVER  Fedora release (default: 45)
#   FORCE=1            allow a non-empty target directory
set -eu

ROOTDIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TARGET=${1:-}
ROOT_PASSWORD=${ROOT_PASSWORD:-password}
HOSTNAME=${HOSTNAME:-marble}
KDIR=${KDIR:-$ROOTDIR/linux-kernel-marble}
CROSS_COMPILE=${CROSS_COMPILE:-$ROOTDIR/.toolchain/bin/aarch64-none-linux-gnu-}
FEDORA_RELEASEVER=${FEDORA_RELEASEVER:-45}
FORCE=${FORCE:-0}

# Change your UUID here
root_uuid=sample
esp_uuid=sample

die() { echo "ERROR: $*" >&2; exit 1; }
log() { echo "==> $*"; }

check_aarch64_emulation() {
  case "$(uname -m)" in
    aarch64|arm64) return 0 ;;
  esac

  binfmt_dir=/proc/sys/fs/binfmt_misc
  if [ -r "$binfmt_dir/status" ] && grep -q '^enabled' "$binfmt_dir/status"; then
    for rule in "$binfmt_dir"/*; do
      [ -f "$rule" ] || continue
      case "$rule" in
        */register|*/status) continue ;;
      esac
      if grep -Eq '^interpreter .*qemu-aarch64(-static)?$' "$rule" &&
        grep -Eq '^flags:.*F' "$rule"; then
        return 0
      fi
    done
  fi

  die "AArch64 binfmt_misc emulation with the F (fix-binary) flag is required; register qemu-aarch64 before bootstrapping"
}

[ -n "$TARGET" ] || die "usage: $0 <target-dir>"
[ "$(id -u)" -eq 0 ] || die "must be run as root"
command -v dnf >/dev/null 2>&1 || die "dnf is required on the host"
command -v openssl >/dev/null 2>&1 || die "openssl is required on the host"
check_aarch64_emulation
[ -d "$TARGET" ] || die "$TARGET is not a directory"
TARGET=$(CDPATH= cd -- "$TARGET" && pwd)
[ "$TARGET" != / ] || die "refusing to use / as target"

if [ "$FORCE" != 1 ] && [ -n "$(find "$TARGET" -mindepth 1 -maxdepth 1 ! -name lost+found -print -quit)" ]; then
  die "$TARGET is not empty (set FORCE=1 to install anyway)"
fi

REPO_DIR=$(mktemp -d)
trap 'rm -rf "$REPO_DIR"' EXIT HUP INT TERM
cat > "$REPO_DIR/fedora.repo" <<'EOF'
[fedora]
name=Fedora $releasever - $basearch
metalink=https://mirrors.fedoraproject.org/metalink?repo=fedora-$releasever&arch=$basearch
enabled=1
gpgcheck=1
gpgkey=https://fedoraproject.org/fedora.gpg

[updates]
name=Fedora $releasever - $basearch - Updates
metalink=https://mirrors.fedoraproject.org/metalink?repo=updates-released-f$releasever&arch=$basearch
enabled=1
gpgcheck=1
gpgkey=https://fedoraproject.org/fedora.gpg
EOF

log "Installing Fedora $FEDORA_RELEASEVER aarch64 core system to $TARGET"
dnf -y \
  --installroot="$TARGET" \
  --releasever="$FEDORA_RELEASEVER" \
  --forcearch=aarch64 \
  --setopt="reposdir=$REPO_DIR" \
  --setopt=install_weak_deps=False \
  install @core feedbackd libcamera libcamera-ipa

log "Setting root password"
hash=$(printf '%s' "$ROOT_PASSWORD" | openssl passwd -6 -stdin)
if ! grep -q '^root:' "$TARGET/etc/shadow"; then
  die "root account not found in $TARGET/etc/shadow"
fi
sed -i "s|^root:[^:]*:|root:$hash:|" "$TARGET/etc/shadow"

log "Setting hostname to $HOSTNAME"
echo "$HOSTNAME" > "$TARGET/etc/hostname"

log "Writing /etc/fstab"
{
  echo "# <file system> <dir> <type> <options> <dump> <pass>"
  if [ -n "$root_uuid" ]; then
    echo "UUID=$root_uuid / ext4 rw,relatime 0 1"
  fi
  if [ -n "$esp_uuid" ]; then
    echo "UUID=$esp_uuid /efi vfat rw,relatime,fmask=0022,dmask=0022,nofail 0 2"
  fi
  echo "/dev/disk/by-partlabel/persist /mnt/vendor/persist ext4 rw,nosuid,nodev,nofail 0 2"
} > "$TARGET/etc/fstab"
mkdir -p "$TARGET/efi"
mkdir -p "$TARGET/mnt/vendor/persist"

if [ -f "$KDIR/include/config/kernel.release" ] && [ -f "$KDIR/modules.order" ]; then
  log "Installing kernel modules $(cat "$KDIR/include/config/kernel.release")"
  make -C "$KDIR" \
    INSTALL_MOD_PATH="$TARGET" INSTALL_MOD_STRIP=1 modules_install
else
  log "Kernel not built in $KDIR, skipping modules"
fi

sync
log "Done. Root filesystem UUID: ${root_uuid:-unknown}"
