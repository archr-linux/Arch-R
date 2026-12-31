#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)
#
# archr-boot-tuning with px30_cpu_volt (linux 48): CPU steps moved at
# runtime and kept out of the overlay, the ladder (free to -50 mV, then a
# test per step, each only after the one above), a pass saved 12.5 mV
# over the step in a trial of 5 clean boots, an unclean boot in the trial
# undoing it at once, two unclean boots in a row out of a trial bringing
# stock back, a test the console did not survive, and one change at a
# time with the RAM speed. A fake kernel parameter and memtester.
#   bash tests/boot_tuning_runtime_test.sh
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
TOOL=${HERE}/../sources/scripts/archr-boot-tuning
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
FAILED=0
fail() { echo "FAIL: $1"; FAILED=1; }
expect() { [ "$2" = "$3" ] && echo "ok   $1" || fail "$1: got '$3', expected '$2'"; }
export ARCHR_TUNING_ROOT=${TMP}
export ARCHR_TUNING_TEST_S=3
export ARCHR_TUNING_MEMTESTER=${TMP}/bin/memtester
mkdir -p "${TMP}/flash/extlinux" "${TMP}/flash/overlays" "${TMP}/bin" "${TMP}/storage/.config"
printf '#!/bin/sh\necho "$@" >>%s/toasts\n' "${TMP}" >"${TMP}/bin/archr-toast"
printf '#!/bin/sh\n[ -e %s/memtester-fails ] && exit 1\nexit 0\n' "${TMP}" >"${TMP}/bin/memtester"
chmod +x "${TMP}/bin/archr-toast" "${TMP}/bin/memtester"
export PATH=${TMP}/bin:${PATH}
printf 'LABEL ArchR\n  LINUX /KERNEL\n  FDTDIR /dtbs/\n  FDTOVERLAYS /overlays/mipi-panel.dtbo\n  APPEND x\n' \
  >"${TMP}/flash/extlinux/extlinux.conf"
# The RK3326 table of 20261125.2 on; 1512 MHz at 1.4 V is over the supply's
# 1.35 V, so px30_cpu_volt does not have it.
python3 -I - "${TMP}" <<'PY'
import os, struct, sys
root = sys.argv[1]
dt = root + "/proc/device-tree"
cpu = [(600, 950000), (816, 1050000), (1008, 1175000), (1200, 1300000), (1296, 1350000),
       (1416, 1350000), (1512, 1400000)]
for mhz, uv in cpu:
    d = f"{dt}/opp-table-0/opp-{mhz}000000"; os.makedirs(d)
    top = 1400000 if mhz == 1512 else 1350000
    open(f"{d}/opp-microvolt", "wb").write(struct.pack(">3I", uv, uv, top))
    open(f"{d}/clock-latency-ns", "wb").write(struct.pack(">I", 40000))
for mhz, uv in [(200, 1100000), (400, 1100000), (560, 1125000), (650, 1150000)]:
    d = f"{dt}/opp-table-1/opp-{mhz}000000"; os.makedirs(d)
    open(f"{d}/opp-microvolt", "wb").write(struct.pack(">I", uv))
k = root + "/sys/module/px30_cpu_volt/parameters"; os.makedirs(k)
open(k + "/stock", "w").write(" ".join(f"{m}={u}" for m, u in cpu if m != 1512) + "\n")
open(k + "/volts", "w").write("0\n")
c = root + "/sys/devices/system/cpu/cpufreq/policy0"; os.makedirs(c)
open(c + "/scaling_available_frequencies", "w").write("600000 816000 1008000 1200000 1296000 1416000\n")
open(c + "/scaling_boost_frequencies", "w").write("1512000\n")
open(root + "/sys/devices/system/cpu/cpufreq/boost", "w").write("0\n")
for n, v in (("scaling_governor", "ondemand"), ("scaling_min_freq", "600000"), ("scaling_max_freq", "1416000")):
    open(f"{c}/{n}", "w").write(v + "\n")
