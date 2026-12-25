#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)
#
# archr-flash-sync against a scratch root: the kernel command line of every
# extlinux.conf* on the boot partition loses "nowatchdog" (it kept the
# lockup detectors off until the sysctl turned them on) and gains
# "printk.time=1" (kernel messages, the pstore log of a panic included, carry
# their time), and nothing else on any line changes; a second run is a no-op.
#   bash tests/flash_sync_cmdline_test.sh
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
TOOL=${HERE}/../sources/scripts/archr-flash-sync
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
FAILED=0
fail() { echo "FAIL: $1"; FAILED=1; }
expect() { [ "$2" = "$3" ] || fail "$1: got '$3', expected '$2'"; }

conf() { # conf <append>: an extlinux.conf as the u-boot package makes it
  printf 'LABEL ArchR\n  LINUX /KERNEL\n  # nowatchdog stays in a comment\n  FDT /dtbs/x.dtb\n  APPEND %s\n' "$1"
}
A='boot=${partition_boot} quiet audit=0'
B='threadirqs zswap.enabled=0 uboot.hwid_adc=${hwid_adc}'

R=${TMP}/root
E=${R}/flash/extlinux
mkdir -p "${R}/usr/share/bootloader" "${E}"
conf "${A} nowatchdog ${B}" >"${E}/extlinux.conf"
conf "${A} nowatchdog ${B}" >"${E}/extlinux.conf.eeclone"
conf "nowatchdog ${A}" >"${E}/extlinux.conf.r33s"         # first word
conf "${A} nowatchdog" >"${E}/extlinux.conf.soysauce"      # last word
conf "${A} nowatchdog  nowatchdog ${B}" >"${E}/extlinux.conf.bak"
printf 'LABEL ArchR\r\n  APPEND %s nowatchdog %s\r\n' "${A}" "${B}" >"${E}/extlinux.conf.crlf"
conf "${A} nowatchdogx foo=nowatchdog ${B}" >"${E}/extlinux.conf.other"
echo "nowatchdog in the readme" >"${E}/README.txt"
cp "${E}/extlinux.conf.other" "${TMP}/other"

ARCHR_FLASH_SYNC_ROOT=${R} sh "${TOOL}" >"${TMP}/log" 2>&1

P=' printk.time=1'
expect "active file" "$(conf "${A} ${B}${P}")" "$(cat "${E}/extlinux.conf")"
expect "eeclone file" "$(conf "${A} ${B}${P}")" "$(cat "${E}/extlinux.conf.eeclone")"
expect "first word" "$(conf "${A}${P}")" "$(cat "${E}/extlinux.conf.r33s")"
expect "last word" "$(conf "${A}${P}")" "$(cat "${E}/extlinux.conf.soysauce")"
expect "twice" "$(conf "${A}  ${B}${P}")" "$(cat "${E}/extlinux.conf.bak")"
expect "CRLF kept" "$(printf 'LABEL ArchR\r\n  APPEND %s %s%s\r\n' "${A}" "${B}" "${P}" | od -c)" \
  "$(od -c <"${E}/extlinux.conf.crlf")"
expect "other words untouched" "$(sed '/APPEND/s/$/ printk.time=1/' "${TMP}/other")" "$(cat "${E}/extlinux.conf.other")"
expect "readme untouched" "nowatchdog in the readme" "$(cat "${E}/README.txt")"
expect "no temp file" "" "$(find "${R}/flash" -name '*.new')"
grep -q "nowatchdog off in ${E}/extlinux.conf$" "${TMP}/log" || fail "log names the file: $(cat "${TMP}/log")"
grep -q "printk.time=1 on in ${E}/extlinux.conf$" "${TMP}/log" || fail "log names printk: $(cat "${TMP}/log")"
conf "${A} printk.time=0 ${B}" >"${E}/extlinux.conf.user"

cp -a "${R}/flash" "${TMP}/before"
ARCHR_FLASH_SYNC_ROOT=${R} sh "${TOOL}" >"${TMP}/log2" 2>&1
expect "second run is a no-op" "" "$(diff -r "${TMP}/before" "${R}/flash")"
grep -q "already up to date" "${TMP}/log2" || fail "second run log: $(cat "${TMP}/log2")"
expect "a user printk.time stays" "$(conf "${A} printk.time=0 ${B}")" "$(cat "${E}/extlinux.conf.user")"

if [ "${FAILED}" = "0" ]; then echo "flash_sync_cmdline_test: ok"; else exit 1; fi
