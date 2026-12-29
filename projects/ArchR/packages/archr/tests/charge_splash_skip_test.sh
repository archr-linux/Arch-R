#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)
#
# Host test for charger_power_on in the initramfs (busybox scripts/init):
# the boot screen is left out only when archr-charge-boot will show the
# charging screen next, with the same checks (ON_SOURCE charger without the
# button, no reboot mark, fewer than 3 in a row, the screen installed).
#   bash projects/ArchR/packages/archr/tests/charge_splash_skip_test.sh
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
INIT="${HERE}/../../sysutils/busybox/scripts/init"
T=$(mktemp -d)
trap 'rm -rf "${T}"' EXIT
FAILED=0
check() {
  if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; FAILED=1; fi
}

sed -n '/^charger_power_on() {/,/^}/p' "${INIT}" >"${T}/fn.sh"
[ -s "${T}/fn.sh" ] || { echo "FAIL charger_power_on not found in ${INIT}"; exit 1; }
export CHARGE_CACHE="${T}/cache" CHARGE_REGMAP="${T}/regmap" CHARGE_SCREEN="${T}/archr-charge" CHARGE_COMPAT="${T}/compatible"
printf 'gameconsole,r36s\0rockchip,rk3326\0' >"${T}/compatible"
mkdir -p "${CHARGE_CACHE}" "${CHARGE_REGMAP}/0-0020"
echo rk817 >"${CHARGE_REGMAP}/0-0020/name"
printf '#!/bin/sh\n' >"${CHARGE_SCREEN}"
chmod +x "${CHARGE_SCREEN}"
on() { printf 'f4: 00\nf5: %s\nf6: 08\n' "$1" >"${CHARGE_REGMAP}/0-0020/registers"; }
skip() { sh -c ". '${T}/fn.sh'; charger_power_on" && echo skip || echo play; }

on 40
check "the charger alone: no boot screen" "$(skip)" "skip"
printf 'aislpc,rg43v-pro\0rockchip,rk3562\0' >"${T}/compatible"
check "RK3562, the charger alone: boot screen (the eMMC loader charged)" "$(skip)" "play"
printf 'gameconsole,r36s\0rockchip,rk3326\0' >"${T}/compatible"
on 80
check "the power button: boot screen" "$(skip)" "play"
on c0
check "charger and button: boot screen" "$(skip)" "play"
on 00
check "neither: boot screen" "$(skip)" "play"
on 40
: >"${CHARGE_CACHE}/archr-charge-boot.reboot"
check "after a reboot: boot screen" "$(skip)" "play"
rm -f "${CHARGE_CACHE}/archr-charge-boot.reboot"
echo 2 >"${CHARGE_CACHE}/archr-charge-boot"
check "2 in a row: no boot screen" "$(skip)" "skip"
echo 3 >"${CHARGE_CACHE}/archr-charge-boot"
check "3 in a row (this one boots): boot screen" "$(skip)" "play"
echo junk >"${CHARGE_CACHE}/archr-charge-boot"
check "a bad count reads 0" "$(skip)" "skip"
rm -f "${CHARGE_CACHE}/archr-charge-boot"
chmod -x "${CHARGE_SCREEN}"
check "no charging screen installed: boot screen" "$(skip)" "play"
chmod +x "${CHARGE_SCREEN}"
echo rk3562-other >"${CHARGE_REGMAP}/0-0020/name"
check "not a rk8xx PMIC: boot screen" "$(skip)" "play"
echo rk809 >"${CHARGE_REGMAP}/0-0020/name"
check "rk809: no boot screen" "$(skip)" "skip"
printf 'f4: 00\n' >"${CHARGE_REGMAP}/0-0020/registers"
check "no ON_SOURCE: boot screen" "$(skip)" "play"
rm -rf "${CHARGE_REGMAP}/0-0020"
check "no PMIC registers: boot screen" "$(skip)" "play"

exit "${FAILED}"
