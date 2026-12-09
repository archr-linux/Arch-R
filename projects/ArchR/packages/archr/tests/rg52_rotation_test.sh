#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026 ArchR (https://github.com/archr-linux/Arch-R)
#
# Host test for archr-rg52-rotation: the RG52 MINI's portrait panel turns
# the UI only when fbcon's rotation is 1 (sway reads it in 111-sway-init).
#   bash projects/ArchR/packages/archr/tests/rg52_rotation_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT="$(dirname "${HERE}")/sources/scripts/archr-rg52-rotation"
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
FAILED=0
check() {
  if [ "$2" = "$3" ]; then echo "ok   $1"; else
    echo "FAIL $1"; echo "     got:      $2"; echo "     expected: $3"; FAILED=1; fi
}
if bash -n "${SCRIPT}"; then echo "ok   bash -n"; else echo "FAIL bash -n"; FAILED=1; fi

# run <name> <dtb> <kernel command line> <fbcon rotate now>
run() {
  local d="${TMP}/$1"
  mkdir -p "${d}"
  printf 'LABEL ArchR\n  LINUX /KERNEL\n  FDT /dtbs/%s.dtb\n  APPEND boot=LABEL=ARCHR quiet\n' "$2" >"${d}/extlinux.conf"
  printf '%s\n' "$3" >"${d}/cmdline"
  printf '%s\n' "$4" >"${d}/rotate"
  ARCHR_EXTLINUX="${d}/extlinux.conf" ARCHR_CMDLINE="${d}/cmdline" \
  ARCHR_FBCON_ROTATE="${d}/rotate" ARCHR_REMOUNT=: \
    bash "${SCRIPT}" >/dev/null 2>&1
  echo "$?"
}
append() { sed -n 's/^ *APPEND //p' "${TMP}/$1/extlinux.conf"; }
rotate() { tr -d '\n' <"${TMP}/$1/rotate"; }

check "rg52: exit 0" "$(run rg52 rk3562-aislpc-rg52-mini 'boot=LABEL=ARCHR quiet' 0)" 0
check "rg52: turned on this boot" "$(rotate rg52)" 1
check "rg52: kernel line for the next boots" "$(append rg52)" "boot=LABEL=ARCHR quiet fbcon=rotate:1"
run rg52 rk3562-aislpc-rg52-mini 'boot=LABEL=ARCHR quiet' 0 >/dev/null
d="${TMP}/rg52"; ARCHR_EXTLINUX="${d}/extlinux.conf" ARCHR_CMDLINE="${d}/cmdline" ARCHR_FBCON_ROTATE="${d}/rotate" ARCHR_REMOUNT=: bash "${SCRIPT}" >/dev/null 2>&1
check "rg52: added once" "$(grep -o 'fbcon=rotate:1' "${d}/extlinux.conf" | wc -l)" 1

run booted rk3562-aislpc-rg52-mini 'boot=LABEL=ARCHR quiet fbcon=rotate:3' 3 >/dev/null
check "rotation on the kernel line: left as it is" "$(rotate booted)" 3
check "rotation on the kernel line: extlinux untouched" "$(append booted)" "boot=LABEL=ARCHR quiet"

run rg43v rk3562-aislpc-rg43v-pro 'boot=LABEL=ARCHR quiet' 0 >/dev/null
check "rg43v: not turned" "$(rotate rg43v)" 0
check "rg43v: extlinux untouched" "$(append rg43v)" "boot=LABEL=ARCHR quiet"

exit "${FAILED}"
