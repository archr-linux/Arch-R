#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Add Azahar on both targets.
set -eu
cd "$(dirname "$0")/../../.."
. scripts/repo/pkg-identity
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for DEVICE in RK3562 RK3326; do
    ENABLE_32BIT=false TARGET_TYPE=all
    . projects/ArchR/packages/virtual/emulators/package.mk
    src="$tmp/$DEVICE/emulators"
    mkdir -p "$src"
    printf 'INFO_PKG_NAME="emulators"\nINFO_PKG_PACMAN_DEPENDS="%s"\n' \
        "$PKG_PACMAN_DEPENDS" >"$src/.archr-package"
    pkg_identity "$src"
    for dep in dsperate-arch armgba-lr arqgba-lr; do
        [[ " $depends " == *" $dep "* ]] || { echo "FAIL $DEVICE lost $dep"; exit 1; }
    done
    for list in "$depends" "$LIBRETRO_CORES" "$PKG_DEPENDS_TARGET"; do
        [[ " $list " == *" azahar-andr36oid "* ]] || { echo "FAIL $DEVICE lacks azahar-andr36oid"; exit 1; }
    done
    echo "ok $DEVICE $name depends on $depends"
done
