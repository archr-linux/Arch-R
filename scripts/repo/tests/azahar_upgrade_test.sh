#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Existing RK3326 cards get the 3DS core through emulators on upgrade (its
# PKG_REV also carries the new 3ds system); the RK3562 does not take it.
set -eu
cd "$(dirname "$0")/../../.."
. scripts/repo/pkg-identity
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for DEVICE in RK3562 RK3326; do
    ENABLE_32BIT=false TARGET_TYPE=none
    . projects/ArchR/packages/virtual/emulators/package.mk
    src="$tmp/$DEVICE/emulators"
    mkdir -p "$src"
    printf 'INFO_PKG_NAME="emulators"\nINFO_PKG_PACMAN_DEPENDS="%s"\n' \
        "$PKG_PACMAN_DEPENDS" >"$src/.archr-package"
    pkg_identity "$src"
    for dep in dsperate-arch armgba-lr arqgba-lr; do
        [[ " $depends " == *" $dep "* ]] || { echo "FAIL $DEVICE lost $dep"; exit 1; }
    done
    if [[ $DEVICE == RK3326 ]]; then
        [[ " $depends " == *" azahar-andr36oid "* ]] || { echo "FAIL $DEVICE lacks azahar-andr36oid"; exit 1; }
        [[ " $LIBRETRO_CORES " == *" azahar-andr36oid "* ]] || { echo "FAIL $DEVICE image lacks the core"; exit 1; }
    else
        [[ " $depends $LIBRETRO_CORES " != *" azahar-andr36oid "* ]] || { echo "FAIL $DEVICE takes azahar-andr36oid"; exit 1; }
    fi
    echo "ok $DEVICE $name depends on $depends"
done
