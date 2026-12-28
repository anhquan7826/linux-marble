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

Run this from the project root if you need a cross compiler (not needed if you build on arm64 host):

```sh
./cross-compile-setup.sh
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

This kernel build produces `sm7475-xiaomi-marble.dtb`. Use that DTB with the
matching kernel image and modules, not a leftover `sm8475-xiaomi-marble.dtb`
from an earlier build.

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

For Debian 13 (arm64), use the included `debootstrap` script:

```sh
sudo ./rootfs/build-debian.sh /path/to/rootfs
```

The builder bootstraps the Debian base with `udev` and `kmod`, then uses APT to
install Wi-Fi, SSH, console utilities, and the Marble addon build dependencies.
It enables NetworkManager and systemd-resolved for networking and DNS and
configures `en_US.UTF-8`. APT uses the host resolver during the build; the
booted system gets its own DNS settings from the network. The builder does not
install a desktop, the stock Debian kernel, or a PC bootloader.

The host needs `debootstrap`, `openssl`, `systemctl`, and `unshare`. On a
non-arm64 host, register AArch64 user-mode emulation with the `binfmt_misc`
fix-binary flag.

For Fedora on arm64, use the included DNF bootstrap script (set
`FEDORA_RELEASEVER` to select a Fedora release):

```sh
sudo ./rootfs/build-fedora.sh /path/to/rootfs
```

The host needs DNF and, when it is not itself arm64, AArch64 user-mode emulation
registered with the `binfmt_misc` fix-binary flag so Fedora package scriptlets can run.

Other distributions can be created with their native rootfs or bootstrap tools. The resulting directory must be a complete root filesystem with `/bin`, `/etc`, `/lib`, and the remaining standard directories.

For Arch Linux ARM, build a console installation with:

```sh
sudo ./rootfs/build-arch.sh /path/to/empty-rootfs
```

The host needs GnuPG (`gpg` and `gpgv`), `curl`, `openssl`, `systemctl`, and
`unshare`. On a non-ARM64 host, register AArch64 QEMU user-mode emulation with
the `binfmt_misc` fix-binary (`F`) flag. The builder uses the official Arch
Linux ARM image and package endpoints by default. `ALARM_BASE` and
`ALARM_MIRROR` override those endpoints independently.

The builder verifies the signed image, initializes Pacman's keyring, and
installs an up-to-date `base` system with Wi-Fi, filesystem tools, manuals,
audio and Bluetooth utilities, and the tools needed to build the Marble
addons. It enables NetworkManager and configures `en_US.UTF-8`. The local
TTY uses the larger, 32-pixel Terminus font (`ter-132n`) at boot. The builder
uses the Marble kernel and the existing U-Boot/ESP workflow, not the stock
Arch kernel or a PC bootloader. Install the Marble addons separately for
device-specific firmware and configuration. This does not install a desktop
or the full Qualcomm cellular stack.

After boot, log in locally as `root` (default password: `password`), change
the root password with `passwd`, and run `passwd alarm` to enable the regular
`alarm` account with `sudo` access. Use `nmtui` to connect to Wi-Fi.

SSH is disabled by default. To allow root SSH login with a strong, unique
password, run this from Bash on the host:

```bash
read -rsp 'New Marble root password: ' ROOT_PASSWORD
printf '\n'
ROOT_PASSWORD="$ROOT_PASSWORD" sudo --preserve-env=ROOT_PASSWORD ROOT_SSH=1 \
    ./rootfs/build-arch.sh /path/to/empty-rootfs
