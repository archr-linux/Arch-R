#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2025-present ArchR (https://github.com/archr-linux/Arch-R)
#
# Host test for the input_sense inactivity suspend and the switcher shortcut:
# runs the real script with stub udevadm/evtest/systemd-run, a temporary
# system.cfg and minutes shortened to seconds.
#   bash projects/ArchR/packages/sysutils/system-utils/tests/input_sense_idle_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
PKG=$(dirname "${HERE}")
FUNCTIONS="${PKG}/../../archr/profile.d/001-functions"
SCRIPT="${PKG}/sources/scripts/input_sense"
TMP=$(mktemp -d)
GAME=
cleanup() {
  [ -n "${GAME}" ] && kill "${GAME}" 2>/dev/null
  rm -rf "${TMP}"
}
trap cleanup EXIT
FAILED=0
mkdir "${TMP}/bin"

cat >"${TMP}/profile" <<PROFILE
. "${FUNCTIONS}"
J_CONF="${TMP}/system.cfg"
log() { :; }
FAKE_SUSPEND="${TMP}/bin/suspend"
FAKE_SUSPEND_FLAG="${TMP}/suspended.flag"
HOTKEYS_PAUSED_FLAG="${TMP}/paused.flag"
IDLE_UNIT=1
REPORT_HOLD=1
POWEROFF_HOLD=1
RUNEMU="${TMP}/runemu.sh"
PATH="${TMP}/bin:\${PATH}"
PROFILE
export INPUT_SENSE_PROFILE="${TMP}/profile"

# The first device asked about is the keys, every other one a joystick.
cat >"${TMP}/bin/udevadm" <<STUB
#!/bin/bash
if mkdir "${TMP}/udev.first" 2>/dev/null; then
  echo "E: ID_INPUT_KEY=1"
else
  echo "E: ID_INPUT_JOYSTICK=1"
fi
echo "E: DEVNAME=\${2}"
STUB
# One evtest replays the scenario ("seconds line" per row), a second one
# the second pad's (events2, when there is one); the rest idle.
cat >"${TMP}/bin/evtest" <<STUB
#!/bin/bash
SCRIPT=""
if mkdir "${TMP}/evtest.first" 2>/dev/null; then
  SCRIPT="${TMP}/events"
elif mkdir "${TMP}/evtest.second" 2>/dev/null; then
  SCRIPT="${TMP}/events2"
fi
if [ -f "\${SCRIPT}" ]; then
  while read -r DELAY LINE; do
    sleep "\${DELAY}"
    echo "\${LINE}"
  done <"\${SCRIPT}"
fi
exec sleep 600
STUB
printf '#!/bin/sh\necho "$*" >>"%s/calls"\n' "${TMP}" >"${TMP}/bin/suspend"
printf '#!/bin/sh\nexit 0\n' >"${TMP}/bin/mkcontroller"
# The whole command line of each systemd-run, for the unit's limits.
printf '#!/bin/sh\necho "$*" >>"%s/units"\nfor a; do last=$a; done\necho "$last" >>"%s/calls"\n' "${TMP}" "${TMP}" >"${TMP}/bin/systemd-run"
chmod +x "${TMP}/bin/"*

PRESS="Event: time 1.0, type 1 (EV_KEY), code 304 (BTN_SOUTH), value 1"
POWER="Event: time 1.0, type 1 (EV_KEY), code 116 (KEY_POWER), value 1"

# run SECONDS CONFIG... : input_sense for that long; prints the suspend calls.
run() {
  local LENGTH=${1}
  shift
  printf '%s\n' "$@" >"${TMP}/system.cfg"
  rm -rf "${TMP}/calls" "${TMP}/udev.first" "${TMP}/evtest.first" "${TMP}/evtest.second"
  touch "${TMP}/calls"
  setsid bash "${SCRIPT}" >/dev/null 2>&1 &
  local PID=$!
  sleep "${LENGTH}"
  kill -TERM -- "-${PID}" 2>/dev/null
  wait "${PID}" 2>/dev/null
  sleep 0.2
  tr '\n' ' ' <"${TMP}/calls" | sed 's/ $//'
}
events() { printf '%s\n' "$@" >"${TMP}/events"; rm -f "${TMP}/events2"; }
events2() { printf '%s\n' "$@" >"${TMP}/events2"; }
check() {
  if [ "${2}" = "${3}" ]; then
    echo "ok   ${1}"
  else
    echo "FAIL ${1}: got '${2}', want '${3}'"
    FAILED=1
  fi
}

