#!/bin/sh
# Build a complete Arch Linux ARM console system for marble.
#
# Usage: sudo ./rootfs/build-arch.sh <target-dir>
#
# Environment:
#   ROOT_PASSWORD  root password (default: password; local login only)
#   ROOT_SSH=1     enable root SSH password login (requires a non-default ROOT_PASSWORD)
#   HOSTNAME       hostname (default: marble)
#   KDIR           built kernel tree for modules (default: linux-kernel-marble)
#   CROSS_COMPILE  toolchain prefix (default: .toolchain/bin/aarch64-none-linux-gnu-)
#   CACHE          download directory (default: .work/rootfs)
#   ALARM_MIRROR   package server (default: http://mirror.archlinuxarm.org)
#   ALARM_BASE     image download directory (default: http://os.archlinuxarm.org/os)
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

ALARM_MIRROR=${ALARM_MIRROR:-http://mirror.archlinuxarm.org}
ALARM_BASE=${ALARM_BASE:-http://os.archlinuxarm.org/os}
ALARM_TARBALL=ArchLinuxARM-aarch64-latest.tar.gz
ALARM_SIGNER=68B3537F39A313B3E574D06777193F152BDBE6A6
ALARM_KEYS=https://raw.githubusercontent.com/archlinuxarm/archlinuxarm-keyring/master/archlinuxarm.gpg

die() { echo "ERROR: $*" >&2; exit 1; }
log() { echo "==> $*"; }

[ "$#" -eq 1 ] && [ -n "$TARGET" ] || die "usage: $0 <target-dir>"
[ "$(id -u)" -eq 0 ] || die "must be run as root"
[ -d "$TARGET" ] || die "$TARGET is not a directory"
TARGET=$(CDPATH= cd -- "$TARGET" && pwd -P)
[ "$TARGET" != / ] || die "refusing to use / as target"

if [ "$FORCE" != 1 ]; then
  entry=$(find "$TARGET" -mindepth 1 -maxdepth 1 ! -name lost+found -print -quit)
  [ -z "$entry" ] || die "$TARGET is not empty (set FORCE=1 to extract anyway)"
fi

case "$ROOT_PASSWORD" in
  *'
'*) die "ROOT_PASSWORD must be a single line" ;;
esac
case "$ROOT_SSH" in
  0) ;;
  1) [ "$ROOT_PASSWORD" != password ] || die "ROOT_SSH=1 requires a non-default ROOT_PASSWORD" ;;
  *) die "ROOT_SSH must be 0 or 1" ;;
esac

for tool in chroot curl gpg gpgv openssl systemctl unshare; do
  command -v "$tool" >/dev/null || die "required host tool not found: $tool"
done

