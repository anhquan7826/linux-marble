#!/bin/sh
# Build a minimal Arch Linux ARM (systemd) root filesystem for marble.
#
# Usage: sudo ./rootfs/build-arch.sh <target-dir>
#
# Environment:
#   ROOT_PASSWORD  root password (default: password)
#   ROOT_SSH=1     enable root SSH password login (requires a non-default ROOT_PASSWORD)
#   HOSTNAME       hostname (default: marble)
#   KDIR           built kernel tree for modules (default: linux-kernel-marble)
#   CROSS_COMPILE  toolchain prefix (default: .toolchain/bin/aarch64-none-linux-gnu-)
#   CACHE          download directory (default: .work/rootfs)
#   ALARM_BASE     Arch Linux ARM mirror (default: http://os.archlinuxarm.org/os)
#   FORCE=1        allow a non-empty target directory
set -eu

ROOTDIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TARGET=${1:-}
ROOT_PASSWORD=${ROOT_PASSWORD:-password}
ROOT_SSH=${ROOT_SSH:-0}
HOSTNAME=${HOSTNAME:-marble}
KDIR=${KDIR:-$ROOTDIR/linux-kernel-marble}
CROSS_COMPILE=${CROSS_COMPILE:-$ROOTDIR/.toolchain/bin/aarch64-none-linux-gnu-}
CACHE=${CACHE:-$ROOTDIR/.work/rootfs}
FORCE=${FORCE:-0}

ALARM_BASE=${ALARM_BASE:-http://os.archlinuxarm.org/os}
ALARM_TARBALL=ArchLinuxARM-aarch64-latest.tar.gz

die() { echo "ERROR: $*" >&2; exit 1; }
log() { echo "==> $*"; }

[ -n "$TARGET" ] || die "usage: $0 <target-dir>"
[ "$(id -u)" -eq 0 ] || die "must be run as root"
[ -d "$TARGET" ] || die "$TARGET is not a directory"
TARGET=$(CDPATH= cd -- "$TARGET" && pwd)
[ "$TARGET" != / ] || die "refusing to use / as target"

if [ "$FORCE" != 1 ] && [ -n "$(ls -A "$TARGET" | grep -vx lost+found || true)" ]; then
  die "$TARGET is not empty (set FORCE=1 to extract anyway)"
fi

case "$ROOT_SSH" in
  0) ;;
  1)
    case "$ROOT_PASSWORD" in
      password|*'
'*) die "ROOT_SSH=1 requires a non-default, single-line ROOT_PASSWORD" ;;
    esac
    command -v systemctl >/dev/null || die "ROOT_SSH=1 requires systemctl on the host"
    ;;
  *) die "ROOT_SSH must be 0 or 1" ;;
esac

log "Downloading $ALARM_TARBALL"
mkdir -p "$CACHE"
curl -fL --retry 3 -o "$CACHE/$ALARM_TARBALL.md5" "$ALARM_BASE/$ALARM_TARBALL.md5"
if [ -f "$CACHE/$ALARM_TARBALL" ] && (cd "$CACHE" && md5sum -c --status "$ALARM_TARBALL.md5"); then
  log "Using cached tarball"
else
  curl -fL --retry 3 -o "$CACHE/$ALARM_TARBALL" "$ALARM_BASE/$ALARM_TARBALL"
  (cd "$CACHE" && md5sum -c "$ALARM_TARBALL.md5") || die "checksum mismatch"
fi

log "Extracting to $TARGET"
tar -xpzf "$CACHE/$ALARM_TARBALL" -C "$TARGET" \
  --numeric-owner --xattrs --xattrs-include='*' --acls

log "Setting root password"
hash=$(printf '%s' "$ROOT_PASSWORD" | openssl passwd -6 -stdin)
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

if [ "$ROOT_SSH" = 1 ]; then
  [ -x "$TARGET/usr/bin/sshd" ] || die "OpenSSH is missing from the target root filesystem"
  log "Enabling root SSH password login"
  install -Dm644 /dev/stdin "$TARGET/etc/ssh/sshd_config.d/00-marble-root.conf" <<'EOF'
PermitRootLogin yes
PasswordAuthentication yes
AllowUsers root
EOF
  systemctl --root="$TARGET" enable sshd.service
fi

sync
log "Done. Root filesystem UUID: ${root_uuid:-unknown}"
echo "On first boot, initialize pacman:"
echo "  pacman-key --init && pacman-key --populate archlinuxarm"
