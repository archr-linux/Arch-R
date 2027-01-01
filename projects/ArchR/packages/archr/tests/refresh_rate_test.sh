#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2027-present ArchR (https://github.com/archr-linux/Arch-R)
# Host test for archr-refresh-rate (Sound and screen › Refresh rate):
#   bash projects/ArchR/packages/archr/tests/refresh_rate_test.sh

# shellcheck disable=SC2016 # the stubs' arguments expand when they run
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT="$(dirname "${HERE}")/sources/scripts/archr-refresh-rate"
FUNCTIONS="$(dirname "${HERE}")/profile.d/001-functions"
FAILED=0
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
check() {
  if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; FAILED=1; fi
}
mkdir -p "${TMP}/bin" "${TMP}/run"
cat >"${TMP}/profile" <<PROFILE
. "${FUNCTIONS}"
J_CONF="${TMP}/system.cfg"
XDG_RUNTIME_DIR="${TMP}/run"
# 001-functions puts /usr/bin first: the stand-ins again before it.
PATH="${TMP}/bin:\${PATH}"
PROFILE
: >"${TMP}/system.cfg"
# A wlr-randr with the modes in ${TMP}/modes ("rate flags"), which moves
# "current" when told a mode it has.
cat >"${TMP}/bin/wlr-randr" <<'STUB'
#!/bin/bash
D=$(dirname "$(dirname "$0")")
if [ $# -gt 0 ]; then
  echo "$*" >>"${D}/calls"
  case "$*" in
    *--preferred) sed -i 's/ current//; /preferred/s/$/ current/' "${D}/modes" ;;
    *--mode*)
      want=${!#}; want=${want#*@}
      awk -v w="${want}" '{ r = sprintf("%.3f", $1); if (r + 0 == w + 0) f = 1 } END { exit !f }' "${D}/modes" || exit 1
      awk -v w="${want}" '{ sub(/ current/, ""); r = sprintf("%.3f", $1); print $0 (r + 0 == w + 0 ? " current" : "") }' "${D}/modes" >"${D}/modes.n"
      mv "${D}/modes.n" "${D}/modes" ;;
  esac
  exit 0
fi
[ -e "${D}/hdmi" ] && printf 'HDMI-A-1 "TV"\n  Enabled: no\n  Modes:\n    1920x1080 px, 60.000000 Hz (preferred)\n'
printf 'DSI-1 "(null)"\n  Physical size: 153x85 mm\n  Enabled: yes\n  Modes:\n'
while read -r rate flags; do
  printf '    640x480 px, %s Hz%s\n' "${rate}" "${flags:+ (${flags// /, })}"
done <"${D}/modes"
printf '    320x240 px, 75.000000 Hz\n  Position: 0,0\n  Transform: normal\n'
STUB
printf '#!/bin/sh\necho "$*" >>"%s/units"\n' "${TMP}" | tee "${TMP}/bin/systemd-run" >"${TMP}/bin/systemctl"
chmod +x "${TMP}/bin/"*
clone() {
  printf '%s\n' "58.500000 preferred current" 120.000000 90.000000 75.470001 59.728001 \
    60.098999 60.000000 59.939999 57.500000 50.007000 50.000000 49.950001 >"${TMP}/modes"
}
run() {
  PATH="${TMP}/bin:${PATH}" REFRESH_PROFILE="${TMP}/profile" REFRESH_TRIAL="${TMP}/run/trial" bash "${SCRIPT}" "$@"
}
now() { awk '/current/ { print $1 + 0 }' "${TMP}/modes"; }
saved() { sed -n 's/^system.display_mode=//p' "${TMP}/system.cfg"; }
units() { cat "${TMP}/units" 2>/dev/null; : >"${TMP}/units"; }

clone
check "the panel's rates: its own first, the rest from the highest, no twins" "$(run list | tr '\n' '|')" \
  "58.5 preferred current|120|90|75.47|60.099|60|59.94|59.728|57.5|50|"
check "status: in use, the panel's own and all, in one line" "$(run status)" "58.5 58.5 58.5,120,90,75.47,60.099,60,59.94,59.728,57.5,50"
touch "${TMP}/hdmi"
check "an output turned off is not the screen" "$(run list | head -n 1)" "58.5 preferred current"
rm "${TMP}/hdmi"
echo "59.851002 preferred current" >"${TMP}/modes"
check "a single rate: nothing to choose" "$(run list; echo "$?")" "1"

clone
run try 59.728; rc=$?
check "try: the screen changes at once" "${rc} $(now) $(saved)" "0 59.728 "
case "$(units)" in
  *--on-active=10s*archr-refresh-rate\ undo*) check "try: it goes back by itself in 10 s" ok ok ;;
  *) check "try: it goes back by itself in 10 s" "no timer" ok ;;
esac
run undo
check "undo: back to the rate before" "$(now) $(saved)" "58.5 "
run undo; rc=$?
check "undo twice: nothing to go back to" "${rc} $(now)" "1 58.5"
run keep; rc=$?
check "keep after it went back: refused, nothing saved" "${rc} $(saved)" "1 "

run try 60; run keep; rc=$?
check "keep: saved for the system" "${rc} $(now) $(saved)" "0 60 60"
case "$(units)" in *stop*archr-refresh-back*) check "keep: the way back is called off" ok ok ;; *) check "keep: the way back is called off" no ok ;; esac
run undo
check "undo after keep: the rate stays" "$(now)" "60"
run try 120; run try 90; run undo
check "two in a row: back to the one kept" "$(now)" "60"
run try 58.5; run keep
check "the panel's own rate: no setting left behind" "$(now) [$(saved)]" "58.5 []"

for bad in 61 "" "60; reboot" 75; do
  run try "${bad}" 2>/dev/null; rc=$?
  check "try '${bad}': not one of the screen's" "${rc} $(now)" "2 58.5"
done
[ "${FAILED}" = 0 ] && echo "all passed"
exit "${FAILED}"
