#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2027-present ArchR (https://github.com/archr-linux/Arch-R)
#
# Host test for runemu.sh m3u_find_discs and m3u_check: a playlist that
# names its discs by another system's path ("/_hidden/multi-disc/Xenogears
# (USA) (Disc 1).chd", reports of 01/01/2027) closed the game in 3 s with
# "ended with error (1)". The discs are looked for where the card has them,
# and a disc that is missing is named on the screen.
#   bash projects/ArchR/packages/archr/tests/runemu_m3u_discs_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
RUNEMU="$(dirname "${HERE}")/sources/scripts/runemu.sh"
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
FAILED=0
eval "$(sed -n '/^m3u_write() {/,/^}/p; /^m3u_missing() {/,/^}/p; /^m3u_find_discs() {/,/^}/p; /^function m3u_check() {/,/^}/p' "${RUNEMU}")"
log() { :; }
archr-toast() { echo "$*" >>"${TMP}/toast"; }
get_setting() { echo "${LANGUAGE_SET:-pt_BR}"; }
check() {
  if [ "$2" = "$3" ]; then echo "ok   $1"; else
    echo "FAIL $1"; echo "     got:      $2"; echo "     expected: $3"; FAILED=1; fi
}
PSX="${TMP}/roms/psx"
mkdir -p "${PSX}/discs" "${TMP}/_hidden/multi-disc" "${TMP}/roms/shared"
touch "${PSX}/A (Disc 1).chd" "${PSX}/A (Disc 2).chd" "${PSX}/discs/B 1.cue" \
  "${TMP}/_hidden/multi-disc/X (Disc 1).chd" "${TMP}/roms/shared/C 1.chd"
find_discs() { # the playlist's text
  printf '%b' "$1" >"${PSX}/Game.m3u"
  touch -d 2020-01-01 "${PSX}/Game.m3u"
  ROMNAME="${PSX}/Game.m3u" m3u_find_discs
  RC=$?
  cat "${PSX}/Game.m3u"
}
touched() { [ "$(stat -c %Y "${PSX}/Game.m3u")" = "$(date -d 2020-01-01 +%s)" ] && echo no || echo yes; }

check "a path from another system: the disc beside the playlist" \
  "$(find_discs '/roms/PS1/A (Disc 1).chd\n/roms/PS1/A (Disc 2).chd\n')" "A (Disc 1).chd
A (Disc 2).chd"
check "a folder of the card's root" "$(find_discs '/_hidden/multi-disc/X (Disc 1).chd\n')" "../../_hidden/multi-disc/X (Disc 1).chd"
check "... and the disc opens from there" "$(cd "${PSX}" && [ -f "$(cat Game.m3u)" ] && echo yes)" yes
check "a folder beside the system's" "$(find_discs '/shared/C 1.chd\n')" "../shared/C 1.chd"
check "a Windows path" "$(find_discs 'D:\\discs\\B 1.cue\r\n')" "discs/B 1.cue"
check "the rest of the file stays" "$(find_discs '#EXTM3U\n\n/x/A (Disc 1).chd\nA (Disc 2).chd\n')" "#EXTM3U

A (Disc 1).chd
A (Disc 2).chd"
check "no newline at the end: the last disc counts" "$(find_discs '/x/A (Disc 1).chd')" "A (Disc 1).chd"

find_discs 'A (Disc 1).chd\nA (Disc 2).chd\n' >/dev/null
check "a playlist that is right is not written" "$(touched)" no
find_discs '/nowhere/Z (Disc 1).chd\n' >/dev/null
check "a disc that is nowhere: not written" "$(touched) $(cat "${PSX}/Game.m3u")" "no /nowhere/Z (Disc 1).chd"
find_discs "${PSX}/A (Disc 1).chd\n" >/dev/null
check "a full path that is there is left alone" "$(touched)" no
ROMNAME="${TMP}/none.m3u" m3u_find_discs
check "a missing playlist does not stop the launch" "$?" 0
printf '/x/A (Disc 1).chd\n' >"${PSX}/Game.cue"
ROMNAME="${PSX}/Game.cue" m3u_find_discs
check "only playlists" "$(cat "${PSX}/Game.cue")" '/x/A (Disc 1).chd'

# A card from someone else: a link with the temporary file's name.
echo keep >"${TMP}/system"
ln -s "${TMP}/system" "${PSX}/Game.m3u.discs"
check "a planted link is not written through" "$(find_discs '/x/A (Disc 1).chd\n') $(cat "${TMP}/system")" "A (Disc 1).chd keep"
check "nothing is left behind" "$(ls -A "${PSX}" | grep -vxE 'A .*|discs|Game\.(m3u|m3u\.discs|cue)')" ""

# The notice.
run() { # playlist, EXIT, SECONDS
  printf '%b' "$1" >"${PSX}/Xeno.m3u"; : >"${TMP}/toast"; EXPLAINED=""
  ROMNAME="${PSX}/Xeno.m3u" m3u_check "$2" "$3"
}
run 'A (Disc 1).chd\n/h/X (Disc 2).chd\n/h/X (Disc 3).chd\n' 1 3
check "the first disc missing is named, once" "$(wc -l <"${TMP}/toast") $(grep -c 'Xeno.*X (Disc 2).chd' "${TMP}/toast")" "1 1"
check "... and the launcher says nothing more" "${EXPLAINED}" 1
run '/h/X (Disc 2).chd\n' 0 3; check "a clean exit: nothing" "$(cat "${TMP}/toast")${EXPLAINED}" ""
run '/h/X (Disc 2).chd\n' 1 300; check "a game that was played: nothing" "$(cat "${TMP}/toast")${EXPLAINED}" ""
run '#EXTM3U\nA (Disc 1).chd\r\n' 1 3; check "the discs are there: nothing" "$(cat "${TMP}/toast")${EXPLAINED}" ""
printf '/h/X (Disc 2).chd\n' >"${PSX}/Xeno.cue"; : >"${TMP}/toast"
ROMNAME="${PSX}/Xeno.cue" m3u_check 1 3; check "not a playlist: nothing" "$(cat "${TMP}/toast")" ""
for LANGUAGE_SET in pt_BR en_US es_ES ru_RU de_DE zh_CN; do run '/h/X.chd\n' 1 3; cat "${TMP}/toast"; done >"${TMP}/all"
check "six languages" "$(sort -u "${TMP}/all" | wc -l)" 6

at() { grep -n "$1" "${RUNEMU}" | head -n 1 | cut -d: -f1; }
check "the discs are looked for before the game" "$([ "$(at '^m3u_find_discs$')" -gt "$(at '^m3u_strip_bom$')" ] && echo yes)" yes
check "the notice comes before the BIOS one" "$([ "$(at '^m3u_check "')" -lt "$(at '^bios_check "')" ] && echo yes)" yes
exit "${FAILED}"
