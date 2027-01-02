#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2027-present ArchR (https://github.com/archr-linux/Arch-R)
#
# Host test for archr-sleep-guard (back to the alternative sleep after two
# real sleeps in a row that the console did not come back from):
#   bash projects/ArchR/packages/archr/tests/sleep_guard_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
PKG=$(dirname "${HERE}")
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
FAILED=0
check() {
  if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; FAILED=1; fi
}
mkdir -p "${TMP}/bin"
cat >"${TMP}/profile" <<'P'
HW_DEVICE=RKTEST
get_setting() { sed -n "s/^$1=//p" "${ARCHR_SLEEP_ROOT}/system.cfg"; }
set_setting() {
  sed -i "/^$1=/d" "${ARCHR_SLEEP_ROOT}/system.cfg"
  echo "$1=$2" >>"${ARCHR_SLEEP_ROOT}/system.cfg"
}
P
printf '#!/bin/bash\necho "$*" >>"${ARCHR_SLEEP_ROOT}/toast"\n' >"${TMP}/bin/archr-toast"
chmod 755 "${TMP}/bin/archr-toast"

N=0
fresh() { # language
  ROOT="${TMP}/$((N += 1))"
  QUIRK="${ROOT}/usr/lib/autostart/quirks/platforms/RKTEST"
  mkdir -p "${ROOT}/storage/.config" "${QUIRK}" "${ROOT}/sys/class/power_supply/battery"
  printf '%s\n' "system.language=${1:-pt_BR}" "system.suspend.experimental=1" "system.suspendmode=mem" >"${ROOT}/system.cfg"
  # As the real one: with the option off, the alternative sleep.
  cat >"${QUIRK}/030-suspend_mode" <<'P'
#!/bin/bash
. "${ARCHR_SLEEP_PROFILE}"
[ "$(get_setting system.suspend.experimental)" = 1 ] || set_setting system.suspendmode off
P
  chmod 755 "${QUIRK}/030-suspend_mode"
  echo 60 >"${ROOT}/sys/class/power_supply/battery/capacity"
  touch "${ROOT}/toast"
}
guard() {
  ARCHR_SLEEP_ROOT="${ROOT}" ARCHR_SLEEP_PROFILE="${TMP}/profile" PATH="${TMP}/bin:${PATH}" \
    bash "${PKG}/sources/scripts/archr-sleep-guard" "$1" >>"${ROOT}/log" 2>&1 || echo "rc $? in $1" >>"${ROOT}/log"
}
run() { # w slept and woke up, x slept and was switched off, b a boot
  local s
  for s in $(sed 's/./& /g' <<<"$1"); do
    case "${s}" in
      w) guard pre; guard post ;;
      x) guard pre; guard boot ;;
      b) guard boot ;;
    esac
  done
  state
}
state() {
  echo "$(sed -n 's/^system.suspend.experimental=//p' "${ROOT}/system.cfg") $(sed -n 's/^system.suspendmode=//p' "${ROOT}/system.cfg") $(wc -l <"${ROOT}/toast")"
}

fresh; check "wakes up every time: nothing" "$(run wwwbwwb)" "1 mem 0"
fresh; check "one lost sleep: nothing" "$(run x)" "1 mem 0"
fresh; check "two in a row: the alternative sleep and one notice" "$(run xx)" "0 off 1"
check "the notice is in the console's language" "$(grep -c 'Suspensão real desligada' "${ROOT}/toast")" 1
check "later boots do not repeat it" "$(run bbb)" "0 off 1"
fresh; check "a good sleep in between starts over" "$(run xwxwx)" "1 mem 0"
fresh; check "boots in between do not" "$(run xbbx)" "0 off 1"
fresh en; run xx >/dev/null; check "any other language: English" "$(grep -c 'Real sleep switched off' "${ROOT}/toast")" 1

fresh; run xx >/dev/null
printf '%s\n' system.suspend.experimental=1 system.suspendmode=mem system.language=pt_BR >"${ROOT}/system.cfg"
check "switched on again: one lost sleep is not enough" "$(run x)" "1 mem 1"
check "switched on again: two are" "$(run x)" "0 off 2"

fresh; echo 8 >"${ROOT}/sys/class/power_supply/battery/capacity"
check "an almost empty battery does not count" "$(run xxx)" "1 mem 0"
fresh; rm "${ROOT}/sys/class/power_supply/battery/capacity"
check "without a reading it counts" "$(run xx)" "0 off 1"

fresh; run x >/dev/null
printf '%s\n' system.suspend.experimental=0 system.suspendmode=off >"${ROOT}/system.cfg"
run b >/dev/null
printf '%s\n' system.suspend.experimental=1 system.suspendmode=mem >"${ROOT}/system.cfg"
check "the user's own change starts the count over" "$(run x)" "1 mem 0"

fresh; rm "${ROOT}/usr/lib/autostart/quirks/platforms/RKTEST/030-suspend_mode"
check "a console without the quirk is left alone" "$(run xxx)" "1 mem 0"
check "no errors" "$(cat "${TMP}"/*/log | grep -vc '^archr-sleep-guard: ')" 0

[ "${FAILED}" = 0 ] && echo "all ok"
exit "${FAILED}"
