#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2027-present ArchR (https://github.com/archr-linux/Arch-R)
#
# Host test: /storage/.cache/log and /storage/.tmp deleted while the console
# is on (report e1d8a05fa74c). Every game's output goes to /var/log, a bind
# of the first: without it the shell did not even start the game. The second
# holds the overlay of the cores, which an update mounts again.
#   bash projects/ArchR/packages/archr/tests/log_folder_gone_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
PKG=$(dirname "${HERE}")
RUNEMU="${PKG}/sources/scripts/runemu.sh"
HOOK="${PKG}/sources/pacman-hooks/57-archr-cores-remount.hook"
if [ -z "${INNER:-}" ]; then
  unshare -rm true 2>/dev/null || { echo "skip: no user namespaces here"; exit 0; }
  INNER=1 exec unshare -rm bash "$0"
fi
FAILED=0
TMP=$(mktemp -d)
trap 'umount -l "${TMP}/var" "${TMP}/var2" 2>/dev/null; rm -rf "${TMP}"' EXIT
check() {
  if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; FAILED=1; fi
}
eval "$(sed -n '/^function log_folder() {/,/^}/p' "${RUNEMU}")"
game() { eval echo played &>>"${OUTPUT_LOG}"; }

LOG_DIRECTORY="${TMP}/var" LOG_FILE=exec.log LOG_STORE="${TMP}/store/log"
mkdir -p "${LOG_DIRECTORY}" "${LOG_STORE}"
mount --bind "${LOG_STORE}" "${LOG_DIRECTORY}"
echo before >"${LOG_DIRECTORY}/exec.log"
OUTPUT_LOG="${LOG_DIRECTORY}/${LOG_FILE}"
log_folder 2>/dev/null
check "a log folder that is there is left alone" "$(cat "${LOG_STORE}/exec.log") ${OUTPUT_LOG##*/} $(grep -c " ${LOG_DIRECTORY} " /proc/mounts)" "before exec.log 1"

rm -rf "${TMP}/store"
game 2>/dev/null
check "without the folder a game does not even start" "$?" 1
log_folder 2>/dev/null
game
check "the folder comes back and the game runs" "$? $(cat "${LOG_DIRECTORY}/exec.log" 2>/dev/null)" "0 played"
check "... on the card, where reports read it" "$(cat "${LOG_STORE}/exec.log" 2>/dev/null)" played

# It cannot come back (a card that turned read-only): the game runs anyway.
mount() { return 1; }
LOG_DIRECTORY="${TMP}/var2" LOG_STORE="/proc/none/log"
OUTPUT_LOG="${LOG_DIRECTORY}/${LOG_FILE}"
TMPDIR=${TMP} log_folder 2>/dev/null
game
check "a folder that cannot come back does not hold the game" "$?" 0
unset -f mount
line() { grep -n -m1 -- "$1" "${RUNEMU}" | cut -d: -f1; }
check "runemu.sh looks before its first use" \
  "$((${LOOK:=$(line '^log_folder$')} > $(line '^OUTPUT_LOG=') && LOOK < $(line 'RUN_OFFSET=\$(stat')))" 1

# The hook: the overlay's folders are there before the old mount goes.
exec_line=$(sed -n 's/^Exec = //p' "${HOOK}")
check "the cores' folders are made before the unmount" \
  "$(grep -cE 'mkdir -p /storage/cores /storage/\.tmp/cores-workdir.*umount -l /tmp/cores' <<<"${exec_line}")" 1
exit ${FAILED}
