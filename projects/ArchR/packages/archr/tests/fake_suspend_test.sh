#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2027-present ArchR (https://github.com/archr-linux/Arch-R)
#
# Host test for archr-fake-suspend with the power button heard twice (the
# contact bounces 7 to 350 ms apart, or an impatient second press): the
# screen, the inputs and the speed must end as the first press asked.
#   bash projects/ArchR/packages/archr/tests/fake_suspend_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
TMP=$(mktemp -d)
cleanup() {
  for p in $(pgrep -f "${TMP}/"); do kill -9 "${p}" 2>/dev/null; done
  rm -rf "${TMP}"
}
trap cleanup EXIT
FAILED=0
check() {
  if [ "${2}" = "${3}" ]; then echo "ok   ${1}"; else echo "FAIL ${1}: got '${2}', want '${3}'"; FAILED=1; fi
}

mkdir -p "${TMP}"/{bin,run,cfg,dev/input,sys/class/backlight/bl,sys/class/input/event3/device} \
  "${TMP}"/sys/class/power_supply/battery "${TMP}"/sys/devices/system/cpu/{cpu0,cpu1,cpufreq/policy0} "${TMP}/gpu"
sed -e "s#/etc/profile#${TMP}/profile#; s#/var/run/#${TMP}/run/#g; s#/usr/bin/#${TMP}/bin/#g" \
    -e "s#/sys/#${TMP}/sys/#g; s#/dev/input/#${TMP}/dev/input/#g; s#/run/archr-update#${TMP}/run/archr-update#" \
    "${HERE}/../sources/scripts/archr-fake-suspend" > "${TMP}/archr-fake-suspend"
touch "${TMP}/dev/input/event3"
echo pad > "${TMP}/sys/class/input/event3/device/name"
echo Discharging > "${TMP}/sys/class/power_supply/battery/status"

# The profile costs the console 0.3 s awake and more asleep.
cat > "${TMP}/profile" <<P
sleep 0.3
UI_SERVICE=sway.service
CPU_FREQ=${TMP}/sys/devices/system/cpu/cpufreq/policy0
GPU_FREQ=${TMP}/gpu
get_setting() { cat "${TMP}/cfg/\$1" 2>/dev/null; }
set_setting() { echo "\$2" > "${TMP}/cfg/\$1"; }
del_setting() { rm -f "${TMP}/cfg/\$1"; }
set_cpu_gov() { echo "\$1" > "\${CPU_FREQ}/scaling_governor"; }
set_gpu_gov() { echo "\$1" > "\${GPU_FREQ}/governor"; }
log() { :; }
P
stub() { printf '#!/bin/bash\n%s\n' "${2}" > "${TMP}/bin/${1}"; chmod +x "${TMP}/bin/${1}"; }
stub renice :
stub pactl :
stub swaymsg "sleep 0.1; echo \"\${*##* }\" > '${TMP}/screen'"
stub evtest "exec -a '${TMP}/grabbed' sleep 30"
stub pgrep "case \"\$*\" in *evtest*) exec $(command -v pgrep) -f '^${TMP}/grabbed';; esac; exit 1"
stub killall "for p in \$($(command -v pgrep) -f 'bash ${TMP}/archr-fake-suspend'); do kill \$p; done"
stub ledcontrol "sleep \$(cat '${TMP}/slow' 2>/dev/null || echo 0.1)"
# A light that goes on blinking on its own after the wake.
stub archr-leds "sleep 30 &"

press() { PATH="${TMP}/bin:${PATH}" bash "${TMP}/archr-fake-suspend" power >/dev/null 2>&1 & }
state() {
  local grabbed
  grabbed=$(pgrep -fc "^${TMP}/grabbed")
  echo "screen $(cat "${TMP}/screen") light $(cat "${TMP}/sys/class/backlight/bl/bl_power")" \
    "core $(cat "${TMP}/sys/devices/system/cpu/cpu1/online") $(cat "${TMP}/sys/devices/system/cpu/cpufreq/policy0/scaling_governor")" \
    "grabbed ${grabbed} sleepers $(ls "${TMP}/run" | grep -c 'shutdown-delay')"
}
AWAKE="screen on light 0 core 1 ondemand grabbed 0 sleepers 0"
ASLEEP="screen off light 4 core 0 powersave grabbed 1 sleepers 1"
# Awake, nothing left from the case before.
fresh() {
  for p in $(pgrep -f "${TMP}/(archr-fake-suspend|grabbed|hold)"); do kill -9 "${p}" 2>/dev/null; done
  rm -f "${TMP}"/run/* "${TMP}"/cfg/* "${TMP}/slow"
  echo on > "${TMP}/screen"
  echo 0 > "${TMP}/sys/class/backlight/bl/bl_power"
  echo 1 > "${TMP}/sys/devices/system/cpu/cpu1/online"
  echo ondemand > "${TMP}/sys/devices/system/cpu/cpufreq/policy0/scaling_governor"
  echo simple_ondemand > "${TMP}/gpu/governor"
}

fresh
press; sleep 2
check "one press: asleep" "$(state)" "${ASLEEP}"
press; sleep 2
check "one press more: awake" "$(state)" "${AWAKE}"
press; sleep 2
check "and asleep again" "$(state)" "${ASLEEP}"

fresh
press; sleep 0.03; press; sleep 2.5
check "the press heard twice: asleep, once" "$(state)" "${ASLEEP}"
press; sleep 2
check "then one press: awake at its own speed" "$(state)" "${AWAKE}"

fresh
press; sleep 0.45; press; sleep 2.5
check "the contact bounces 0.45 s later: still asleep" "$(state)" "${ASLEEP}"

for gap in 0.03 0.35 0.7; do
  fresh
  press; sleep 2
  press; sleep "${gap}"; press; sleep 2.5
  check "a second press ${gap} s into the wake: awake" "$(state)" "${AWAKE}"
done

fresh
echo 3 > "${TMP}/slow"
press; sleep 1.6; press; sleep 4
check "a press while still going to sleep: awake" "$(state)" "${AWAKE}"

fresh
bash -c "exec 9>>'${TMP}/run/archr-fake-suspend.press'; flock 9; exec -a '${TMP}/hold' sleep 30" &
sleep 0.2
touch -d '30 seconds ago' "${TMP}/run/archr-fake-suspend.press"
press; sleep 2
check "a press that hung long ago does not hold the button" "$(state)" "${ASLEEP}"

exit "${FAILED}"