mkdir -p -- "$CACHE"
CACHE=$(CDPATH= cd -- "$CACHE" && pwd -P)
work=$(mktemp -d "$CACHE/.arch-build.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
trap 'exit 1' HUP INT TERM

log "Verifying the Arch Linux ARM image signing key"
curl -fsSL --retry 3 -o "$work/keys.asc" "$ALARM_KEYS"
gpg --no-options --homedir "$work" --batch --no-autostart --import "$work/keys.asc"
gpg --no-options --homedir "$work" --batch --no-autostart --export "$ALARM_SIGNER" > "$work/trusted.gpg"
[ -s "$work/trusted.gpg" ] || die "the Arch Linux ARM build signing key is missing"

archive="$CACHE/$ALARM_TARBALL"
curl -fsSL --retry 3 -o "$work/archive.sig" "${ALARM_BASE%/}/$ALARM_TARBALL.sig"
if [ -f "$archive" ] && gpgv --keyring "$work/trusted.gpg" "$work/archive.sig" "$archive"; then
  log "Using verified cached image"
else
  log "Downloading $ALARM_TARBALL"
  curl -fL --retry 3 -o "$work/archive" "${ALARM_BASE%/}/$ALARM_TARBALL"
  gpgv --keyring "$work/trusted.gpg" "$work/archive.sig" "$work/archive" ||
    die "Arch Linux ARM image signature verification failed"
  mv -f -- "$work/archive" "$archive"
fi

log "Extracting to $TARGET"
tar -xpzf "$archive" -C "$TARGET" \
  --numeric-owner --xattrs --xattrs-include='*' --acls

chroot "$TARGET" /usr/bin/true ||
  die "cannot run Arch Linux ARM binaries; use an aarch64 host or enable AArch64 binfmt emulation with the F flag"

log "Replacing the stock login defaults"
systemctl --root="$TARGET" disable sshd.service
chroot "$TARGET" /usr/bin/passwd -l alarm
chroot "$TARGET" /usr/bin/usermod -aG wheel alarm
hash=$(printf '%s' "$ROOT_PASSWORD" | openssl passwd -6 -stdin)
grep -q '^root:' "$TARGET/etc/shadow" || die "root account not found in the target"
sed -i "s|^root:[^:]*:|root:$hash:|" "$TARGET/etc/shadow"

log "Installing Arch base, networking, utilities and addon build tools"
printf 'Server = %s/$arch/$repo\n' "${ALARM_MIRROR%/}" > "$TARGET/etc/pacman.d/mirrorlist"
ln -sfn /run/systemd/resolve/resolv.conf "$TARGET/etc/resolv.conf"
# Give the package transaction host DNS without exposing host disks or sockets.
unshare --mount --pid --fork --kill-child --propagation private sh -eu -c '
  target=$1
  # Pacman CheckSpace needs the chroot root to appear in the mount table.
  mount --bind "$target" "$target"
  mount -t tmpfs tmpfs "$target/dev"
  for node in null zero random urandom; do
    touch "$target/dev/$node"
    mount --bind "/dev/$node" "$target/dev/$node"
  done
  ln -s /proc/self/fd "$target/dev/fd"
  mount -t proc proc "$target/proc"
  mount -t tmpfs tmpfs "$target/run"
  mkdir -p "$target/run/systemd/resolve"
  touch "$target/run/systemd/resolve/resolv.conf"
  mount -o bind,ro /etc/resolv.conf "$target/run/systemd/resolve/resolv.conf"

  export LC_ALL=C
  chroot "$target" /usr/bin/pacman-key --init
  chroot "$target" /usr/bin/pacman-key --populate archlinuxarm
  if chroot "$target" /usr/bin/pacman -Qq linux-aarch64 >/dev/null 2>&1; then
    chroot "$target" /usr/bin/pacman -R --noconfirm linux-aarch64
  fi
  chroot "$target" /usr/bin/pacman -Syu --needed --noconfirm --disable-sandbox \
    base archlinuxarm-keyring linux-firmware kmod e2fsprogs dosfstools \
    networkmanager wpa_supplicant iw wireless-regdb openssh sudo \
    curl git rsync less nano bash-completion man-db man-pages usbutils \
    alsa-utils bluez bluez-utils iio-sensor-proxy modemmanager libqmi \
    base-devel meson ninja cmake json-c valgrind
  sed -i "s/^#en_US\.UTF-8[[:blank:]]/en_US.UTF-8 /" "$target/etc/locale.gen"
  chroot "$target" /usr/bin/locale-gen
  printf "LANG=en_US.UTF-8\n" > "$target/etc/locale.conf"
' sh "$TARGET"

install -Dm440 /dev/stdin "$TARGET/etc/sudoers.d/10-wheel" <<'EOF'
%wheel ALL=(ALL:ALL) ALL
EOF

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

systemctl --root="$TARGET" set-default multi-user.target
systemctl --root="$TARGET" disable systemd-networkd.service
systemctl --root="$TARGET" enable NetworkManager.service systemd-resolved.service

if [ "$ROOT_SSH" = 1 ]; then
  log "Enabling root SSH password login"
  install -Dm644 /dev/stdin "$TARGET/etc/ssh/sshd_config.d/00-marble-root.conf" <<'EOF'
PermitRootLogin yes
PasswordAuthentication yes
AllowUsers root
EOF
  systemctl --root="$TARGET" enable sshd.service
else
  systemctl --root="$TARGET" disable sshd.service
fi

sync
log "Done. Root filesystem UUID: ${root_uuid:-unknown}"
echo "After boot, run 'passwd alarm' to set a password for the regular sudo user."
