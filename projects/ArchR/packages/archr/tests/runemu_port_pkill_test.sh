#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2027-present ArchR (https://github.com/archr-linux/Arch-R)
#
# Host test: a port that closes itself with PortMaster's gptokeyb ("pkill -f
# NAME") does not take runemu.sh along. With the port's path among its
# arguments runemu.sh died too and nothing after the game ran: the screen
# stayed with the console, the run stayed marked (Switchfin 2027-01-02).
#   bash projects/ArchR/packages/archr/tests/runemu_port_pkill_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
RUNEMU="$(dirname "${HERE}")/sources/scripts/runemu.sh"
FAILED=0
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
check() {
  if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; FAILED=1; fi
}
# A runner with runemu.sh's own first lines, and a game that waits.
{
  echo '#!/bin/bash'
  sed -n '/^# PORT ARGUMENTS/,/^# END PORT ARGUMENTS/p' "${RUNEMU}"
  cat <<'BODY'
D=$(dirname "$0")
printf '%s\n' "$@" >"${D}/args"
tr '\0' ' ' </proc/$$/cmdline >"${D}/cmdline"
env | grep -c '^RUNEMU_ARGV' >"${D}/env"
bash "$1" </dev/null
echo "after $?" >"${D}/after"
BODY
} >"${TMP}/runemu.sh"
chmod +x "${TMP}/runemu.sh"
NAME="Port${RANDOM}x${RANDOM}"
GAME="${TMP}/it's a \$(${NAME}) 星.sh"
printf '#!/bin/bash\necho up >"%s/up"\nsleep 20 &\nwait\n' "${TMP}" >"${GAME}"

"${TMP}/runemu.sh" "${GAME}" -Pports --core=portmaster "--controllers= -p1index 0 " "" 2>/dev/null &
RUNNER=$!
for _ in {1..100}; do [ -e "${TMP}/up" ] && break; sleep 0.05; done
check "the port runs" "$(cat "${TMP}/up" 2>/dev/null)" up
pkill -f "${NAME}"
for _ in {1..40}; do [ -e "${TMP}/after" ] && break; sleep 0.05; done
check "the port's pkill leaves the runner" "$(cat "${TMP}/after" 2>/dev/null)" "after 143"
wait "${RUNNER}" 2>/dev/null
check "... with every argument as given" "$(cat "${TMP}/args")" "$(printf '%s\n' "${GAME}" -Pports --core=portmaster "--controllers= -p1index 0 " "")"
check "... and still found as runemu.sh" "$(grep -c "${TMP}/runemu.sh" "${TMP}/cmdline")" 1
check "... and the game does not get them" "$(cat "${TMP}/env")" 0

: >"${TMP}/rom.nes"
"${TMP}/runemu.sh" "${TMP}/rom.nes" -Pnes --core=nestopia 2>/dev/null
check "a game that is no port keeps its command line (vertical-check reads it)" \
  "$(grep -c -- 'rom.nes -Pnes --core=nestopia' "${TMP}/cmdline")" 1
pkill -f "${TMP}/nothing-left" 2>/dev/null
exit ${FAILED}
