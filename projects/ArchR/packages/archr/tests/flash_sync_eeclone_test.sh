#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)
#
# archr-flash-sync against a scratch root, for the R36 Ultra: the original
# image layout gains the eeclone DTB and extlinux.conf.eeclone (built from
# the active file the way the u-boot package does it, minus the voltage
# tuning overlay); the clone layout is left alone; files already there are
# never overwritten; the active extlinux.conf never changes.
#   bash tests/flash_sync_eeclone_test.sh
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
TOOL=${HERE}/../sources/scripts/archr-flash-sync
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
FAILED=0
fail() { echo "FAIL: $1"; FAILED=1; }
expect() { [ "$2" = "$3" ] || fail "$1: got '$3', expected '$2'"; }

EE=rk3326-gameconsole-eeclone
CONF='LABEL ArchR
  LINUX /KERNEL
  FDTDIR /dtbs/
  ## FDT: don'"'"'t forget the leading slash
  # FDT /dtbs/your-custom-devicetree.dtb
  FDTOVERLAYS /overlays/mipi-panel.dtbo
  APPEND boot=x root=y printk.time=1'
WANT='LABEL ArchR
  LINUX /KERNEL
  FDTDIR /dtbs/
  FDT /dtbs/rk3326-gameconsole-eeclone.dtb
  FDTOVERLAYS /overlays/mipi-panel.dtbo
  APPEND boot=x root=y printk.time=1'

# layout <root> <dtb>...: a rootfs carrying every DTB and a FAT with the
# given ones.
layout() {
  r=$1; shift
  mkdir -p "${r}/usr/share/bootloader/device_trees" "${r}/flash/dtbs" "${r}/flash/extlinux"
  for d in rk3326-gameconsole-r36s ${EE} rk3326-batlexp-g350; do
    echo "new ${d}" >"${r}/usr/share/bootloader/device_trees/${d}.dtb"
  done
  for d in "$@"; do echo "new ${d}" >"${r}/flash/dtbs/${d}.dtb"; done
  printf '%s\n' "${CONF}" >"${r}/flash/extlinux/extlinux.conf"
}
run() { ARCHR_FLASH_SYNC_ROOT=$1 sh "${TOOL}" >"$1.log" 2>&1; }

# Original layout: both files appear, the active file stays as it was.
O=${TMP}/orig
layout "${O}" rk3326-gameconsole-r36s
run "${O}"
expect "original: eeclone DTB copied" "new ${EE}" "$(cat "${O}/flash/dtbs/${EE}.dtb" 2>&1)"
expect "original: extlinux.conf.eeclone" "${WANT}" "$(cat "${O}/flash/extlinux/extlinux.conf.eeclone" 2>&1)"
expect "original: active extlinux.conf unchanged" "${CONF}" "$(cat "${O}/flash/extlinux/extlinux.conf")"
expect "original: no DTB the image does not ship" "" "$(ls "${O}/flash/dtbs" | grep g350)"
expect "original: no temp file left" "" "$(find "${O}/flash" -name '*.new')"

# A second run changes nothing.
cp -a "${O}/flash" "${TMP}/orig-before"
run "${O}"
expect "original: second run is a no-op" "" "$(diff -r "${TMP}/orig-before" "${O}/flash")"

# Clone layout (no R36S DTB): nothing added, eeclone DTB kept current.
C=${TMP}/clone
layout "${C}" ${EE} rk3326-batlexp-g350
echo "old" >"${C}/flash/dtbs/${EE}.dtb"
run "${C}"
expect "clone: no extlinux.conf.eeclone" "no" "$([ -e "${C}/flash/extlinux/extlinux.conf.eeclone" ] && echo yes || echo no)"
expect "clone: no R36S DTB added" "no" "$([ -e "${C}/flash/dtbs/rk3326-gameconsole-r36s.dtb" ] && echo yes || echo no)"
expect "clone: shipped DTB still updated" "new ${EE}" "$(cat "${C}/flash/dtbs/${EE}.dtb")"
expect "clone: active extlinux.conf unchanged" "${CONF}" "$(cat "${C}/flash/extlinux/extlinux.conf")"

# Existing files are never overwritten (the DTB is refreshed by content,
# as for every shipped DTB; a hand-made extlinux.conf.eeclone is kept).
E=${TMP}/existing
layout "${E}" rk3326-gameconsole-r36s ${EE}
echo "mine" >"${E}/flash/extlinux/extlinux.conf.eeclone"
run "${E}"
expect "existing: extlinux.conf.eeclone kept" "mine" "$(cat "${E}/flash/extlinux/extlinux.conf.eeclone")"
expect "existing: active extlinux.conf unchanged" "${CONF}" "$(cat "${E}/flash/extlinux/extlinux.conf")"

# The voltage tuning overlay of the running DTB stays out of the new file.
T=${TMP}/tuning
layout "${T}" rk3326-gameconsole-r36s
sed -i 's|mipi-panel.dtbo|mipi-panel.dtbo /overlays/tuning.dtbo|' "${T}/flash/extlinux/extlinux.conf"
ACTIVE=$(cat "${T}/flash/extlinux/extlinux.conf")
run "${T}"
expect "tuning: overlay left out" "${WANT}" "$(cat "${T}/flash/extlinux/extlinux.conf.eeclone" 2>&1)"
expect "tuning: active extlinux.conf unchanged" "${ACTIVE}" "$(cat "${T}/flash/extlinux/extlinux.conf")"

# An active file with no FDT line at all: nothing half-made is left.
N=${TMP}/nofdt
layout "${N}" rk3326-gameconsole-r36s
printf 'LABEL ArchR\n  LINUX /KERNEL\n  FDTDIR /dtbs/\n' >"${N}/flash/extlinux/extlinux.conf"
run "${N}"
expect "no FDT line: no file" "no" "$([ -e "${N}/flash/extlinux/extlinux.conf.eeclone" ] && echo yes || echo no)"
expect "no FDT line: no temp file" "" "$(find "${N}/flash" -name '*.new')"

if [ "${FAILED}" = "0" ]; then echo "flash_sync_eeclone_test: ok"; else exit 1; fi