events
check "never by default" "$(run 3 "system.loglevel=none")" ""
check "0 is never" "$(run 3 "idle.timeout=0")" ""
check "suspends once the menu limit passes" "$(run 3 "idle.timeout=2")" "power"
check "counts again after suspending" "$(run 5 "idle.timeout=2")" "power power"
check "malformed limits are never" "$(run 3 "idle.timeout=2min" "idle.timeout.game=-1")" ""

events "1 ${PRESS}" "1 ${PRESS}" "1 ${PRESS}" "1 ${PRESS}"
check "any key restarts the count" "$(run 5 "idle.timeout=2")" ""
check "then suspends after the last key" "$(run 7 "idle.timeout=2")" "power"

events
touch "${TMP}/suspended.flag"
check "already suspended: no second suspend" "$(run 3 "idle.timeout=1")" ""
rm -f "${TMP}/suspended.flag"

bash -c "exec -a '${TMP}/runemu.sh' sleep 60" &
GAME=$!
sleep 0.2
check "a game uses its own limit, never" "$(run 3 "idle.timeout=1")" ""
check "a game uses its own limit" "$(run 3 "idle.timeout=0" "idle.timeout.game=2")" "power"
kill "${GAME}"
wait "${GAME}" 2>/dev/null
GAME=
check "the game limit does not apply in the menu" "$(run 3 "idle.timeout.game=1")" ""

events "0.5 ${POWER}"
check "the power button keeps its suspend" "$(run 2)" "power"

# Volume buttons: archr-levels takes the hold and its release, once each;
# other releases cost nothing.
printf '#!/bin/sh\necho "$*" >>"%s/calls"\n' "${TMP}" >"${TMP}/bin/archr-levels"
chmod +x "${TMP}/bin/archr-levels"
VOLUP="Event: time 1.0, type 1 (EV_KEY), code 115 (KEY_VOLUMEUP), value"
events "0.5 ${VOLUP} 1" "0.3 ${VOLUP} 0" "0.2 ${PRESS}" "0.1 ${PRESS%1}0"
check "a held volume button" "$(run 2 | sed "s/ renew//g")" "release volume hold up osd release"
# A held button renews the hold every 200 ms by itself (the dpad has no
# key repeat), here for 1.1 s; another button's release does not end it,
# its own does.
events "0.5 ${VOLUP} 1" "0.5 ${PRESS}" "0.1 ${PRESS%1}0" "0.5 ${VOLUP} 0"
CALLS=$(run 2.5)
check "the hold starts and ends once" "$(echo "${CALLS}" | sed 's/ renew//g')" "release volume hold up osd release"
RENEWS=$(echo "${CALLS}" | grep -o renew | wc -l)
check "renewed every 200 ms while held" "$([ "${RENEWS}" -ge 4 ] && [ "${RENEWS}" -le 6 ] && echo yes)" yes
# A tap on FN (BTN_MODE, bound by no emulator): save and open the switcher.
# Only the switcher's call counts here (archr-levels sees releases too).
switcher() { run "$@" | tr ' ' '\n' | grep -x switch | tr '\n' ' ' | sed 's/ $//'; }
key() { echo "Event: time 1.0, type 1 (EV_KEY), code 0 (${1}), value ${2}"; }
events "0.3 $(key BTN_MODE 1)" "0.2 $(key BTN_MODE 0)"
check "a tap on FN saves and switches" "$(switcher 2)" "switch"
check "the switcher can be turned off" "$(switcher 2 "hotkey.switcher.enabled=0")" ""
events "0.3 $(key BTN_MODE 1)"
check "held, nothing until it is released" "$(switcher 2)" ""
events "0.3 $(key BTN_MODE 1)" "0.1 $(key BTN_EAST 1)" "0.1 $(key BTN_EAST 0)" "0.1 $(key BTN_MODE 0)"
check "FN with another button is not a tap" "$(switcher 2)" ""
check "FN with another button, as the hotkey modifier: no tap" "$(switcher 2 "key.hotkey.a=BTN_MODE")" ""
events "0.3 $(key BTN_MODE 1)" "0.2 $(key BTN_MODE 0)"
check "FN as the hotkey modifier: a tap switches" "$(switcher 2 "key.hotkey.a=BTN_MODE")" "switch"
events "0.3 $(key BTN_MODE 1)" "0.9 $(key BTN_MODE 0)"
check "FN held 0.9 s is not a tap" "$(switcher 2)" ""
events "0.3 $(key BTN_SELECT 1)" "0.1 $(key BTN_TR 1)" "0.1 $(key BTN_TR 0)" "0.1 $(key BTN_SELECT 0)"
check "select + R1 (RetroArch's save state) does not switch" "$(switcher 2)" ""
events "0.3 $(key BTN_THUMBR 1)" "0.2 $(key BTN_THUMBR 0)"
check "another button can be the shortcut" "$(switcher 2 "hotkey.switcher=BTN_THUMBR")" "switch"

