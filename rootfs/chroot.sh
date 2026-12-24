#!/usr/bin/bash
ROOTFS="$1"

sudo mkdir -p "$ROOTFS"/{dev/pts,proc,sys,run}
sudo mount --bind /dev "$ROOTFS/dev"
sudo mount --bind /dev/pts "$ROOTFS/dev/pts"
sudo mount -t proc proc "$ROOTFS/proc"
sudo mount --bind /sys "$ROOTFS/sys"
sudo mount --bind /run "$ROOTFS/run"
sudo rm -f "$ROOTFS/etc/resolv.conf"
sudo cp -f /etc/resolv.conf "$ROOTFS/etc/resolv.conf"

sudo chroot "$ROOTFS" /bin/bash -l

sudo umount "$ROOTFS/run"
sudo umount "$ROOTFS/sys"
sudo umount "$ROOTFS/proc"
sudo umount "$ROOTFS/dev/pts"
sudo umount "$ROOTFS/dev"
sudo rm -f "$ROOTFS/etc/resolv.conf"
sudo ln -sfn /run/systemd/resolve/resolv.conf "$ROOTFS/etc/resolv.conf"