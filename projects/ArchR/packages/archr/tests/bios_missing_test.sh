#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2027-present ArchR (https://github.com/archr-linux/Arch-R)
# A game that closes as soon as it opens, on a system that does not start
# without its BIOS and has none, says so in a toast (reports of Famicom Disk
# System games: 17 tries in 5 consoles, nothing on the screen):
#   bash projects/ArchR/packages/archr/tests/bios_missing_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SYSTEMS="${HERE}/../sources/scripts/archr-systems"
RUNEMU="${HERE}/../sources/scripts/runemu.sh"
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
FAILED=0
check() {
  if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; FAILED=1; fi
}
B="${TMP}/storage/roms/bios"
mkdir -p "${B}" "${TMP}"/storage/roms/{fds,neogeo,psx,snes,segacd}
missing() { ARCHR_SYSTEMS_ROOT="${TMP}" python3 "${SYSTEMS}" --missing "$@"; }
check "the file a system does not start without" "$(missing fds)" "disksys.rom"
check "several files: the first, as an example" "$(missing segacd | wc -w)" 1
check "a core with a free BIOS inside" "$(missing psx)" ""
check "a system without a BIOS" "$(missing snes)" ""
check "a system nobody knows" "$(missing nothing; echo "rc=$?")" "rc=0"
echo x >"${B}/disksys.rom"
check "a file that is there, even a wrong one, is not missing" "$(missing fds)" ""
check "neogeo.zip nowhere" "$(missing neogeo "${TMP}/storage/roms/neogeo")" "neogeo.zip"
echo x >"${TMP}/storage/roms/neogeo/neogeo.zip"
check "neogeo.zip beside the game: the core finds it" "$(missing neogeo "${TMP}/storage/roms/neogeo")" ""

# runemu.sh's part.
archr-systems() { echo "$*" >>"${TMP}/asked"; echo "${ANSWER}"; }
archr-toast() { echo "$*" >>"${TMP}/toast"; }
get_setting() { echo "${LANGUAGE_SET}"; }
eval "$(sed -n '/^function bios_check() {/,/^}/p' "${RUNEMU}")"
LANGUAGE_SET=pt_BR PLATFORM=fds ROMNAME="/storage/roms/fds/Zelda no Densetsu.fds" ANSWER=disksys.rom
run() { EXPLAINED=""; rm -f "${TMP}/toast" "${TMP}/asked"; : >"${TMP}/toast"; bios_check "$@"; }
run 1 2
check "a game that closed at once: one toast" "$(wc -l <"${TMP}/toast")" 1
check "... with the game and the file" "$(grep -c 'Zelda no Densetsu.*disksys.rom' "${TMP}/toast")" 1
check "... asked for the system and the game's folder" "$(cat "${TMP}/asked")" "--missing fds /storage/roms/fds"
run 0 2
check "a clean exit: nothing, and nothing is asked" "$(cat "${TMP}/toast" "${TMP}/asked" 2>/dev/null)" ""
run 1 60
check "a game that was played: nothing" "$(cat "${TMP}/toast" "${TMP}/asked" 2>/dev/null)" ""
ANSWER=""
run 1 2
check "the BIOS is there: nothing" "$(cat "${TMP}/toast")" ""
ANSWER=disksys.rom PLATFORM=ports
run 1 2
check "a port has no BIOS" "$(cat "${TMP}/toast" "${TMP}/asked" 2>/dev/null)" ""
PLATFORM=fds
for LANGUAGE_SET in pt_BR en_US es_ES ru_RU de_DE zh_CN; do run 1 2; cat "${TMP}/toast"; done >"${TMP}/all"
check "six languages" "$(sort -u "${TMP}/all" | grep -c disksys.rom)" 6
ANSWER=disksys.rom EXPLAINED=""
run 1 2
check "a run that was explained is marked" "${EXPLAINED}" 1
ANSWER="" EXPLAINED=""
run 1 2
check "... and only then" "${EXPLAINED}" ""
# The end of runemu.sh: what it tells the launcher.
run_after() { EXPLAINED=1; : >"${TMP}/toast"; ANSWER=disksys.rom bios_check 1 2; cat "${TMP}/toast"; }
check "one notice is enough" "$(run_after)" ""
ending() { # ret_error, REPORT[0], EXPLAINED
  (
    ret_error=$1 REPORT=("$2") EXPLAINED=$3 VERBOSE=false
    log() { :; }
    quit() { echo "$1"; }
    eval "$(sed -n '/^### A port (or Windows game) that failed is explained/,$p' "${RUNEMU}")"
  )
}
check "no second message from the launcher" "$(ending 1 game 1)" 0
check "a failure nobody explained is still told" "$(ending 1 game "")" 1
check "a port, as before" "$(ending 1 port "")" 0
check "runemu.sh calls it after the run" "$(grep -c '^bios_check "${ret_error}" ' "${RUNEMU}")" 1
exit ${FAILED}
