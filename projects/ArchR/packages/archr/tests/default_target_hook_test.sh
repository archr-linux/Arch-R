#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)
#
# systemd's package owns default.target (-> graphical.target); only the
# image points it at archr.target. An update that carried systemd left the
# console with no UI (seen on the .22, 23/12). The pacman hook puts the
# link back after any transaction that writes it.
#   bash projects/ArchR/packages/archr/tests/default_target_hook_test.sh
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT="${HERE}/../sources/scripts/archr-default-target"
HOOK="${HERE}/../sources/pacman-hooks/49-archr-default-target.hook"
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
FAILED=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1 (got '$2', expected '$3')"; FAILED=1; fi; }
D="${TMP}/usr/lib/systemd/system"
mkdir -p "${D}"
touch "${D}/archr.target" "${D}/graphical.target"
ln -s graphical.target "${D}/default.target"
ARCHR_ROOT="${TMP}" sh "${SCRIPT}"
check "graphical.target goes back to archr.target" "$(readlink "${D}/default.target")" "archr.target"
ARCHR_ROOT="${TMP}" sh "${SCRIPT}"
check "already right: left as it is" "$(readlink "${D}/default.target")" "archr.target"
rm "${D}/archr.target"; ln -sfn graphical.target "${D}/default.target"
ARCHR_ROOT="${TMP}" sh "${SCRIPT}"
check "no archr.target: never a dangling link" "$(readlink "${D}/default.target")" "graphical.target"
check "hook watches default.target" "$(grep -c '^Target = usr/lib/systemd/system/default.target$' "${HOOK}")" "1"
check "hook runs after the transaction" "$(grep -c '^When = PostTransaction$' "${HOOK}")" "1"
check "hook runs the script" "$(grep -c '^Exec = /usr/bin/archr-default-target$' "${HOOK}")" "1"
exit ${FAILED}
