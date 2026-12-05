#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)
#
# Host test for runemu.sh's legacy_args: a frontend that puts the flags
# first (-P nes -C nestopia -E retroarch <rom>) gets the game first and the
# flags in runemu's own form; the order of the rest is kept.
#   bash projects/ArchR/packages/archr/tests/runemu_legacy_args_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
PKG=$(dirname "${HERE}")
RUNEMU="${PKG}/sources/scripts/runemu.sh"
FAILED=0

check() {
  if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; FAILED=1; fi
}
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
mkdir -p "${TMP}/nes"
ROM="${TMP}/nes/星际魂斗罗 (a b).zip"
: >"${ROM}"

eval "$(sed -n '/^function legacy_args() {/,/^}/p' "${RUNEMU}")"
check "legacy_args is defined" 'declare -F legacy_args >/dev/null'
check "only a line that starts with a flag is reordered" \
  "grep -q '^if \\[ \"\\\${1#-}\" != \"\\\${1}\" \\]; then\$' \"\${RUNEMU}\""

joined() { local IFS='|'; echo "${NORMARGS[*]}"; }

legacy_args -P nes -C nestopia -E retroarch "${ROM}"
check "report bf08d4b8: game first, flags in runemu form" \
  '[ "$(joined)" = "${ROM}|-Pnes|--core=nestopia|--emulator=retroarch" ]'

legacy_args -Pnes --core=fceumm "${ROM}" --controllers=" -p1index 0"
check "joined flags and the rest keep their order" \
  '[ "$(joined)" = "${ROM}|-Pnes|--core=fceumm|--controllers= -p1index 0" ]'

legacy_args -P nes --nick "Dou Teles" -C nestopia "${ROM}"
check "a flag's value is not the game" \
  '[ "$(joined)" = "${ROM}|-Pnes|--nick|Dou Teles|--core=nestopia" ]'

legacy_args -P nes -C nestopia /storage/roms/nes/absent.zip
check "a game that is not on this card: the last bare word" \
  '[ "$(joined)" = "/storage/roms/nes/absent.zip|-Pnes|--core=nestopia" ]'

legacy_args -P nes "${ROM}" -E retroarch
check "the game in the middle" \
  '[ "$(joined)" = "${ROM}|-Pnes|--emulator=retroarch" ]'

legacy_args -P
check "a lone flag: no game, no flag" '[ "$(joined)" = "" ] && [ ${#NORMARGS[@]} -eq 1 ]'

exit ${FAILED}
