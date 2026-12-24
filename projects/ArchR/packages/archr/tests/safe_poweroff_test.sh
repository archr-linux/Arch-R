#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)
#
# Host test for archr-safe-poweroff (FN + Power held): the steps it runs with
# and without a game, and that it waits for an update and gives up on one
# that does not end.
#   bash projects/ArchR/packages/archr/tests/safe_poweroff_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT="${HERE}/../sources/scripts/archr-safe-poweroff"
TMP=$(mktemp -d)
GAME=
HOLDER=
cleanup() {
  [ -n "${GAME}" ] && kill "${GAME}" 2>/dev/null
  [ -n "${HOLDER}" ] && kill "${HOLDER}" 2>/dev/null
  rm -rf "${TMP}"
}
trap cleanup EXIT
FAILED=0
check() {
  if [ "${2}" = "${3}" ]; then echo "ok   ${1}"; else echo "FAIL ${1}: got '${2}', want '${3}'"; FAILED=1; fi
}
steps() {
  ARCHR_SAFE_POWEROFF_TEST=1 UPDATE_LOCK="${TMP}/update.lock" SAVE_EXIT=save-exit \
    RUNEMU="${TMP}/runemu.sh" UPDATE_WAIT="${1:-600}" bash "${SCRIPT}" 2>&1 |
    grep -v '^archr-safe-poweroff:' | tr '\n' ';'
}

check "no game: sync and power off" "$(steps)" "sync;systemctl poweroff;"

bash -c "exec -a '${TMP}/runemu.sh' sleep 60" &
GAME=$!
sleep 0.2
check "a game: saved and closed first" "$(steps)" "save-exit suspend;sync;systemctl poweroff;"
kill "${GAME}"
wait "${GAME}" 2>/dev/null
GAME=

# An update holds the lock 2 s: the power off waits, then goes.
touch "${TMP}/update.lock"
flock "${TMP}/update.lock" sleep 2 &
HOLDER=$!
sleep 0.2
START=$(date +%s)
check "an update: waits for it, then powers off" "$(steps)" "sync;systemctl poweroff;"
check "it waited" "$([ $(($(date +%s) - START)) -ge 1 ] && echo yes)" yes
wait "${HOLDER}" 2>/dev/null
HOLDER=

flock "${TMP}/update.lock" sleep 5 &
HOLDER=$!
sleep 0.2
check "an update that does not end: no power off" "$(steps 1)" ""
kill "${HOLDER}"
wait "${HOLDER}" 2>/dev/null
HOLDER=

exit ${FAILED}
