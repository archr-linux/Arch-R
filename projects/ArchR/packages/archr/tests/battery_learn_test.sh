#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)
#
# Host test for archr-battery-learn on a fake power_supply directory: a
# cycle from a full charge to the power off teaches the capacity, a cycle
# without a full start teaches nothing, the counter goes to 0 at the power
# off, the current added up wins over a counter stopped at 0, the mean
# of the last cycles, a counter that moved while off drops the cycle, and
# a counter set down by the kernel near empty is not taken as given.
#   bash projects/ArchR/packages/archr/tests/battery_learn_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
PKG=$(dirname "${HERE}")
LEARN="${PKG}/sources/scripts/archr-battery-learn"
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
FAILED=0
BAT="${TMP}/battery"
mkdir -p "${BAT}"
echo "boot-a" >"${TMP}/boot_id"
echo 1000 >"${TMP}/clock"

check() {
  if [ "$2" != "$3" ]; then
    echo "FAIL: $1: got '$2', expected '$3'"
    FAILED=1
  fi
}

state() { sed -n "s/^$1=//p" "${TMP}/state"; }

# A fake gauge: status, counter, capacity, current (uA, negative on
# battery), design.
gauge() {
  echo "$1" >"${BAT}/status"
  echo "$2" >"${BAT}/charge_now"
  echo "$3" >"${BAT}/charge_full"
  echo "${4:-0}" >"${BAT}/current_avg"
  echo 3200000 >"${BAT}/charge_full_design"
  if [ -n "${5:-}" ]; then echo "$5" >"${BAT}/voltage_avg"; else rm -f "${BAT}/voltage_avg"; fi
}

# The clock moves 10 seconds per wait, or what the jump file says once; the
# counter takes what the next_now file says, once.
cat >"${TMP}/tick" <<TICK
#!/bin/bash
step=10
[ -s "${TMP}/jump" ] && { step=\$(cat "${TMP}/jump"); rm -f "${TMP}/jump"; }
[ -s "${TMP}/next_now" ] && { cat "${TMP}/next_now" >"${BAT}/charge_now"; rm -f "${TMP}/next_now"; }
echo \$((\$(cat "${TMP}/clock") + step)) >"${TMP}/clock"
TICK
chmod +x "${TMP}/tick"

run() {
  BATTERY="${BAT}" STATE="${TMP}/state" BOOT_ID="${TMP}/boot_id" \
    SLEEP="${TMP}/tick" NOW="cat ${TMP}/clock" ROUNDS="${ROUNDS:-1}" \
    bash "${LEARN}" "$@" >>"${TMP}/log" 2>&1
}

# 1. Full charge: the cycle starts at the counter.
gauge Charging 3200000 3200000 0
run
check "full starts a cycle" "$(state anchor)" 3200000

# 2. Discharge to the power off: counter 3200000 -> 747000 = 2453000.
gauge Discharging 747000 3200000 -500000
ROUNDS=3 run
run empty
check "capacity learned from the counter" "$(state fcc)" 2453000
check "applied to the gauge" "$(cat "${BAT}/charge_full")" 2453000
check "counter to 0" "$(cat "${BAT}/charge_now")" 0
check "cycle closed" "$(state anchor)" ""

# 3. A power off without a full charge before it: capacity kept, counter 0.
gauge Discharging 400000 2453000 -500000
run
run empty
check "no full start: capacity kept" "$(state fcc)" 2453000
check "no full start: counter 0" "$(cat "${BAT}/charge_now")" 0

# 4. A pack larger than the capacity: the counter stops at 0, the current
# added up says more: 300 readings 10 s apart at 3 A = 2500000 uAh
# (8333 a reading, rounded down: 2499900).
gauge Charging 2453000 2453000 0
run
gauge Discharging 0 2453000 -3000000
ROUNDS=301 run
run empty
check "the current wins over a stopped counter" "$(state history)" "2453000 2499900"
check "mean of the cycles" "$(state fcc)" 2476450

# 5. A counter that moved while off drops the cycle.
gauge Charging 2476450 2476450 0
run
check "cycle open" "$(state anchor)" 2476450
echo "boot-b" >"${TMP}/boot_id"
gauge Discharging 1400000 2476450 0
run empty
check "moved while off: capacity kept" "$(state fcc)" 2476450
grep -q "cycle dropped" "${TMP}/log" || { echo "FAIL: no 'cycle dropped' in the log"; FAILED=1; }

