#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)
#
# archr-flash-sync against a scratch root: on the clone image layout a
# board that joined the clone DTB list later (the XiFan XF35H) gets its DTB
# when missing; the original layout does not; an existing file is left as
# it is; extlinux.conf never changes.
#   bash tests/flash_sync_clone_boards_test.sh
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
TOOL=${HERE}/../sources/scripts/archr-flash-sync
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
FAILED=0
fail() { echo "FAIL: $1"; FAILED=1; }

XF=rk3326-gameconsole-xf35h
# layout <root> <fat dtb>...
layout() {
  r=$1; shift
  mkdir -p "${r}/usr/share/bootloader/device_trees" "${r}/flash/dtbs" "${r}/flash/extlinux"
  for d in rk3326-gameconsole-r36s rk3326-gameconsole-eeclone ${XF}; do
    echo "dtb ${d}" >"${r}/usr/share/bootloader/device_trees/${d}.dtb"
  done
  for d in "$@"; do echo "dtb ${d}" >"${r}/flash/dtbs/${d}.dtb"; done
  printf 'LABEL ArchR\n  FDTDIR /dtbs/\n  APPEND boot=x printk.time=1\n' >"${r}/flash/extlinux/extlinux.conf"
  : >"${r}/flash/extlinux/extlinux.conf.eeclone"
}
run() { ARCHR_FLASH_SYNC_ROOT=$1 sh "${TOOL}" >"$1.log" 2>&1; }

# 1. Clone layout: the XF35H DTB is added, extlinux.conf unchanged.
r=${TMP}/clone; layout "${r}" rk3326-gameconsole-eeclone
before=$(cat "${r}/flash/extlinux/extlinux.conf")
run "${r}"
[ "$(cat "${r}/flash/dtbs/${XF}.dtb" 2>/dev/null)" = "dtb ${XF}" ] || fail "clone layout did not get ${XF}.dtb"
[ "$(cat "${r}/flash/extlinux/extlinux.conf")" = "${before}" ] || fail "extlinux.conf changed"

# 2. Original layout: not added.
r=${TMP}/original; layout "${r}" rk3326-gameconsole-r36s rk3326-gameconsole-eeclone
run "${r}"
[ -e "${r}/flash/dtbs/${XF}.dtb" ] && fail "original layout got ${XF}.dtb"

# 3. Already there: content follows the rootfs as for any shipped DTB.
r=${TMP}/there; layout "${r}" rk3326-gameconsole-eeclone
echo "old" >"${r}/flash/dtbs/${XF}.dtb"
run "${r}"
[ "$(cat "${r}/flash/dtbs/${XF}.dtb")" = "dtb ${XF}" ] || fail "shipped ${XF}.dtb not kept in step"

[ "${FAILED}" = 0 ] && echo "flash_sync_clone_boards_test: ok"
exit "${FAILED}"