# FN + L1 + R1 held REPORT_HOLD (here 1 s): the report, once per hold, in
# its own unit; let go earlier, nothing. Never a switcher tap.
report() { run "$@" | tr ' ' '\n' | grep -x -e --osd -e switch | tr '\n' ' ' | sed 's/ $//'; }
CHORD=("0.3 $(key BTN_MODE 1)" "0.1 $(key BTN_TL 1)" "0.1 $(key BTN_TR 1)")
events "${CHORD[@]}" "1.3 $(key BTN_TR 0)" "0.1 $(key BTN_TL 0)" "0.1 $(key BTN_MODE 0)"
check "FN + L1 + R1 held: the report" "$(report 3)" "--osd"
events "${CHORD[@]}" "0.5 $(key BTN_TL 0)" "0.1 $(key BTN_TR 0)" "0.1 $(key BTN_MODE 0)"
check "let go before the hold: nothing" "$(report 3)" ""
events "${CHORD[@]}" "3.2 $(key BTN_MODE 0)"
check "a long hold is one report" "$(report 4.5)" "--osd"
events "${CHORD[@]}" "1.3 $(key BTN_MODE 0)" "0.2 $(key BTN_MODE 1)" "1.3 $(key BTN_MODE 0)"
check "let go and held again: another" "$(report 4.5)" "--osd --osd"
events "0.3 $(key BTN_TL 1)" "0.1 $(key BTN_TR 1)" "0.1 $(key BTN_MODE 1)" "0.2 $(key BTN_MODE 0)"
check "FN tapped while L1 + R1 are held: no tap, no report" "$(report 3)" ""
events "${CHORD[@]}" "1.3 $(key BTN_MODE 0)"
check "the report can be turned off" "$(report 3 "hotkey.report.enabled=0")" ""
events "0.3 $(key BTN_MODE 1)" "0.1 $(key BTN_TL 1)" "1.3 $(key BTN_TL 0)" "0.1 $(key BTN_MODE 0)"
check "FN + L1 alone: nothing" "$(report 3)" ""
events "${CHORD[@]}" "0.3 /dev/input/event3: error reading: No such device" "1.3 $(key BTN_MODE 1)"
check "the pad gone mid-hold: no report" "$(report 3)" ""
events "${CHORD[@]}" "0.3 /dev/input/event3: error reading: No such device" \
  "0.2 $(key BTN_MODE 1)" "0.1 $(key BTN_TL 1)" "0.1 $(key BTN_TR 1)" "1.3 $(key BTN_MODE 0)"
check "back and held again: the report" "$(report 3.5)" "--osd"
events "${CHORD[@]}" "1.3 $(key BTN_MODE 0)"
check "FN as the hotkey modifier: the report still" "$(report 3 "key.hotkey.a=BTN_MODE")" "--osd"
# Two pads: the chord counts on one device only.
events "0.3 $(key BTN_MODE 1)" "1.8 $(key BTN_MODE 0)"
events2 "0.4 $(key BTN_TL 1)" "0.1 $(key BTN_TR 1)" "1.5 $(key BTN_TR 0)" "0.1 $(key BTN_TL 0)"
check "FN on one pad, L1 + R1 on another: nothing" "$(report 3)" ""
events "${CHORD[@]}" "1.5 $(key BTN_MODE 0)"
events2 "0.6 $(key BTN_TL 1)" "0.2 $(key BTN_TL 0)"
check "L1 on another pad does not cancel the chord" "$(report 3)" "--osd"
events "${CHORD[@]}" "1.5 $(key BTN_MODE 0)"
events2 "0.6 /dev/input/x: error reading: No such device"
check "another pad gone does not cancel the chord" "$(report 3)" "--osd"
# A pad with L3 and R3 but no FN (the XiFan XF35H): L3 + R3 held is the
# report; on a pad with FN, L3 + R3 is nothing and FN + L1 + R1 stays.
caps() {
  local N
  for N in /dev/input/event*; do
    mkdir -p "${TMP}/sysfs/${N##*/}/device/capabilities"
    echo "${1} 0 0 0 0" >"${TMP}/sysfs/${N##*/}/device/capabilities/key"
  done
}
export INPUT_SYSFS="${TMP}/sysfs"
L3R3=("0.3 $(key BTN_THUMBL 1)" "0.1 $(key BTN_THUMBR 1)")
caps 6000000000000000
events "${L3R3[@]}" "1.3 $(key BTN_THUMBR 0)" "0.1 $(key BTN_THUMBL 0)"
check "no FN: L3 + R3 held is the report" "$(report 3)" "--osd"
events "${L3R3[@]}" "0.5 $(key BTN_THUMBR 0)" "0.1 $(key BTN_THUMBL 0)"
check "no FN: L3 + R3 let go early, nothing" "$(report 3)" ""
caps 7000000000000000
events "${L3R3[@]}" "1.3 $(key BTN_THUMBR 0)" "0.1 $(key BTN_THUMBL 0)"
check "with FN: L3 + R3 is nothing" "$(report 3)" ""
events "${CHORD[@]}" "1.3 $(key BTN_MODE 0)"
check "with FN: FN + L1 + R1 still" "$(report 3)" "--osd"
unset INPUT_SYSFS
check "the report's unit is capped" \
  "$(grep -o 'RuntimeMaxSec=120 -p MemoryMax=128M -p CPUQuota=50%' "${TMP}/units" | sort -u)" \
  "RuntimeMaxSec=120 -p MemoryMax=128M -p CPUQuota=50%"

