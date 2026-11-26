# Linux for Xiaomi POCO F5 / Redmi Note 12 Turbo

This project builds a Linux system for the Xiaomi POCO F5 and Redmi Note 12 Turbo, codename `marble`.

The build consists of:

- A Linux kernel
- An initramfs
- Device firmware and configuration from `addons-marble`
- U-Boot

## Prerequisites

Use a Linux development machine with sufficient disk space. Install the packages needed to build the kernel, BusyBox initramfs, and your chosen root filesystem. The repository's environment setup downloads the AArch64 toolchain.

Back up all important data from the phone before continuing. Repartitioning or changing the Android `userdata` partition can erase it.

## Environment setup

Run this from the project root:

```sh
source ./envsetup.sh
```

This initializes the AArch64 toolchain and build environment.

## Build U-Boot

Follow the U-Boot installation guide for the device:

https://wiki.nura.eco/wiki/Xiaomi_POCO_F5_/_Redmi_Note_12_Turbo_(xiaomi-marble)

Complete the U-Boot installation steps before changing the phone's partitions.

## Build the kernel

```sh
./linux-kernel-marble/build.sh
```

The kernel build produces:

- `linux-kernel-marble/arch/arm64/boot/Image.gz`
- Device trees in `linux-kernel-marble/arch/arm64/boot/dts/qcom/`
- Kernel modules

The Device Tree Blob for this device is named `sm8475-xiaomi-marble.dtb`.

## Build the initramfs

```sh
./initramfs-marble/build.sh
```

The default output is `initramfs-marble/initramfs`.

To install kernel modules into a root filesystem while creating the initramfs:

```sh
ROOTFS=/path/to/rootfs ./initramfs-marble/build.sh
```

The initramfs is also responsible for locating the root partition and starting the selected Linux distribution.

## Build a root filesystem

Create a root filesystem using Debian, Fedora, Arch Linux, or another distribution of your choice.

For Debian, `debootstrap` is one possible option:

```sh
sudo debootstrap stable /path/to/rootfs
```

Other distributions can be created with their native rootfs or bootstrap tools. The resulting directory must be a complete root filesystem with `/bin`, `/etc`, `/lib`, and the remaining standard directories.

## Install Marble addons

Mount the root filesystem and enter it with `chroot`:

```sh
sudo mount --bind /dev /path/to/rootfs/dev
sudo mount --bind /proc /path/to/rootfs/proc
sudo mount --bind /sys /path/to/rootfs/sys
sudo cp /etc/resolv.conf /path/to/rootfs/etc/resolv.conf
sudo cp -a addons-marble /path/to/rootfs/addons-marble
sudo chroot /path/to/rootfs
```

Install the build dependencies provided by the distribution, copy `addons-marble` into the root filesystem, and build and install it:

```sh
cd /addons-marble
make build
make install
```

Exit the chroot and unmount the temporary filesystems:

```sh
exit
sudo umount /path/to/rootfs/dev
sudo umount /path/to/rootfs/proc
sudo umount /path/to/rootfs/sys
```

See `addons-marble/README.md` for distribution-specific dependency packages and device addon details.

## Repartition `userdata`

The phone storage's `userdata` partition must be split into two partitions:

| Partition | Filesystem | Purpose |
|---|---|---|
| `esp` | FAT32 | Kernel, Device Tree Blob, initramfs, and U-Boot configuration |
| `root` | ext4 | Linux root filesystem |

The partition table uses 4096-byte sectors. Filesystem block sizes must be at least 4096 bytes. Use the partitioning and restoration procedure in the U-Boot guide; do not use tools or assumptions that expect 512-byte sectors.

When using a dual-boot layout, keep enough space for Android and follow the Android data-wipe instructions in the U-Boot guide.

## Copy the boot files

Mount the ESP partition and copy the built kernel, Device Tree Blob, and initramfs to the locations required by U-Boot:

```sh
sudo mount /dev/<esp-partition> /mnt/esp
sudo cp linux-kernel-marble/arch/arm64/boot/Image.gz /mnt/esp/
sudo cp linux-kernel-marble/arch/arm64/boot/dts/qcom/sm8475-xiaomi-marble.dtb /mnt/esp/
sudo cp initramfs-marble/initramfs /mnt/esp/
sudo umount /mnt/esp
```

Configure `/extlinux/others.conf` on the ESP partition according to the U-Boot guide. Add the kernel command-line root UUID for the ext4 root partition.

Copy the completed root filesystem to the root partition:

```sh
sudo mount /dev/<root-partition> /mnt/root
sudo cp -a /path/to/rootfs/. /mnt/root/
sudo sync
sudo umount /mnt/root
```

## Boot

Start the phone into U-Boot and choose the Other system boot entry.

If the system does not start, check:

- The U-Boot installation
- ESP and root partition labels
- The ESP filesystem type
- The root filesystem UUID in the kernel command line
- Kernel, DTB, and initramfs paths in `/extlinux/others.conf`