unset ROOT_PASSWORD
```

In this mode, only `root` can log in over SSH (including blocking the stock `alarm` account). Once the phone has booted into Arch and has network access, connect with `ssh root@<phone-ip>` on a trusted network.

For Fedora 45 (aarch64), install `umoci`, `curl`, `xz`, `openssl`, and the
`systemctl` and `util-linux` tools on the Linux build host. On x86-64, also
enable QEMU user-mode emulation for aarch64 through `binfmt_misc`.

```sh
sudo ./rootfs/build-fedora.sh /path/to/empty-rootfs
```

If the host needs an HTTP proxy to reach Fedora, preserve `http_proxy`,
`https_proxy`, and `no_proxy` when running the script with `sudo`.

The script verifies the Fedora base archive, installs systemd and Wi-Fi tools,
and installs the Marble modules if the kernel has been built. It does not
install a Fedora kernel or write the ESP. Use the same Marble kernel, DTB, and
initramfs as for Arch, then install the addons using their Fedora instructions.
Local root login defaults to `password`; change it before regular use. To opt in
to root SSH, use the same password prompt command as above with
`./rootfs/build-fedora.sh` instead.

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

The partition table uses 4096-byte sectors. Filesystem block sizes must be at least 4096 bytes. Do not use tools or assumptions that expect 512-byte sectors.

Shrinking `userdata` MAY destroy the Android data on it. Back up everything first if you have anything important.

The steps below are run from a rooted recovery (for example OrangeFox or TWRP) over `adb shell`, with `parted` and `busybox` available.

### 1. Find `userdata` and release it

```sh
adb shell
ls -l /dev/block/by-name/userdata
parted /dev/block/sda unit s print
```

On marble, `userdata` is the last partition on `/dev/block/sda`, usually number `34`. The unnamed 4 KiB partition `33` is part of the stock layout; leave it untouched.

`userdata` must not be in use while it is resized:

```sh
umount /data
umount /sdcard 2>/dev/null
ls /sys/class/block/sda34/holders/
```

The `holders` directory must be empty. If a `dm-*` device is still listed, reboot into recovery without decrypting data, or skip mounting `/data`, and check again.

Both TWRP and OrangeFox have an option to unmount /data in their settings.

### 2. Plan the new layout

All values are in 4096-byte sectors:

| Size | Sectors |
|---|---|
| 1 GiB | `262144` |
| 64 GiB | `16777216` |

Take the start and end sectors of `userdata` from `parted ... unit s print`, then calculate:

```text
ROOT_END   = current userdata end
ROOT_START = ROOT_END - <root sectors> + 1
ESP_END    = ROOT_START - 1
ESP_START  = ESP_END - 262144 + 1
DATA_END   = ESP_START - 1
```

Example for a 256 GB phone with a 1 GiB ESP and a 64 GiB root partition:

| Partition | Number | Start | End | Size |
|---|---|---|---|---|
| `userdata` (before) | 34 | `3107328s` | `61880063s` | ~224 GiB |
| `userdata` (after) | 34 | `3107328s` | `44840703s` | ~159 GiB |
| `esp` | 35 | `44840704s` | `45102847s` | 1 GiB |
| `root` | 36 | `45102848s` | `61880063s` | 64 GiB |

### 3. Resize and create the partitions

Replace the numbers with the values calculated for your phone:

```sh
parted /dev/block/sda
(parted) unit s
(parted) resizepart 34 44840703s
(parted) mkpart esp fat32 44840704s 45102847s
(parted) mkpart root ext4 45102848s 61880063s
(parted) print
(parted) quit
```

Confirm the shrink warning for `resizepart`. The new partitions must be named exactly `esp` and `root`; U-Boot finds the ESP by its GPT name.

Reboot into recovery so that the kernel reloads the partition table:

```sh
adb reboot recovery
```

### 4. Format the new partitions

Make sure the device names are the new partitions, not `userdata`:

```sh
adb shell 'cat /sys/class/block/sda35/uevent /sys/class/block/sda36/uevent | grep PARTNAME'
```

Then format them:

```sh
adb shell 'mkfs.fat -F 32 -S 4096 -n ESP /dev/block/sda35'
adb shell 'mke2fs -t ext4 -b 4096 -L LINUX_ROOT /dev/block/sda36'
adb shell 'busybox blkid /dev/block/sda35 /dev/block/sda36'
```

Note the `UUID` of the root partition; it is used in the kernel command line.

### 5. Restore Android

The shrunk `userdata` filesystem is no longer valid. In recovery, use **Wipe → Format Data** (type `yes`), which recreates it with the new size. Then reboot to Android, set it up, and restore your backup.

Do not format `userdata` with `mkfs` tools manually; let the recovery or Android create it.

## Copy the boot files

Mount the ESP partition and copy the built kernel, Device Tree Blob, and initramfs to the locations required by U-Boot:

```sh
sudo mount /dev/<esp-partition> /mnt/esp
sudo cp linux-kernel-marble/arch/arm64/boot/Image.gz /mnt/esp/
sudo cp linux-kernel-marble/arch/arm64/boot/dts/qcom/sm7475-xiaomi-marble.dtb /mnt/esp/
sudo cp initramfs-marble/initramfs /mnt/esp/
sudo umount /mnt/esp
```

Configure `/extlinux/others.conf` on the ESP partition according to the U-Boot guide.
Set its `fdt` path to `/sm7475-xiaomi-marble.dtb` and add the kernel command-line
root UUID for the ext4 root partition.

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

## Packing and unpacking rootfs

After building a rootfs in your host system, package it with:

```sh
sudo tar --xattrs --acls --selinux --numeric-owner -S -czf rootfs.tar.gz \
  --exclude='./dev/*' \
  --exclude='./proc/*' \
  --exclude='./sys/*' \
  --exclude='./run/*' \
  --exclude='./tmp/*' \
  --exclude='./mnt/*' \
  --exclude='./media/*' \
  --exclude='./lost+found' \
  -C /path/to/rootfs .
```

and extract it to your linux root partition using:

```sh
sudo tar --xattrs --acls --selinux --numeric-owner -xpf rootfs.tar.gz -C /target/rootfs
```