# FN held alone RESCUE_HOLD (3 s): archr-rescue in its own unit, once per
# hold. Let go earlier, or any other key pressed while FN is held: nothing.
rescue() { run "$@" | tr ' ' '\n' | grep -x -e /usr/bin/archr-rescue -e switch -e /usr/bin/archr-safe-poweroff | tr '\n' ' ' | sed 's/ $//'; }
events "0.3 $(key BTN_MODE 1)" "3.4 $(key BTN_MODE 0)"
check "FN held alone: the rescue" "$(rescue 4.5)" "/usr/bin/archr-rescue"
events "0.3 $(key BTN_MODE 1)" "1.5 $(key BTN_MODE 0)"
check "FN let go before the hold: no rescue, no tap" "$(rescue 3)" ""
events "0.3 $(key BTN_MODE 1)" "0.2 $(key BTN_MODE 0)"
check "a tap on FN still switches, no rescue" "$(rescue 3.5)" "switch"
events "0.3 $(key BTN_MODE 1)" "1 $(key BTN_DPAD_UP 1)" "0.1 $(key BTN_DPAD_UP 0)" "2.5 $(key BTN_MODE 0)"
check "another button while FN is held: no rescue" "$(rescue 4.5)" ""
events "0.3 $(key BTN_MODE 1)" "0.1 ${POWER}" "1.3 ${POWER%1}0" "2.2 $(key BTN_MODE 0)"
check "FN + Power is the power off, not the rescue" "$(rescue 4.5)" "/usr/bin/archr-safe-poweroff"
events "0.3 $(key BTN_MODE 1)" "3.4 $(key BTN_MODE 0)"
check "the rescue can be turned off" "$(rescue 4.5 "hotkey.rescue.enabled=0")" ""

# FN + Power held POWEROFF_HOLD (here 1 s): the clean power off, in its own
# unit, and that press does not suspend. FN may be on the pad, Power on the
# keys device. Either let go earlier: nothing, and no suspend either.
off() { run "$@" | tr ' ' '\n' | grep -x -e /usr/bin/archr-safe-poweroff -e power | tr '\n' ' ' | sed 's/ $//'; }
POWER_UP="${POWER%1}0"
events "0.3 ${POWER}" "1.3 ${POWER_UP}"
events2 "0.1 $(key BTN_MODE 1)" "1.8 $(key BTN_MODE 0)"
check "FN + Power held: the clean power off" "$(off 3)" "/usr/bin/archr-safe-poweroff"
events "0.3 ${POWER}" "0.4 ${POWER_UP}"
events2 "0.1 $(key BTN_MODE 1)" "1.8 $(key BTN_MODE 0)"
check "Power let go before the hold: nothing" "$(off 3)" ""
events "0.3 ${POWER}" "1.6 ${POWER_UP}"
events2 "0.1 $(key BTN_MODE 1)" "0.5 $(key BTN_MODE 0)"
check "FN let go before the hold: nothing" "$(off 3)" ""
events "0.3 $(key BTN_MODE 1)" "0.1 ${POWER}" "1.3 ${POWER_UP}" "0.1 $(key BTN_MODE 0)"
check "FN and Power on the same device" "$(off 3)" "/usr/bin/archr-safe-poweroff"
events "0.3 ${POWER}" "1.3 ${POWER_UP}"
events2 "0.1 $(key BTN_MODE 1)" "1.8 $(key BTN_MODE 0)"
check "the power off can be turned off: the press suspends" "$(off 3 "hotkey.poweroff.enabled=0")" "power"
events "0.3 $(key BTN_MODE 1)" "0.1 $(key BTN_MODE 0)" "0.3 ${POWER}" "1.3 ${POWER_UP}"
check "FN let go before Power: the press suspends" "$(off 3)" "power"
events "0.3 $(key BTN_MODE 1)" "0.1 ${POWER}" "0.1 ${POWER_UP}" "0.1 $(key BTN_MODE 0)"
check "FN + Power is never a switcher tap" "$(switcher 2)" ""

