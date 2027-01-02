#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)
#
# Host test for input_sense's exit shortcut: Select + Start alone closes an
# app opened from the launcher (ScummVM, PPSSPP's menu, Archer Player...),
# a game still asks for L1 too, and a port for the two held alone for
# PORT_EXIT_HOLD seconds. Runs the real script with stub
# udevadm/evtest/killall.
#   bash projects/ArchR/packages/sysutils/system-utils/tests/input_sense_app_exit_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
PKG=$(dirname "${HERE}")
SCRIPT="${PKG}/sources/scripts/input_sense"
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT

line() { echo "Event: time 1.0, type 1 (EV_KEY), code ${1} (${2}), value ${3}"; }
SEL1=$(line 314 BTN_SELECT 1) SEL0=$(line 314 BTN_SELECT 0)
STA1=$(line 315 BTN_START 1) STA0=$(line 315 BTN_START 0)
L11=$(line 310 BTN_TL 1)
A1=$(line 305 BTN_EAST 1)

# scene NAME WANT GAME KILLDATA CONFIG EVENT... : what killall was given.
# Each has its own folder, so they all run at the same time.
scene() {
  local name=$1 want=$2 game=$3 data=$4 config=$5 d got
  shift 5
  d=$(mktemp -d "${TMP}/s.XXXXXX")
  mkdir "${d}/bin"
  : >"${d}/calls"
  printf '%s\n' "${config}" >"${d}/system.cfg"
  printf '%s\n' "$@" >"${d}/events"
  [ -z "${data}" ] || printf '%s\n' "${data}" >"${d}/kill-data"
  [ -z "${game}" ] || printf '%s\n%s\n' "${game}" 1 >"${d}/current-game"
  cat >"${d}/profile" <<PROFILE
. "${PKG}/../../archr/profile.d/001-functions"
J_CONF="${d}/system.cfg"
log() { :; }
FAKE_SUSPEND=true
FAKE_SUSPEND_FLAG="${d}/suspended.flag"
HOTKEYS_PAUSED_FLAG="${d}/paused.flag"
KILL_DATA="${d}/kill-data"
CURRENT_GAME="${d}/current-game"
EXIT_SHORTCUT="${d}/exit-shortcut"
PORT_EXIT_HOLD=1
PORT_EXIT_HINT=0.2
PORT_EXIT_AGAIN=2
PATH="${d}/bin:\${PATH}"
PROFILE
  cat >"${d}/bin/udevadm" <<STUB
#!/bin/bash
if mkdir "${d}/udev.first" 2>/dev/null; then echo "E: ID_INPUT_KEY=1"; else echo "E: ID_INPUT_JOYSTICK=1"; fi
echo "E: DEVNAME=\${2}"
STUB
  cat >"${d}/bin/evtest" <<STUB
#!/bin/bash
if mkdir "${d}/evtest.first" 2>/dev/null; then
  sleep 1
  while IFS= read -r l; do case "\${l}" in "sleep "*) \${l};; *) echo "\${l}";; esac; done <"${d}/events"
fi
exec sleep 600
STUB
  printf '#!/bin/sh\necho "$*" >>"%s/calls"\n' "${d}" >"${d}/bin/killall"
  printf '#!/bin/sh\necho port-stop >>"%s/calls"\n' "${d}" >"${d}/bin/archr-port-stop"
  printf '#!/bin/sh\necho "osd $*" >>"%s/calls"\n' "${d}" >"${d}/bin/archr-osd"
  printf '#!/bin/sh\nexit 0\n' | tee "${d}/bin/mkcontroller" >"${d}/bin/systemd-run"
  chmod +x "${d}/bin/"*
  INPUT_SENSE_PROFILE="${d}/profile" setsid bash "${SCRIPT}" >/dev/null 2>&1 &
  local pid=$!
  sleep 5
  kill -TERM -- "-${pid}" 2>/dev/null
  wait "${pid}" 2>/dev/null
  sleep 0.2
  got=$(tr '\n' ' ' <"${d}/calls" | sed 's/ $//')
  if [ "${got}" = "${want}" ]; then echo "ok   ${name}"; else echo "FAIL ${name}: got '${got}', want '${want}'"; fi
}

