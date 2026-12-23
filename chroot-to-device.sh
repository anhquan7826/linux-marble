ROOTFS=

sudo mkdir -p "$ROOTFS"/{dev/pts,proc,sys,run/systemd/resolve,mnt/addons-marble}
sudo mount --bind /dev "$ROOTFS/dev"
sudo mount --bind /dev/pts "$ROOTFS/dev/pts"
sudo mount -t proc proc "$ROOTFS/proc"
sudo mount --bind /sys "$ROOTFS/sys"
sudo mount --bind /run/systemd/resolve "$ROOTFS/run/systemd/resolve"
# sudo mount --bind "$PWD/addons-marble" "$ROOTFS/mnt/addons-marble"

# RESOLVER="$ROOTFS/run/systemd/resolve/resolv.conf"

# sudo mkdir -p "$(dirname "$RESOLVER")"
# sudo touch "$RESOLVER"
# sudo mount --bind "$(readlink -f /etc/resolv.conf)" "$RESOLVER"

sudo chroot "$ROOTFS" /usr/bin/bash

# sudo umount "$ROOTFS/mnt/addons-marble"
# sudo umount "$ROOTFS/run/systemd/resolve"
# sudo umount "$ROOTFS/sys"
# sudo umount "$ROOTFS/proc"
# sudo umount "$ROOTFS/dev/pts"
# sudo umount "$ROOTFS/dev"