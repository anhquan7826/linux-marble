#!/bin/sh

if [ -n "${BASH_SOURCE:-}" ]; then
    ROOTDIR=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
else
    ROOTDIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
fi

TOOLCHAIN="$ROOTDIR/.toolchain"

ARM_TOOLCHAIN_VER="15.3.rel2"
ARM_TOOLCHAIN_URL="https://gitlab.arm.com/api/v4/projects/tooling%2Fgnu-toolchains-for-arm/packages/generic/gnu-toolchain/$ARM_TOOLCHAIN_VER/arm-gnu-toolchain-$ARM_TOOLCHAIN_VER-x86_64-aarch64-none-linux-gnu.tar.xz"
ARM_TOOLCHAIN_SHA256="1ac462c71ec5256376a79bb31527380b97719e27ba48bf67f253fbee458f763d"

setup_toolchain() {
    if [ -d "$TOOLCHAIN" ]; then
        echo "Toolchain exists!"
        return 0
    fi
    mkdir "$TOOLCHAIN" || return 1

    if ! wget "$ARM_TOOLCHAIN_URL" -O "$TOOLCHAIN/toolchain.tar.xz"; then
        echo "Toolchain download failed!" >&2
        rm -f "$TOOLCHAIN/toolchain.tar.xz"
        return 1
    fi

    sha256=$(sha256sum "$TOOLCHAIN/toolchain.tar.xz" | cut -d ' ' -f1)
    if [ "$sha256" != "$ARM_TOOLCHAIN_SHA256" ]; then
        echo "Toolchain SHA-256 verification failed!" >&2
        rm -f "$TOOLCHAIN/toolchain.tar.xz"
        return 1
    fi
    
    if ! tar xf "$TOOLCHAIN/toolchain.tar.xz" -C "$TOOLCHAIN" --strip-components=1; then
        echo "Toolchain extraction failed!" >&2
        return 1
    fi

    rm -f "$TOOLCHAIN/toolchain.tar.xz"
}

if ! setup_toolchain; then
    return 1 2>/dev/null || exit 1
fi

git submodule update --init --recursive

export PATH="$PATH:$TOOLCHAIN/bin:$ROOTDIR/tools/mkbootimg"
export ARCH=arm64
export CROSS_COMPILE=aarch64-none-linux-gnu-

echo "Done"