#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Only the RK3326 image builds the XV20 module. Existing cards need it
# through an installed package, not just the image's driver list.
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
    for dep in upterm archr-splash; do
        [[ " $depends " == *" $dep "* ]] || { echo "FAIL $DEVICE lost $dep"; exit 1; }
    done
    if [[ $DEVICE == RK3326 ]]; then
        [[ " $depends " == *" ZT9101 "* ]] || { echo "FAIL $DEVICE lacks ZT9101"; exit 1; }
    else
        [[ " $depends " != *" ZT9101 "* ]] || { echo "FAIL $DEVICE requires ZT9101"; exit 1; }
    fi
    echo "ok $DEVICE $name depends on $depends"
done