t = root + "/sys/class/thermal/thermal_zone0"; os.makedirs(t)
open(t + "/temp", "w").write("55000\n")
PY
run() { python3 -I "${TOOL}" "$@"; }
field() { python3 -I -c 'import json,sys; v=json.load(sys.stdin)
for p in sys.argv[1].split("."): v=v[int(p)] if p.isdigit() else v[p]
print(v if isinstance(v, str) else json.dumps(v, separators=(",", ":")))' "$1"; }
VOLTS=${TMP}/sys/module/px30_cpu_volt/parameters/volts
volts() { tr -d '\n' <"${VOLTS}"; }
RS=${TMP}/storage/.config/archr-tuning
ACTIVE=${TMP}/flash/overlays/tuning.dtbo
NEUTRAL=${TMP}/flash/overlays/tuning.neutral.dtbo
CPU=${TMP}/sys/devices/system/cpu/cpufreq/policy0

expect "brief says runtime" "true" "$(run brief | field runtime)"
expect "the free range" "-50" "$(run brief | field free)"
expect "nothing passed yet" "0" "$(run brief | field passed)"
expect "the first step to test" "-62.5" "$(run brief | field next)"
expect "rows reach -50" "[1416,0,1350,1300,1375]" "$(run brief | field cpu.5)"
expect "brief fits the launcher's 1200 bytes" "1" "$([ "$(run brief | wc -c)" -le 1200 ] && echo 1)"

# -25 mV: at once, no reboot, the overlay keeps no CPU node.
expect "an offset applies at once" '{"ok":true,"reboot":false}' "$(run offset cpu -25000)"
expect "into the kernel, 1512 left out" "600=925000 816=1025000 1008=1150000 1200=1275000 1296=1325000 1416=1325000" "$(volts)"
expect "the overlay stays neutral" "1" "$(cmp -s "${ACTIVE}" "${NEUTRAL}" && echo 1)"
expect "an undervolt in force is marked" "1" "$([ -e "${RS}/applied" ] && echo 1)"
expect "the offset in brief" "-25" "$(run brief | field offset)"
expect "nothing waits for a boot" "false" "$(run brief | field pending)"
expect "deeper than -50 needs a test" "locked" "$(run offset cpu -62500 | field error)"
expect "-75 cannot be tested before -62.5" "locked" "$(run test cpu -75000 | field error)"
expect "a GPU step still waits for a boot" '{"ok":true,"reboot":true}' "$(run set gpu 650 1125000)"
run set gpu 650 0 >/dev/null

# A clean shutdown, then a crash, then a boot: one strike keeps it.
run clean >/dev/null
expect "a clean shutdown takes the mark away" "0" "$([ -e "${RS}/applied" ] && echo 1 || echo 0)"
run boot >/dev/null
expect "the boot moves the steps again" "600=925000 816=1025000 1008=1150000 1200=1275000 1296=1325000 1416=1325000" "$(volts)"
run boot >/dev/null   # this boot crashed: applied was left
expect "one unclean boot keeps the offset" "-25" "$(run brief | field offset)"
run boot >/dev/null   # and a second in a row
expect "two in a row bring stock back" "0" "$(run brief | field offset)"
expect "stock in the kernel" "0" "$(volts)"
expect "with a toast" "1" "$(grep -c 'Voltage tuning undone' "${TMP}/toasts")"
: >"${TMP}/toasts"

# The ladder: -50 is tested (passed, nothing saved), then -62.5, ...
expect "the -50 test" '{"ok":true,"started":true,"offset":-50000,"seconds":3}' "$(run test cpu -50000)"
expect "passed" "passed" "$(run brief | field test.state)"
expect "-50 passed: nothing saved" "0" "$(run brief | field offset)"
expect "the CPU limits back" "ondemand 600000 1416000" "$(for f in scaling_governor scaling_min_freq scaling_max_freq; do printf '%s ' "$(cat "${CPU}/${f}")"; done | sed 's/ $//')"
expect "-62.5 is next" "-62.5" "$(run brief | field next)"
run test cpu -62500 >/dev/null
expect "a pass at -62.5 saves -50, in trial" "-50" "$(run brief | field offset)"
expect "the trial" '{"offset":-50,"boots":5,"min":180,"prev":0}' "$(run brief | field trial)"
expect "the CPU is busy for the RAM" "1" "$([ -e "${RS}/trial" ] && echo 1)"
expect "no test during a trial" "trial" "$(run test cpu -75000 | field error)"
expect "nothing deeper during a trial" "trial" "$(run offset cpu -62500 | field error)"
expect "toast for the pass" "1" "$(grep -c 'Voltage test at -62.5 mV passed In use with a margin: -50 mV' "${TMP}/toasts")"
for n in 1 2 3 4 5; do run clean >/dev/null; run boot >/dev/null; done
expect "five clean boots end the trial" "null" "$(run brief | field trial)"
expect "and the trial mark" "0" "$([ -e "${RS}/trial" ] && echo 1 || echo 0)"
expect "-50 stays" "-50" "$(run brief | field offset)"
expect "now down to -50 by hand, -75 testable" "-75" "$(run brief | field next)"

run test cpu -75000 >/dev/null
expect "-75 passed: -62.5 in trial" "-62.5" "$(run brief | field offset)"
run clean >/dev/null; run boot >/dev/null
run boot >/dev/null   # an unclean boot during the trial
expect "undone at once" "-50" "$(run brief | field offset)"
expect "the ladder back to before it" "-62.5" "$(run brief | field passed)"
expect "trial over" "null" "$(run brief | field trial)"
expect "toast for the trial" "1" "$(grep -c 'restarted during its trial' "${TMP}/toasts")"

# A failing step changes nothing; a test the console did not survive failed.
touch "${TMP}/memtester-fails"
run test cpu -75000 >/dev/null
expect "memtester fails it" "failed" "$(run brief | field test.state)"
expect "with the reason" "memtester" "$(run brief | field test.reason)"
expect "nothing changed" "-50" "$(run brief | field offset)"
expect "the kernel back at the settings" "600=900000 816=1000000 1008=1125000 1200=1250000 1296=1300000 1416=1300000" "$(volts)"
rm -f "${TMP}/memtester-fails"
mkdir -p "${RS}"; echo '{"offset": -75000}' >"${RS}/testing"
echo '{"state":"running","offset":-75000,"since":1,"seconds":600}' >"${RS}/test.json"
run boot >/dev/null
expect "a crash during the test fails it" "crash" "$(run brief | field test.reason)"
expect "the marker goes" "0" "$([ -e "${RS}/testing" ] && echo 1 || echo 0)"

# One change at a time.
mkdir -p "${TMP}/storage/.config/archr-ddr"; echo 786 >"${TMP}/storage/.config/archr-ddr/trial"
expect "no test while the RAM is in trial" "ddr_busy" "$(run test cpu -75000 | field error)"
expect "no offset either" "ddr_busy" "$(run offset cpu -25000 | field error)"
expect "brief says why" "ddr" "$(run brief | field busy)"
rm -f "${TMP}/storage/.config/archr-ddr/trial"

# Too hot: the test stops, not failed.
echo 95000 >"${TMP}/sys/class/thermal/thermal_zone0/temp"
run test cpu -75000 >/dev/null
expect "too hot stops it" "stopped" "$(run brief | field test.state)"
echo 55000 >"${TMP}/sys/class/thermal/thermal_zone0/temp"

# reset: stock voltages, the ladder's knowledge kept.
run reset >/dev/null
expect "reset: stock" "0" "$(volts)"
expect "reset keeps what passed" "-62.5" "$(run brief | field passed)"

# An old overlay with CPU nodes (before linux 48): the boot leaves the
# steps alone until the tree is the stock one again.
python3 -I - "${TMP}" <<'PY'
import struct, sys
d = sys.argv[1] + "/proc/device-tree/opp-table-0/opp-1416000000/opp-microvolt"
open(d, "wb").write(struct.pack(">3I", 1325000, 1325000, 1350000))
PY
mv "${TMP}/sys/module/px30_cpu_volt" "${TMP}/px30_cpu_volt"   # the old kernel
run offset cpu -25000 >/dev/null
mv "${TMP}/px30_cpu_volt" "${TMP}/sys/module/px30_cpu_volt"   # updated
expect "the old overlay moved the CPU" "0" "$(cmp -s "${ACTIVE}" "${NEUTRAL}" && echo 1 || echo 0)"
echo 0 >"${VOLTS}"
expect "not moved over an old overlay" "false" "$(run boot | field applied)"
expect "kernel untouched" "0" "$(volts)"
expect "the overlay loses its CPU nodes" "1" "$(cmp -s "${ACTIVE}" "${NEUTRAL}" && echo 1)"
python3 -I - "${TMP}" <<'PY'
import struct, sys
d = sys.argv[1] + "/proc/device-tree/opp-table-0/opp-1416000000/opp-microvolt"
open(d, "wb").write(struct.pack(">3I", 1350000, 1350000, 1350000))
PY
expect "the next boot moves them at runtime" "true" "$(run boot | field applied)"
expect "the same offset" "-25" "$(run brief | field offset)"

[ ${FAILED} -eq 0 ] && echo "ok   archr-boot-tuning runtime"
exit ${FAILED}
