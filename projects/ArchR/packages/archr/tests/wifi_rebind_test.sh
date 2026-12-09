#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026 ArchR (https://github.com/archr-linux/Arch-R)
#
# Host test for archr-wifi-rebind: a USB Wi-Fi adapter whose driver probe
# failed while the port's 5 V dipped (an RTL8188ETV on an R36S, as the
# charger came out) stayed on the bus with no driver until a reboot. The
# driver is loaded and the interface probed again, a few times.
#   bash projects/ArchR/packages/archr/tests/wifi_rebind_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT="$(dirname "${HERE}")/sources/scripts/archr-wifi-rebind"
CHIPS="$(dirname "${HERE}")/sources/usb-advisor-chips.tsv"
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
FAILED=0
check() {
  if [ "$2" = "$3" ]; then echo "ok   $1"; else
    echo "FAIL $1"; echo "     got:      $2"; echo "     expected: $3"; FAILED=1; fi
}
if bash -n "${SCRIPT}"; then echo "ok   bash -n"; else echo "FAIL bash -n"; FAILED=1; fi

# fake modprobe: -R ALIAS names the module, NAME records a load; the probe
# file binds the interface when FAKE_BIND_ON (the try that works) is reached
cat >"${TMP}/modprobe" <<'F'
#!/bin/bash
if [ "$1" = -R ]; then echo "${FAKE_MODULE}"; exit 0; fi
echo "load $1" >>"${FAKE_LOG}"
F
chmod +x "${TMP}/modprobe"

# run <name> <module> <try that binds, 0 = never> <already bound 0/1>
run() {
  local R="${TMP}/$1" dev=/devices/platform/ff300000.usb/usb1/1-1/1-1:1.0
  mkdir -p "${R}/sys${dev}" "${R}/sys/bus/usb"
  echo "usb:v0BDAp0179d0000dc00dsc00dp00icFFiscFFipFFin00" >"${R}/sys${dev}/modalias"
  [ "$4" = 1 ] && mkdir -p "${R}/sys${dev}/driver"
  : >"${TMP}/log"
  # the bus's drivers_probe: a FIFO-free stand-in, a script polled by the fake
  : >"${R}/sys/bus/usb/drivers_probe"
  (
    n=0
    while [ ! -e "${TMP}/stop" ]; do
      if [ -s "${R}/sys/bus/usb/drivers_probe" ]; then
        n=$((n + 1)); echo "probe $(cat "${R}/sys/bus/usb/drivers_probe")" >>"${TMP}/log"
        : >"${R}/sys/bus/usb/drivers_probe"
        [ "$3" != 0 ] && [ "${n}" -ge "$3" ] && mkdir -p "${R}/sys${dev}/driver"
      fi
      sleep 0.05
    done
  ) &
  local bus=$!
  FAKE_MODULE="$2" FAKE_LOG="${TMP}/log" ARCHR_WIFI_REBIND_ROOT="${R}" \
  ARCHR_WIFI_REBIND_CHIPS="${CHIPS}" ARCHR_WIFI_REBIND_MODPROBE="${TMP}/modprobe" \
  ARCHR_WIFI_REBIND_WAIT=0.3 \
    bash "${SCRIPT}" "${dev}" >/dev/null 2>&1
  echo "$?"
  touch "${TMP}/stop"; wait "${bus}" 2>/dev/null; rm -f "${TMP}/stop"
}
probes() { grep -c '^probe 1-1:1.0$' "${TMP}/log"; }
loads() { grep -c "^load $1$" "${TMP}/log"; }

check "unbound 8188eu adapter: exit 0" "$(run a 8188eu 1 0)" 0
check "unbound: probed once and bound" "$(probes)" 1
check "unbound: its driver loaded" "$(loads 8188eu)" 1
run b 8188eu 2 0 >/dev/null
check "first probe fails: tried again" "$(probes)" 2
run c 8188eu 0 0 >/dev/null
check "never binds: gives up after 3 tries" "$(probes)" 3
run d 8188eu 1 1 >/dev/null
check "already bound: nothing" "$(probes)" 0
run e snd_usb_audio 1 0 >/dev/null
check "not a Wi-Fi driver: nothing" "$(probes)" 0

exit "${FAILED}"
