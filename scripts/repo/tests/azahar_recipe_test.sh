#!/bin/bash
# Check the cross compiler options passed by the real recipe without building.
set -eu
cd "$(dirname "$0")/../../.."
PKG_DIR="$PWD/projects/ArchR/packages/emulators/libretro/azahar-andr36oid"
. "$PKG_DIR/package.mk"
PKG_BUILD=$(mktemp -d)
trap 'rm -rf "$PKG_BUILD"' EXIT
TARGET_ARCH=aarch64 TARGET_NAME=aarch64-archr-linux-gnu TOOLCHAIN=/toolchain SYSROOT_PREFIX=/sysroot
cmake() { printf '%s\n' "$@" >>"$PKG_BUILD/options"; }
for TARGET_CPU in cortex-a35 cortex-a53; do
    : >"$PKG_BUILD/options"
    make_target
    opts="$PKG_BUILD/options"
    grep -qxF -- -DENABLE_OPENGL=OFF "$opts" || { echo 'Azahar still offers the crashing OpenGL renderer'; exit 1; }
    grep -qxF -- -DENABLE_VULKAN=ON "$opts"
    grep -q -- "-mtune=$TARGET_CPU " "$opts" || { echo "wrong CPU tuning for $TARGET_CPU"; exit 1; }
    test -s "$PKG_BUILD/azahar.profdata"
    echo "ok $TARGET_CPU: Vulkan and PGO"
done
