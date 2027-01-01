#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026 ArchR (https://github.com/archr-linux/Arch-R)
#
# Host test for runemu.sh m3u_strip_bom: a playlist saved by Windows
# Notepad starts with a UTF-8 BOM, which the cores read as part of the
# first disc's name ("<BOM>Final Fantasy VII Disco 1.chd: not found",
# 09/12). The BOM is taken out of the file before the game starts.
#   bash projects/ArchR/packages/archr/tests/runemu_m3u_bom_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
RUNEMU="$(dirname "${HERE}")/sources/scripts/runemu.sh"
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
FAILED=0
if bash -n "${RUNEMU}"; then echo "ok   bash -n"; else echo "FAIL bash -n"; FAILED=1; fi

eval "$(sed -n '/^m3u_write() {/,/^}/p; /^m3u_strip_bom() {/,/^}/p' "${RUNEMU}")"
log() { :; }

check() {
  if [ "$2" = "$3" ]; then echo "ok   $1"; else
    echo "FAIL $1"; echo "     got:      $2"; echo "     expected: $3"; FAILED=1; fi
}

printf '\xef\xbb\xbfGame Disco 1.chd\nGame Disco 2.chd\n' >"${TMP}/Game.m3u"
ROMNAME="${TMP}/Game.m3u" m3u_strip_bom
check "a BOM is taken out" "$(od -An -c -N4 "${TMP}/Game.m3u" | tr -d ' ')" "Game"
check "the discs stay" "$(cat "${TMP}/Game.m3u")" "Game Disco 1.chd
Game Disco 2.chd"

printf 'Plain.chd\n' >"${TMP}/Plain.m3u"
touch -d 2020-01-01 "${TMP}/Plain.m3u"
ROMNAME="${TMP}/Plain.m3u" m3u_strip_bom
check "without a BOM the file is not touched" "$(stat -c %Y "${TMP}/Plain.m3u")" "$(date -d 2020-01-01 +%s)"

printf '\xef\xbb\xbfdisc\n' >"${TMP}/Upper.M3U"
ROMNAME="${TMP}/Upper.M3U" m3u_strip_bom
check "upper-case extension" "$(cat "${TMP}/Upper.M3U")" "disc"

printf '\xef\xbb\xbfrom\n' >"${TMP}/Game.bin"
ROMNAME="${TMP}/Game.bin" m3u_strip_bom
check "only playlists" "$(od -An -tx1 -N3 "${TMP}/Game.bin" | tr -d ' ')" "efbbbf"

echo keep >"${TMP}/system"
ln -s "${TMP}/system" "${TMP}/Link.m3u.nobom"
printf '\xef\xbb\xbfdisc\n' >"${TMP}/Link.m3u"
ROMNAME="${TMP}/Link.m3u" m3u_strip_bom
check "a planted link is not written through" "$(cat "${TMP}/Link.m3u" "${TMP}/system" | tr '\n' ' ')" "disc keep "

ROMNAME="${TMP}/Missing.m3u" m3u_strip_bom
check "a missing playlist does not stop the launch" "$?" "0"

exit "${FAILED}"
