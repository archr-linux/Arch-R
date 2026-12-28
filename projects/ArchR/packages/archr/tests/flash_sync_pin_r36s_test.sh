#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)
#
# archr-flash-sync against a scratch root, for issue #133: on the original
# image layout with a panel overlay, a boot that runs as the R36S pins the
# FDT line of the active extlinux.conf to the R36S device tree, so a stock
# U-Boot that misreads the board can no longer pick another one. Nothing
# changes without the overlay, on another board, on the clone layout, or
# when the user already chose a device tree.
#   bash tests/flash_sync_pin_r36s_test.sh
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
TOOL=${HERE}/../sources/scripts/archr-flash-sync
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
FAILED=0
fail() { echo "FAIL: $1"; FAILED=1; }
expect() { [ "$2" = "$3" ] || fail "$1: got '$3', expected '$2'"; }

CONF='LABEL ArchR
  LINUX /KERNEL
  FDTDIR /dtbs/
  ## FDT: don'"'"'t forget the leading slash, remove all symbols after .dtb (including whitespace)
  # FDT /dtbs/your-custom-devicetree.dtb
  FDTOVERLAYS /overlays/mipi-panel.dtbo
  APPEND boot=x root=y printk.time=1'
WANT='LABEL ArchR
  LINUX /KERNEL
  FDTDIR /dtbs/
  ## FDT: don'"'"'t forget the leading slash, remove all symbols after .dtb (including whitespace)
  FDT /dtbs/rk3326-gameconsole-r36s.dtb
  FDTOVERLAYS /overlays/mipi-panel.dtbo
  APPEND boot=x root=y printk.time=1'

# layout <root> <model> <overlay yes|no> <fat dtb>...
layout() {
  r=$1 model=$2 overlay=$3; shift 3
  mkdir -p "${r}/usr/share/bootloader/device_trees" "${r}/flash/dtbs" \
           "${r}/flash/extlinux" "${r}/flash/overlays" "${r}/proc/device-tree"
  for d in rk3326-gameconsole-r36s rk3326-gameconsole-eeclone rk3326-odroid-go3; do
    echo "dtb ${d}" >"${r}/usr/share/bootloader/device_trees/${d}.dtb"
  done
  for d in "$@"; do echo "dtb ${d}" >"${r}/flash/dtbs/${d}.dtb"; done
  # the eeclone DTB is already there, so only this pass is under test
  echo "dtb rk3326-gameconsole-eeclone" >"${r}/flash/dtbs/rk3326-gameconsole-eeclone.dtb"
  : >"${r}/flash/extlinux/extlinux.conf.eeclone"
  printf '%s\n' "${CONF}" >"${r}/flash/extlinux/extlinux.conf"
  printf '%s\0' "${model}" >"${r}/proc/device-tree/model"
  [ "${overlay}" = yes ] && echo panel >"${r}/flash/overlays/mipi-panel.dtbo"
  return 0
}
run() { ARCHR_FLASH_SYNC_ROOT=$1 sh "${TOOL}" >"$1.log" 2>&1; }
conf() { cat "$1/flash/extlinux/extlinux.conf"; }

# 1. R36S, overlay, default line: pinned, the rest byte for byte.
r=${TMP}/pin; layout "${r}" "Game Console R36S" yes rk3326-gameconsole-r36s rk3326-odroid-go3
run "${r}"
expect "pinned" "${WANT}" "$(conf "${r}")"
grep -q "FDT pinned" "${r}.log" || fail "pin not logged"
# a second run changes nothing more
run "${r}"
expect "second run keeps it" "${WANT}" "$(conf "${r}")"
grep -q "FDT pinned" "${r}.log" && fail "second run pinned again"

# 2. No overlay: unchanged.
r=${TMP}/nooverlay; layout "${r}" "Game Console R36S" no rk3326-gameconsole-r36s
run "${r}"
expect "no overlay" "${CONF}" "$(conf "${r}")"

# 3. The boot ran with another device tree (the misread one): unchanged.
r=${TMP}/ogs; layout "${r}" "ODROID-GO Super" yes rk3326-gameconsole-r36s rk3326-odroid-go3
run "${r}"
expect "other model" "${CONF}" "$(conf "${r}")"

# 4. Clone layout (no R36S DTB on the FAT): unchanged.
r=${TMP}/clone; layout "${r}" "Game Console R36S" yes
run "${r}"
expect "clone layout" "${CONF}" "$(conf "${r}")"

# 5. A device tree the user chose stays.
r=${TMP}/user; layout "${r}" "Game Console R36S" yes rk3326-gameconsole-r36s
sed -i 's|^  # FDT /dtbs/your-custom-devicetree.dtb$|  FDT /dtbs/rk3326-odroid-go3.dtb|' "${r}/flash/extlinux/extlinux.conf"
before=$(conf "${r}")
run "${r}"
expect "user choice kept" "${before}" "$(conf "${r}")"

[ "${FAILED}" = 0 ] && echo "flash_sync_pin_r36s_test: ok"
exit "${FAILED}"