# 5b. Issue #99: the kernel re-seeds the counter at boot from the rest
# voltage. No charger while off and the rest voltage did not rise: the
# cycle goes on, and the counter's move is kept out of its drop.
# Boot a: full, then 1 reading on battery at 3.85 V, -0.2 A (rests at
# 3850000 + 200000 * 0.18 = 3886000). Boot b: the counter came back
# 217000 higher, rest voltage the same.
gauge Charging 2476450 2476450 0 4150000
run
gauge Discharging 2000000 2476450 -200000 3850000
ROUNDS=2 run
check "rest voltage saved" "$(state lastv)" 3886000
echo "boot-c" >"${TMP}/boot_id"
gauge Discharging 2217000 2476450 -200000 3850000
run
check "re-seeded at boot, voltage unchanged: cycle kept" "$(state anchor)" 2476450
check "the move kept apart (negative)" "$(state jumped)" -217000
gauge Discharging 300000 2476450 -200000 3400000
run empty
check "the cycle counts across the power off" "$(state history)" "2453000 2499900 2393450"
grep -q "re-seeded" "${TMP}/log" || { echo "FAIL: no 're-seeded' in the log"; FAILED=1; }

# 5c. The rest voltage rose more than 50 mV while off: charged off, dropped.
gauge Charging 2476450 2476450 0 4150000
run
gauge Discharging 1500000 2476450 -200000 3700000
ROUNDS=2 run
echo "boot-d" >"${TMP}/boot_id"
gauge Discharging 1900000 2476450 -200000 3800000
run
check "rest voltage rose while off: cycle dropped" "$(state anchor)" ""

# 5d. On a charger at boot with a moved counter: dropped too.
gauge Charging 2476450 2476450 0 4150000
run
gauge Discharging 1500000 2476450 -200000 3700000
ROUNDS=2 run
echo "boot-e" >"${TMP}/boot_id"
gauge Charging 1700000 2476450 300000 3720000
run
check "charging at boot with a moved counter: cycle dropped" "$(state anchor)" ""
rm -f "${BAT}/voltage_avg"

# 6. A gap longer than a minute (a suspend) adds no current.
gauge Charging 2476450 2476450 0
run
gauge Discharging 2000000 2476450 -1000000
echo 600 >"${TMP}/jump"
ROUNDS=2 run
check "a suspend adds nothing" "$(state used)" 0
ROUNDS=2 run
check "10 s at 1 A after it" "$(state used)" 2777

# 7. The kernel sets a worn pack's counter down near empty (patch 070):
# 1200000 -> 100000 in one 10 s reading at 0.5 A, 1388 of it the current.
# The counter's drop is 2476450 - 100000 - 1098612 = 1277838, not 2376450.
gauge Charging 2476450 2476450 0
run
gauge Discharging 1200000 2476450 -500000
echo 100000 >"${TMP}/next_now"
ROUNDS=3 run
check "set down kept apart" "$(state jumped)" 1098612
run empty
check "a counter set down is not given" "$(state history)" "2499900 2393450 1277838"
check "cycle closed, set down cleared" "$(state jumped)" 0

# 8. A counter that cannot be set (the RK3562 kernel) or no counter at all
# (another gauge): the service does nothing.
cp "${TMP}/state" "${TMP}/state.before"
echo 500000 >"${BAT}/charge_now"
chmod 444 "${BAT}/charge_now"
run empty
cmp -s "${TMP}/state" "${TMP}/state.before" || { echo "FAIL: touched the state with a read-only counter"; FAILED=1; }
check "read-only counter left alone" "$(cat "${BAT}/charge_now")" 500000
rm -f "${BAT}/charge_now"
cp "${TMP}/state" "${TMP}/state.before"
run empty
cmp -s "${TMP}/state" "${TMP}/state.before" || { echo "FAIL: touched the state without charge_now"; FAILED=1; }

if [ "${FAILED}" = 0 ]; then
  echo "battery_learn_test: ok"
else
  echo "--- log"
  cat "${TMP}/log"
fi
exit "${FAILED}"
