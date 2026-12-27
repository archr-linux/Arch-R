#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)
#
# Host test for archr-charge-boot: a power-on by the charger alone goes off
# again, a power-on by the button boots, and a reboot boots whatever the
# PMIC's ON_SOURCE still says (a reboot is no power-on, the register keeps
# the cause of the power-on before it).
set -u
SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/sources/scripts/archr-charge-boot"
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
FAILED=0
check() {
  if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; FAILED=1; fi
}

export REGMAP="${TMP}/regmap" CACHE="${TMP}/cache"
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

exit "${FAILED}"