# The launcher's controller tester pauses the shortcuts while it lives;
# a flag left by a launcher that died pauses nothing; power still works.
events "0.5 ${POWER}"
UNPAUSED=$(run 2)
echo $$ >"${TMP}/paused.flag"
events "${CHORD[@]}" "1.5 $(key BTN_MODE 0)"
check "paused: the report chord does nothing" "$(report 3)" ""
events "0.5 ${POWER}"
check "paused: the power button works as ever" "$(run 2)" "${UNPAUSED}"
echo 999999 >"${TMP}/paused.flag"
events "${CHORD[@]}" "1.5 $(key BTN_MODE 0)"
check "a stale flag pauses nothing" "$(report 3)" "--osd"
rm -f "${TMP}/paused.flag"

# L1 + B: the screenshot runs in the background (2 s here). Presses while
# it is taken are dropped, and the power button is heard at once (it used
# to wait behind every capture: minutes when a game holds L1).
printf '#!/bin/sh\necho shot >>"%s/calls"\nsleep 2\n' "${TMP}" >"${TMP}/bin/shot"
printf '#!/bin/sh\necho notify >>"%s/calls"\n' "${TMP}" >"${TMP}/bin/notify"
chmod +x "${TMP}/bin/shot" "${TMP}/bin/notify"
printf 'SCREENSHOT=%s\nNOTIFY=%s\n' "${TMP}/bin/shot" "${TMP}/bin/notify" >>"${TMP}/profile"
shots() { run "$@" | tr ' ' '\n' | grep -x -e shot -e notify -e power | tr '\n' ' ' | sed 's/ $//'; }
events "0.3 $(key BTN_TL 1)" "0.1 $(key BTN_EAST 1)" "0.1 $(key BTN_EAST 0)" \
  "0.2 $(key BTN_EAST 1)" "0.1 $(key BTN_EAST 0)" "0.2 $(key BTN_EAST 1)" "0.1 ${POWER}"
check "a capture under way: B dropped, power at once" "$(shots 1.5)" "shot power"
events "0.3 $(key BTN_TL 1)" "0.1 $(key BTN_EAST 1)" "0.1 $(key BTN_EAST 0)" "2.3 $(key BTN_EAST 1)"
check "after it, the next press captures again" "$(shots 5.5)" "shot notify shot notify"
check "the shortcut can be turned off" "$(shots 3 "hotkey.screenshot.enabled=0")" ""

# First boot: the autostart quirks write 050-modifiers while input_sense
# starts. The function key must still work once the file appears, or
# SELECT + volume only changes the volume until the next boot.
mkdir -p "${TMP}/quirks/platforms/RK3326"
touch "${TMP}/quirks/platforms/RK3326/050-modifiers"
printf 'INPUT_SENSE_MODIFIERS=%s\nINPUT_SENSE_QUIRKS=%s\nHW_DEVICE=RK3326\n' \
  "${TMP}/050-modifiers" "${TMP}/quirks" >>"${TMP}/profile"
rm -f "${TMP}/050-modifiers"
( sleep 1; printf 'DEVICE_FUNC_KEYA_MODIFIER="BTN_SELECT"\nDEVICE_FUNC_KEYB_MODIFIER="BTN_START"\n' >"${TMP}/050-modifiers" ) &
VOLDN="Event: time 1.0, type 1 (EV_KEY), code 114 (KEY_VOLUMEDOWN), value"
levels() { run "$@" | tr ' ' '\n' | grep -vx renew | tr '\n' ' ' | sed 's/ $//'; }
events "2 $(key BTN_SELECT 1)" "0.2 ${VOLDN} 1" "0.2 ${VOLDN} 0" "0.1 $(key BTN_SELECT 0)"
check "first boot: SELECT + volume sets the brightness" "$(levels 4)" "release brightness hold down osd release"
rm -f "${TMP}/050-modifiers"

exit ${FAILED}
