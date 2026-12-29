#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)
#
# Host test for archr-charge-boot: a power-on by the charger alone shows the
# charging screen (POWER held boots, the charger pulled out powers off, a
# screen that fails powers off as before), a power-on by the button boots,
# and a reboot boots whatever the PMIC's ON_SOURCE still says (a reboot is
# no power-on, the register keeps the cause of the power-on before it).
set -u
SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/sources/scripts/archr-charge-boot"
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
FAILED=0
check() {
  if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; FAILED=1; fi
}

export REGMAP="${TMP}/regmap" CACHE="${TMP}/cache" SYSFS="${TMP}/sys" DT_COMPAT="${TMP}/compatible"
printf 'gameconsole,r36s\0rockchip,rk3326\0' >"${TMP}/compatible"
# No charging screen until the tests below install one: today's behaviour.
export CHARGE_SCREEN="${TMP}/bin/archr-charge" SPLASH="${TMP}/bin/archr-splash"
mkdir -p "${REGMAP}/0-0020" "${TMP}/bin"
echo rk817 >"${REGMAP}/0-0020/name"
# systemctl: "poweroff" leaves a trace; "list-jobs" prints ${TMP}/jobs.
cat >"${TMP}/bin/systemctl" <<EOF
#!/bin/sh
case "\$*" in
  *poweroff*) echo off >>"${TMP}/powered-off" ;;
  *list-jobs*) cat "${TMP}/jobs" 2>/dev/null ;;
esac
EOF
chmod +x "${TMP}/bin/systemctl"
export PATH="${TMP}/bin:${PATH}"

on() { printf 'f4: 00\nf5: %s\nf6: 08\n' "$1" >"${REGMAP}/0-0020/registers"; }
boot() { rm -f "${TMP}/powered-off"; sh "${SCRIPT}"; [ -e "${TMP}/powered-off" ] && echo off || echo up; }

on 80
check "the power button: boots" "$(boot)" "up"
on 40
printf 'aislpc,rg43v-pro\0rockchip,rk3562\0' >"${TMP}/compatible"
check "RK3562, the charger alone: boots (the eMMC loader showed its screen)" "$(boot)" "up"
check "  and leaves no count" "$([ -e "${CACHE}/archr-charge-boot" ] && echo yes || echo no)" "no"
printf 'gameconsole,r36s\0rockchip,rk3326\0' >"${TMP}/compatible"
on 40
check "the charger alone: goes off again" "$(boot)" "off"

# The way down to a reboot: the reboot job is queued.
printf '%s\n' "1234 reboot.target start waiting" "1235 systemd-reboot.service start waiting" >"${TMP}/jobs"
sh "${SCRIPT}" stop
check "stop before a reboot leaves the mark" "$([ -e "${CACHE}/archr-charge-boot.reboot" ] && echo yes)" "yes"
check "a reboot boots although ON_SOURCE still says charger" "$(boot)" "up"
check "the mark is used once" "$([ -e "${CACHE}/archr-charge-boot.reboot" ] && echo yes || echo no)" "no"
check "the next charger power-on goes off again" "$(boot)" "off"

# The way down to a power-off: no mark.
rm -f "${CACHE}/archr-charge-boot"
printf '%s\n' "1236 poweroff.target start waiting" >"${TMP}/jobs"
sh "${SCRIPT}" stop
check "stop before a power-off leaves no mark" "$([ -e "${CACHE}/archr-charge-boot.reboot" ] && echo yes || echo no)" "no"

# A register stuck on "charger": the 4th power-on in a row boots.
rm -f "${CACHE}/archr-charge-boot"
r=""; for _ in 1 2 3 4; do r="${r}$(boot) "; done
check "a stuck register blocks 3 boots at most" "${r}" "off off off up "
rm -f "${CACHE}/archr-charge-boot"

### The charging screen. The fake exits with ${TMP}/screen-rc, leaves a
### trace and turns the screen off; the fake splash records its calls
### ("msg" says no splash is running).
mkdir -p "${SYSFS}/class/backlight/bl" "${SYSFS}/class/graphics/fb0"
cat >"${TMP}/bin/archr-charge" <<EOF
#!/bin/sh
echo run >>"${TMP}/screen-ran"
echo 4 >"${SYSFS}/class/backlight/bl/bl_power"
echo 4 >"${SYSFS}/class/graphics/fb0/blank"
exit \$(cat "${TMP}/screen-rc")
EOF
cat >"${TMP}/bin/archr-splash" <<EOF
#!/bin/sh
echo "\$1" >>"${TMP}/splash-calls"
[ "\$1" = msg ] && exit 1
exit 0
EOF
chmod +x "${TMP}/bin/archr-charge" "${TMP}/bin/archr-splash"
screen() { echo "$1" >"${TMP}/screen-rc"; rm -f "${TMP}/screen-ran" "${TMP}/splash-calls"; boot; }
ran() { [ -e "${TMP}/screen-ran" ] && echo yes || echo no; }
count() { cat "${CACHE}/archr-charge-boot" 2>/dev/null || echo none; }
starts() { grep -c '^start$' "${TMP}/splash-calls" 2>/dev/null; }

on 40
check "charger alone, POWER held on the screen: boots" "$(screen 0)" "up"
check "  the screen ran" "$(ran)" "yes"
check "  the screen is lit again" "$(cat "${SYSFS}/class/backlight/bl/bl_power") $(cat "${SYSFS}/class/graphics/fb0/blank")" "0 0"
check "  the boot screen comes back" "$(starts)" "1"
check "  the initramfs boot screen was told to quit first" "$(head -n 1 "${TMP}/splash-calls")" "quit"
check "  booting clears the count" "$(count)" "none"
check "charger pulled out: powers off" "$(screen 3)" "off"
check "  the screen ran" "$(ran)" "yes"
check "  a charge that ended clears the count" "$(count)" "none"
check "  no boot screen" "$(starts)" "0"
r=""; for _ in 1 2 3 4 5; do r="${r}$(screen 3) "; done
check "  charge after charge never boots on its own" "${r}" "off off off off off "
check "no charger seen: powers off" "$(screen 4)" "off"
check "  and counts" "$(count)" "1"
rm -f "${CACHE}/archr-charge-boot"
check "screen fails: powers off, as before" "$(screen 1)" "off"
check "  and counts" "$(count)" "1"
check "screen killed (its watchdog): powers off" "$(screen 142)" "off"
rm -f "${CACHE}/archr-charge-boot"
r=""; for _ in 1 2 3 4; do r="${r}$(screen 1) "; done
check "a failing screen blocks 3 boots at most" "${r}" "off off off up "
check "  the 4th boots without the screen" "$(ran)" "no"
on 80
check "the power button: boots, no screen" "$(screen 3)" "up"
check "  the screen did not run" "$(ran)" "no"
on 40
printf '%s\n' "1234 reboot.target start waiting" >"${TMP}/jobs"
sh "${SCRIPT}" stop
check "a reboot: boots, no screen" "$(screen 3)" "up"
check "  the screen did not run" "$(ran)" "no"
chmod -x "${TMP}/bin/archr-charge"
rm -f "${CACHE}/archr-charge-boot"
check "no charging screen installed: powers off, as before" "$(screen 0)" "off"
check "  and counts" "$(count)" "1"

exit "${FAILED}"
