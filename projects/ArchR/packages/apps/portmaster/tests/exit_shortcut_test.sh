#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2027 ArchR (https://github.com/archr-linux/Arch-R)
#
# Host test: the exit shortcut (input_sense: killall with what set_kill
# wrote) names the process start_portmaster.sh really starts, and set_kill
# leaves the name in the journal for the error reports.
#   bash projects/ArchR/packages/apps/portmaster/tests/exit_shortcut_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
START="${HERE}/../scripts/start_portmaster.sh"
FUNCTIONS="${HERE}/../../../archr/profile.d/001-functions"
FAILED=0
check() {
  if [ "$2" = "$3" ]; then echo "ok   $1"; else
    echo "FAIL $1"; echo "     got:      $2"; echo "     expected: $3"; FAILED=1; fi
}
kill_name=$(sed -n 's/^set_kill set "\(.*\)"/\1/p' "${START}")
started=$(sed -n 's/^\.\/\([^ ]*\).*/\1/p' "${START}")
check "the shortcut names what is started" "${kill_name}" "${started}"

TMP=$(mktemp -d)
trap 'rm -r "${TMP}"' EXIT
sed -n '/^function set_kill() {/,/^}/p' "${FUNCTIONS}" | sed "s#/tmp/.process-kill-data#${TMP}/kill#g" >"${TMP}/f"
(
  logger() { echo "$*" >>"${TMP}/log"; }
  . "${TMP}/f"
  set_kill set "-9 melonDS"
)
check "set_kill writes the name" "$(cat "${TMP}/kill")" "-9 melonDS"
check "set_kill says it in the journal" "$(cat "${TMP}/log" 2>/dev/null)" "-t archr-app -- opened: -9 melonDS"
exit ${FAILED}
