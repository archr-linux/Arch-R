#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026 ArchR (https://github.com/archr-linux/Arch-R)
#
# Host test for archr-mbr-clean: a card written over an old GPT system keeps
# that system's GPT header in sector 1 under our msdos table (a "hybrid MBR"),
# and Windows then hides the ARCHR_ROMS partition. The script zeroes sectors
# 1-33 only when sector 0 is an msdos table without a 0xEE entry and every
# partition starts after sector 33.
#   bash projects/ArchR/packages/archr/tests/mbr_clean_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT="$(dirname "${HERE}")/sources/scripts/archr-mbr-clean"
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
FAILED=0
check() {
  if [ "$2" = "$3" ]; then echo "ok   $1"; else
    echo "FAIL $1"; echo "     got:      $2"; echo "     expected: $3"; FAILED=1; fi
}
if bash -n "${SCRIPT}"; then echo "ok   bash -n"; else echo "FAIL bash -n"; FAILED=1; fi

put() { printf "$2" | dd of="$1" bs=1 seek="$3" conv=notrunc status=none; }
# disk <file> <type of partition 1, \xNN> <start of partition 1, 4 bytes LE> <gpt in sector 1: 1/0> [backup gpt: 1/0]
LAST=32767
disk() {
  local f=$1
  : >"$f"
  truncate -s 16M "$f"
  put "$f" "\\x80\\x00\\x41\\x00$2\\x03\\xe0\\xff$3\\x00\\x80\\x00\\x00" 446
  put "$f" '\x55\xaa' 510
  if [ "$4" = 1 ]; then
    put "$f" 'EFI PART' 512
    put "$f" 'dArkOS_Fat' $((2 * 512 + 56))
    put "$f" 'tail' $((33 * 512 + 8))
  fi
  # backup GPT header in the last sector (MyLBA = 32767), what the
  # bootloader restores sector 1 from
  if [ "${5:-$4}" = 1 ]; then
    put "$f" 'EFI PART' $((LAST * 512))
    put "$f" '\xff\x7f\x00\x00\x00\x00\x00\x00' $((LAST * 512 + 24))
  fi
  # the bootloader at sector 64 must never be touched
  put "$f" 'IDBLOADER' $((64 * 512))
}
sector() { dd if="$1" bs=512 skip="$2" count="${3:-1}" status=none | md5sum; }
nonzero() { dd if="$1" bs=512 skip=1 count=33 status=none | tr -d '\0' | wc -c; }
lastnz() { dd if="$1" bs=512 skip="${LAST}" count=1 status=none | tr -d '\0' | wc -c; }
run() { ARCHR_MBR_DISK="$1" bash "${SCRIPT}"; }
START='\x00\x80\x00\x00'   # 32768, our boot partition

d="${TMP}/hybrid"; disk "$d" '\x0c' "${START}" 1
mbr=$(sector "$d" 0); boot=$(sector "$d" 34 100)
out=$(run "$d"); rc=$?
check "hybrid: exit 0" "$rc" 0
check "hybrid: sectors 1-33 zeroed" "$(nonzero "$d")" 0
check "hybrid: says what it did" "$(echo "$out" | grep -c 'sectors 1-33')" 1
check "hybrid: sector 0 kept" "$(sector "$d" 0)" "${mbr}"
check "hybrid: sectors 34+ kept (bootloader)" "$(sector "$d" 34 100)" "${boot}"
check "hybrid: backup GPT header zeroed" "$(lastnz "$d")" 0
check "hybrid: the rest of the disk kept" "$(dd if="$d" bs=512 skip=34 count=$((LAST - 34)) status=none | md5sum)" \
  "$(disk "${TMP}/ref" '\x0c' "${START}" 1; dd if="${TMP}/ref" bs=512 skip=34 count=$((LAST - 34)) status=none | md5sum)"

d="${TMP}/backup-only"; disk "$d" '\x0c' "${START}" 0 1
out=$(run "$d")
check "backup only: header zeroed" "$(lastnz "$d")" 0
check "backup only: says what it did" "$(echo "$out" | grep -c 'backup')" 1

d="${TMP}/not-a-header"; disk "$d" '\x0c' "${START}" 0 0
put "$d" 'EFI PART' $((LAST * 512)); sum=$(md5sum <"$d")
run "$d" >/dev/null
check "EFI PART in the last sector without MyLBA: untouched" "$(md5sum <"$d")" "${sum}"

d="${TMP}/again"; disk "$d" '\x0c' "${START}" 1; run "$d" >/dev/null
sum=$(md5sum <"$d"); out=$(run "$d"); rc=$?
check "second run: exit 0" "$rc" 0
check "second run: no change" "$(md5sum <"$d")" "${sum}"
check "second run: silent" "${out}" ""

d="${TMP}/clean"; disk "$d" '\x0c' "${START}" 0 0; sum=$(md5sum <"$d")
run "$d" >/dev/null
check "plain msdos: untouched" "$(md5sum <"$d")" "${sum}"

d="${TMP}/real-gpt"; disk "$d" '\xee' '\x01\x00\x00\x00' 1; sum=$(md5sum <"$d")
run "$d" >/dev/null
check "protective 0xEE (real GPT): untouched" "$(md5sum <"$d")" "${sum}"

d="${TMP}/low-start"; disk "$d" '\x0c' '\x14\x00\x00\x00' 1; sum=$(md5sum <"$d")
run "$d" >/dev/null
check "partition inside sectors 1-33: untouched" "$(md5sum <"$d")" "${sum}"

d="${TMP}/no-mbr"; disk "$d" '\x0c' "${START}" 1; put "$d" '\x00\x00' 510; sum=$(md5sum <"$d")
run "$d" >/dev/null
check "no 55AA signature: untouched" "$(md5sum <"$d")" "${sum}"

ARCHR_MBR_DISK="${TMP}/missing" bash "${SCRIPT}" >/dev/null 2>&1; rc=$?
check "missing disk: exit 0" "$rc" 0

[ "${FAILED}" = 0 ] && echo "ok - a stale GPT header under our msdos table is wiped, nothing else is touched"
exit "${FAILED}"
