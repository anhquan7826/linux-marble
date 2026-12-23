#!/bin/sh
# Build a minimal Debian 13 (trixie) arm64 root filesystem for marble.
#
# Usage: sudo ./rootfs/build-debian.sh <target-dir>
#
# Environment:
#   ROOT_PASSWORD   root password (default: password)
#   HOSTNAME        hostname (default: marble)
#   KDIR            built kernel tree for modules (default: linux-kernel-marble)
#   CROSS_COMPILE   toolchain prefix (default: .toolchain/bin/aarch64-none-linux-gnu-)
#   DEBIAN_RELEASE  Debian suite (default: trixie)
#   DEBIAN_MIRROR   Debian mirror (default: https://deb.debian.org/debian)
#   FORCE=1         allow a non-empty target directory
set -eu

ROOTDIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TARGET=${1:-}
ROOT_PASSWORD=${ROOT_PASSWORD:-password}
HOSTNAME=${HOSTNAME:-marble}
KDIR=${KDIR:-$ROOTDIR/linux-kernel-marble}
CROSS_COMPILE=${CROSS_COMPILE:-$ROOTDIR/.toolchain/bin/aarch64-none-linux-gnu-}
DEBIAN_RELEASE=${DEBIAN_RELEASE:-trixie}
DEBIAN_MIRROR=${DEBIAN_MIRROR:-https://deb.debian.org/debian}
FORCE=${FORCE:-0}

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
command -v debootstrap >/dev/null 2>&1 || die "debootstrap is required on the host"
command -v chroot >/dev/null 2>&1 || die "chroot is required on the host"
command -v openssl >/dev/null 2>&1 || die "openssl is required on the host"
check_aarch64_emulation
[ -d "$TARGET" ] || die "$TARGET is not a directory"
TARGET=$(CDPATH= cd -- "$TARGET" && pwd)
[ "$TARGET" != / ] || die "refusing to use / as target"

if [ "$FORCE" != 1 ] && [ -n "$(find "$TARGET" -mindepth 1 -maxdepth 1 ! -name lost+found -print -quit)" ]; then
  die "$TARGET is not empty (set FORCE=1 to install anyway)"
fi

log "Creating Debian $DEBIAN_RELEASE arm64 base system in $TARGET"
debootstrap \
  --arch=arm64 \
  --foreign \
  --variant=minbase \
  --include=systemd-sysv,udev,kmod,systemd-timesyncd,ca-certificates,iproute2,iputils-ping,openssh-server,sudo,vim-tiny \
  "$DEBIAN_RELEASE" "$TARGET" "$DEBIAN_MIRROR"

log "Running Debian second-stage bootstrap"
chroot "$TARGET" /debootstrap/debootstrap --second-stage

log "Setting root password"
hash=$(printf '%s' "$ROOT_PASSWORD" | openssl passwd -6 -stdin)
if ! grep -q '^root:' "$TARGET/etc/shadow"; then
  die "root account not found in $TARGET/etc/shadow"
fi
sed -i "s|^root:[^:]*:|root:$hash:|" "$TARGET/etc/shadow"

log "Setting hostname to $HOSTNAME"
echo "$HOSTNAME" > "$TARGET/etc/hostname"

root_uuid=
if [ "$(findmnt -no TARGET --target "$TARGET" 2>/dev/null)" = "$TARGET" ]; then
  root_uuid=$(blkid -s UUID -o value "$(findmnt -no SOURCE --target "$TARGET")" 2>/dev/null || true)
fi
esp_dev=$(blkid -L ESP 2>/dev/null || true)
esp_uuid=
[ -n "$esp_dev" ] && esp_uuid=$(blkid -s UUID -o value "$esp_dev" 2>/dev/null || true)

log "Writing /etc/fstab"
{
  echo "# <file system> <dir> <type> <options> <dump> <pass>"
  if [ -n "$root_uuid" ]; then
    echo "UUID=$root_uuid / ext4 rw,relatime 0 1"
  fi
  if [ -n "$esp_uuid" ]; then
    echo "UUID=$esp_uuid /efi vfat rw,relatime,fmask=0022,dmask=0022,nofail 0 2"
  fi
} > "$TARGET/etc/fstab"
mkdir -p "$TARGET/efi"

if [ -f "$KDIR/include/config/kernel.release" ] && [ -f "$KDIR/modules.order" ]; then
  log "Installing kernel modules $(cat "$KDIR/include/config/kernel.release")"
  make -C "$KDIR" ARCH=arm64 CROSS_COMPILE="$CROSS_COMPILE" \
    INSTALL_MOD_PATH="$TARGET" INSTALL_MOD_STRIP=1 modules_install
else
  log "Kernel not built in $KDIR, skipping modules"
fi

sync
log "Done. Root filesystem UUID: ${root_uuid:-unknown}"
