#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Existing RK3326 cards pull in new packages through archr on upgrade.
set -eu
cd "$(dirname "$0")/../../.."
. scripts/repo/pkg-identity
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for DEVICE in RK3562 RK3326; do
    . projects/ArchR/packages/archr/package.mk
    src="$tmp/archr-$PKG_VERSION"
    mkdir -p "$src"
    printf 'INFO_PKG_NAME="archr"\nINFO_PKG_PACMAN_DEPENDS="%s"\n' \
        "$PKG_PACMAN_DEPENDS" >"$src/.archr-package"
    pkg_identity "$src"
    for dep in upterm archr-splash raofflineproxy; do
        [[ " $depends " == *" $dep "* ]] || { echo "FAIL $DEVICE lost $dep"; exit 1; }
    done
    for dep in ZT9101 arch-player; do
        if [[ $DEVICE == RK3326 ]]; then
            [[ " $depends " == *" $dep "* ]] || { echo "FAIL $DEVICE lacks $dep"; exit 1; }
        else
            [[ " $depends " != *" $dep "* ]] || { echo "FAIL $DEVICE requires $dep"; exit 1; }
        fi
    done
    echo "ok $DEVICE $name depends on $depends"
done
