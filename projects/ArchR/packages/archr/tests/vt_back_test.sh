#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2027-present ArchR (https://github.com/archr-linux/Arch-R)
# Host test for archr-vt-back (the screen goes back to sway after a game that
# took a virtual terminal of its own and died without giving it back):
#   bash projects/ArchR/packages/archr/tests/vt_back_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT="$(dirname "${HERE}")/sources/scripts/archr-vt-back"
RUNEMU="$(dirname "${HERE}")/sources/scripts/runemu.sh"
FAILED=0
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
check() {
  if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; FAILED=1; fi
}
mkdir -p "${TMP}/bin"
# A python3 that writes down the terminals it is given and switches to the last.
cat >"${TMP}/bin/python3" <<'STUB'
#!/bin/bash
D=$(dirname "$(dirname "$0")")
echo "${*: -2}" >>"${D}/calls"
[ -e "${D}/refuses" ] && exit 1
echo "${!#}" >"${D}/active"
STUB
# A wlr-randr whose screen comes back after ${TMP}/late more questions.
cat >"${TMP}/bin/wlr-randr" <<'STUB'
#!/bin/bash
D=$(dirname "$(dirname "$0")")
echo x >>"${D}/asked"
n=$(cat "${D}/late" 2>/dev/null || echo 0)
if [ "$n" -gt 0 ]; then echo $((n - 1)) >"${D}/late"; exit 0; fi
printf 'DSI-1 "(null)"\n  Enabled: yes\n'
STUB
printf '#!/bin/bash\n:\n' >"${TMP}/bin/sleep"
# A swaymsg that writes down what it is asked and has the screen back after "on".
cat >"${TMP}/bin/swaymsg" <<'STUB'
#!/bin/bash
D=$(dirname "$(dirname "$0")")
echo "$*" >>"${D}/sway"
STUB
chmod +x "${TMP}"/bin/*
run() { # active terminal, [late], [refuses]
  rm -f "${TMP}"/{calls,asked,late,refuses,sway}
  echo "$1" >"${TMP}/active"
  [ -n "${2:-}" ] && echo "$2" >"${TMP}/late"
  [ -n "${3:-}" ] && : >"${TMP}/refuses"
  PATH="${TMP}/bin:${PATH}" ARCHR_VT_ACTIVE="${TMP}/active" ARCHR_DRI_STATE="${TMP}/state" bash "${SCRIPT}" 2>"${TMP}/err"
  RC=$?
}
run tty1
check "sway's terminal is active: nothing is done" "$(cat "${TMP}/calls" "${TMP}/asked" 2>/dev/null)" ""
check "... and it is no error" "${RC}" 0
# Weston's own seatd, ended by a signal, puts sway's terminal in text mode:
# the kernel's console takes the screen and every frame of sway's fails
# ("Atomic commit failed: Invalid argument", Switchfin 2027-01-02).
printf 'plane[32]: plane-0\n\tcrtc=crtc-0\n\tfb=41\n\t\tallocated by = sway\n' >"${TMP}/state"
run tty1
check "sway has the screen: nothing is done" "$(cat "${TMP}/calls" "${TMP}/sway" 2>/dev/null)" ""
printf 'plane[32]: plane-0\n\tcrtc=crtc-0\n\tfb=41\n\t\tallocated by = [fbcon]\n' >"${TMP}/state"
run tty1
check "the console has the screen: sway's terminal goes to graphics mode" "$(cat "${TMP}/calls")" "graphics tty1"
check "... and sway sets its screens again" "$(cat "${TMP}/sway")" "output * power off
output * power on"
check "... and it is no error" "${RC}" 0
check "... and the journal says so" "$(grep -c 'console' "${TMP}/err")" 1
# A Weston left behind by its port: told to end (TERM, what stopping the
# game's scope does) it puts the terminal in text mode; it is killed before.
cat >"${TMP}/weston" <<'STUB'
#!/bin/bash
D=$(dirname "$0")
end() {
  kill "${S}"
  printf '\t\tallocated by = [fbcon]\n' >"${D}/state"
  exit
}
trap end TERM
sleep 30 &
S=$!
echo up >"${D}/up"
wait "${S}"
STUB
cat >"${TMP}/bin/pidof" <<'STUB'
#!/bin/bash
D=$(dirname "$(dirname "$0")")
# PortMaster's weston_pkg names it wp_weston.
[[ " $* " = *" wp_weston "* ]] && kill -0 "$(cat "${D}/pid" 2>/dev/null)" 2>/dev/null && cat "${D}/pid"
STUB
chmod +x "${TMP}/weston" "${TMP}/bin/pidof"
weston() {
  rm -f "${TMP}/up"
  printf '\t\tallocated by = sway\n' >"${TMP}/state"
  bash "${TMP}/weston" 2>/dev/null &
  echo $! >"${TMP}/pid"
  disown
  until [ -e "${TMP}/up" ]; do :; done
}
weston
run tty1
check "a Weston left behind is closed" "$(kill -0 "$(cat "${TMP}/pid")" 2>/dev/null && echo alive)" ""
check "... with no chance to lose the screen" "$(cat "${TMP}/calls" "${TMP}/sway" 2>/dev/null)$(grep -c fbcon "${TMP}/state")" 0
rm -f "${TMP}/state" "${TMP}/pid"
run tty2
check "another terminal is active: it is left for sway's" "$(cat "${TMP}/calls")" "tty2 tty1"
check "... and it is no error" "${RC}" 0
check "... and the journal says so" "$(grep -c 'tty2' "${TMP}/err")" 1
run tty2 4
check "it waits for the screen" "$(wc -l <"${TMP}/asked")" 5
run tty2 1000
check "a screen that never comes does not hold the menu" "$(($(wc -l <"${TMP}/asked") <= 31))" 1
check "... and it is an error" "${RC}" 1
run tty3 "" 1
check "a terminal that cannot be left is an error" "${RC}" 1
rm -f "${TMP}/active" "${TMP}/calls"
PATH="${TMP}/bin:${PATH}" ARCHR_VT_ACTIVE="${TMP}/active" bash "${SCRIPT}"
check "a kernel without terminals: nothing is done" "$?$(cat "${TMP}/calls" 2>/dev/null)" 0

# runemu.sh: after the game and before anything that draws or needs the screen.
line() { grep -n -m1 -- "$1" "${RUNEMU}" | cut -d: -f1; }
back=$(line '^archr-vt-back')
check "runemu.sh gives the screen back" "$([ -n "${back}" ] && echo yes)" yes
check "... after the game" "$((${back:-0} > $(line 'ret_error=\$?')))" 1
check "... before a retry" "$((${back:-99999} < $(line '^if gpsp_retry')))" 1
check "... before the screen's rate goes back" "$((${back:-99999} < $(line 'Go back to system display mode')))" 1
exit ${FAILED}