BOTH=("${SEL1}" "${STA1}" "${SEL0}" "${STA0}")
{
  scene "app: Select then Start closes it" "scummvm" "" "scummvm" "" "${BOTH[@]}" &
  scene "app: Start then Select closes it" "-9 ppsspp" "" "-9 ppsspp" "" "${STA1}" "${SEL1}" &
  scene "app: one after the other is not the shortcut" "" "" "scummvm" "" "${SEL1}" "${SEL0}" "${STA1}" "${STA0}" &
  scene "app: L1 + Select + Start closes it once" "scummvm" "" "scummvm" "" "${L11}" "${SEL1}" "${STA1}" &
  scene "app: the exit shortcut turned off" "" "" "scummvm" "hotkey.exit.enabled=0" "${BOTH[@]}" &
  scene "game: Select + Start stays the game's" "" "/roms/psp/a.iso" "-9 ppsspp" "" "${BOTH[@]}" &
  scene "game: L1 + Select + Start closes it" "-9 ppsspp" "/roms/psp/a.iso" "-9 ppsspp" "" "${L11}" "${SEL1}" "${STA1}" &
  scene "port: Select + Start stays the port's, and says to hold them" "osd send port-exit" "/roms/ports/a.sh" "@port" "" "${BOTH[@]}" &
  scene "port: the two held alone close it, once" "port-stop" "/roms/ports/a.sh" "@port" "" "${SEL1}" "${STA1}" "sleep 1.6" "${SEL0}" "${STA0}" &
  scene "port: let go before the time" "osd send port-exit" "/roms/ports/a.sh" "@port" "" "${SEL1}" "${STA1}" "sleep 0.5" "${STA0}" "sleep 1" "${SEL0}" &
  scene "port: another button meanwhile is the port's" "" "/roms/ports/a.sh" "@port" "" "${SEL1}" "${STA1}" "sleep 0.3" "${A1}" "sleep 1.3" "${STA0}" &
  scene "port: tapped again later, it says so again" "osd send port-exit osd send port-exit" "/roms/ports/a.sh" "@port" "" "${BOTH[@]}" "sleep 2.1" "${BOTH[@]}" &
  scene "port: taps in a row, one notice" "osd send port-exit" "/roms/ports/a.sh" "@port" "" "${BOTH[@]}" "sleep 0.5" "${BOTH[@]}" &
  scene "port: tapped with the exit shortcut turned off" "" "/roms/ports/a.sh" "@port" "hotkey.exit.enabled=0" "${BOTH[@]}" &
  scene "port: held, the exit shortcut turned off" "" "/roms/ports/a.sh" "@port" "hotkey.exit.enabled=0" "${SEL1}" "${STA1}" "sleep 1.6" &
  scene "port: L1 + Select + Start closes it at once" "port-stop" "/roms/ports/a.sh" "@port" "" "${L11}" "${SEL1}" "${STA1}" "sleep 1.6" &
  scene "game: the two held stay the game's" "" "/roms/psp/a.iso" "-9 ppsspp" "" "${SEL1}" "${STA1}" "sleep 1.6" &
  scene "launcher: a game ended before, nothing is closed" "" "" "archr-launcher" "" "${BOTH[@]}" &
  scene "launcher: a port's mark left behind" "" "" "@port" "" "${BOTH[@]}" &
  scene "launcher: nothing registered" "" "" "" "" "${BOTH[@]}" &
  scene "Moonlight: the buttons belong to the streamed game" "" "" "moonlight" "" "${BOTH[@]}" &
  scene "gamepad tester: the buttons are being tested" "" "" "gamepad-tester" "" "${BOTH[@]}" &
  scene "M8: Shift + Play is its own" "" "" "-9 m8c" "" "${BOTH[@]}" &
  scene "RetroArch leaves on its own" "" "" "retroarch retroarch32" "" "${BOTH[@]}" &
  scene "installer: never by accident" "" "" "installer" "" "${BOTH[@]}" &
  wait
} | tee "${TMP}/out"
[ "$(grep -c '^ok ' "${TMP}/out")" = 25 ] || exit 1
