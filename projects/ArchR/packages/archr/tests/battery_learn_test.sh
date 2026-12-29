#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)
#
# Host test for archr-battery-learn on a fake power_supply directory: a
# cycle from a full charge to the power off teaches the capacity, a cycle
# without a full start teaches nothing, the counter goes to 0 at the power
# off, the current added up wins over a counter stopped at 0, the median
# of the last cycles, a counter that moved while off drops the cycle, a
# counter set down by the kernel near empty is not taken as given, a
# capacity outside 60-130% of the design is no measure and is forgotten,
# one cycle far from the capacity is held until a second confirms it, a
# gauge that started over puts the capacity aside, a cycle starts only at
# a finished charge, and a counter left low (charged while off) is raised
# to the level the pack's voltage gives at least.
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
  BATTERY="${BAT}" STATE="${TMP}/state" BOOT_ID="${TMP}/boot_id" BATTERY_DT="${DT:-${TMP}/no-dt}" \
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
check "median of the cycles, in whole mAh" "$(state fcc)" 2476000

# 5. A counter that moved while off drops the cycle.
gauge Charging 2476450 2476450 0
run
check "cycle open" "$(state anchor)" 2476450
echo "boot-b" >"${TMP}/boot_id"
gauge Discharging 1400000 2476450 0
run empty
check "moved while off: capacity kept" "$(state fcc)" 2476000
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
# 400000 -> 0 in one 10 s reading at 0.5 A, 1388 of it the current.
# The counter's drop is 2476450 - 0 - 398612 = 2077838, not 2476450.
gauge Charging 2476450 2476450 0
run
gauge Discharging 400000 2476450 -500000
echo 0 >"${TMP}/next_now"
ROUNDS=3 run
check "set down kept apart" "$(state jumped)" 398612
run empty
check "a counter set down is not given" "$(state history)" "2499900 2393450 2077838"
check "cycle closed, set down cleared" "$(state jumped)" 0
check "median of three" "$(state fcc)" 2393000

# 9. A cycle outside 60-130% of the design (3200000) is no measure.
gauge Charging 2393000 2393000 0
run
gauge Discharging 600000 2393000 -500000
ROUNDS=2 run
run empty
check "56% of the design: no measure" "$(state history)" "2499900 2393450 2077838"
grep -q "is no measure" "${TMP}/log" || { echo "FAIL: no 'is no measure' in the log"; FAILED=1; }

# 10. A capacity left out of it (an older version took 1752508 uAh): the
# history and the capacity forgotten, the gauge back to the design.
printf 'fcc=1752508\nhistory=1752508 1752508\n' >"${TMP}/state"
gauge Discharging 1000000 1752000 -300000
run
check "implausible capacity forgotten" "$(state fcc)" ""
check "implausible history forgotten" "$(state history)" ""
check "the gauge back to the design" "$(cat "${BAT}/charge_full")" 3200000

# 11. One cycle far from the capacity is held; a second like it replaces
# the capacity (another pack); a held one is dropped by a normal cycle.
printf 'fcc=2453000\nhistory=2453000 2453000 2453000\n' >"${TMP}/state"
cycle() { # a full charge at $1, then a power off with the counter at $2
  gauge Charging "$1" "$1" 0
  run
  gauge Discharging "$2" "$1" -500000
  run
  run empty
}
cycle 3150000 50000
check "an outlier is held" "$(state pending)" 3100000
check "the capacity kept" "$(state fcc)" 2453000
cycle 3150000 50000
check "a second one replaces the history" "$(state history)" "3100000 3100000"
check "the new pack's capacity" "$(state fcc)" 3100000
check "nothing held after" "$(state pending)" ""
cycle 3100000 1100000
check "far again: held" "$(state pending)" 2000000
cycle 3100000 100000
check "a normal cycle drops the held one" "$(state pending)" ""
check "and counts" "$(state history)" "3100000 3100000 3000000"

# 12. The gauge reads the design capacity again (the PMIC lost its memory:
# the battery out, another one in): the capacity is not applied, the
# open cycle ends, and the next cycle replaces the capacity.
printf 'fcc=2453000\nhistory=2453000 2453000\nanchor=2453000\n' >"${TMP}/state"
gauge Discharging 2000000 3200000 -300000
run
check "started over: put aside" "$(state stale)" 1
check "started over: not applied" "$(cat "${BAT}/charge_full")" 3200000
check "started over: cycle ended" "$(state anchor)" ""
run
check "still not applied at the next start" "$(cat "${BAT}/charge_full")" 3200000
cycle 3200000 300000
check "measured again: replaces" "$(state history)" 2900000
check "measured again: capacity" "$(state fcc)" 2900000
check "measured again: applied" "$(cat "${BAT}/charge_full")" 2900000
check "measured again: no longer aside" "$(state stale)" ""

# 13. A cycle starts at a finished charge only: a counter clamped at the
# capacity while the pack still takes 0.9 A at 4.0 V is no full charge.
printf 'fcc=2900000\nhistory=2900000\n' >"${TMP}/state"
gauge Charging 2900000 2900000 900000 4000000
echo 4200000 >"${BAT}/constant_charge_voltage_max"
echo 320000 >"${BAT}/charge_term_current"
run
check "still charging hard: no cycle" "$(state anchor)" ""
gauge Charging 2900000 2900000 150000 4160000
run
check "at the charge voltage, under the termination current: cycle" "$(state anchor)" 2900000
printf 'fcc=2900000\nhistory=2900000\n' >"${TMP}/state"
gauge Full 2900000 2900000 250000 4050000
run
check "the charger says Full: cycle" "$(state anchor)" 2900000
rm -f "${BAT}/constant_charge_voltage_max" "${BAT}/charge_term_current"

# 14. A counter left low (run flat, the counter set to 0, charged while
# off): the voltage under load reads L on the ocv table, and the pack has
# at least 2L - 100 %. The R36S's table (its resistance is not used).
DT="${TMP}/dt"
mkdir -p "${DT}"
be32() { local v; for v in "$@"; do printf '\\x%02x\\x%02x\\x%02x\\x%02x' $((v >> 24 & 255)) $((v >> 16 & 255)) $((v >> 8 & 255)) $((v & 255)); done; }
printf "$(be32 180000)" >"${DT}/factory-internal-resistance-micro-ohms"
printf "$(be32 4047974 100 4002944 95 3968924 90 3919950 85 3888450 80 3861850 75 3831540 70 \
  3799130 65 3768190 60 3745650 55 3726610 50 3711630 45 3696720 40 3685660 35 3674950 30 \
  3663050 25 3649470 20 3635260 15 3616920 10 3592440 5 3574170 0)" >"${DT}/ocv-capacity-table-0"
printf 'fcc=2900000\nhistory=2900000\n' >"${TMP}/state"
# 3.99 V at 0.4 A reads 93%: 86% at least.
gauge Discharging 0 2900000 -400000 3990000
ROUNDS=2 run
check "two readings: not yet" "$(cat "${BAT}/charge_now")" 0
ROUNDS=3 run
check "raised to the level the voltage guarantees" "$(cat "${BAT}/charge_now")" 2494000
grep -q "counter left low" "${TMP}/log" || { echo "FAIL: no 'counter left low' in the log"; FAILED=1; }
# Under a game's load (1.5 A) the lowest of the window counts: 3.90 V
# reads 81% (62% at least), 3.95 V would read 88% (76%).
cat >"${TMP}/tick" <<TICK
#!/bin/bash
step=10
[ -s "${TMP}/jump" ] && { step=\$(cat "${TMP}/jump"); rm -f "${TMP}/jump"; }
[ -s "${TMP}/next_now" ] && { cat "${TMP}/next_now" >"${BAT}/charge_now"; rm -f "${TMP}/next_now"; }
[ -s "${TMP}/next_v" ] && { cat "${TMP}/next_v" >"${BAT}/voltage_avg"; rm -f "${TMP}/next_v"; }
echo \$((\$(cat "${TMP}/clock") + step)) >"${TMP}/clock"
TICK
gauge Discharging 300000 2900000 -1500000 3900000
echo 3950000 >"${TMP}/next_v"
ROUNDS=3 run
check "under a game's load, the lowest of the window" "$(cat "${BAT}/charge_now")" 1798000
# Under RAISE_GAP points: left alone (70% counter, 86% at least).
gauge Discharging 2030000 2900000 -400000 3990000
ROUNDS=3 run
check "within 20 points: left alone" "$(cat "${BAT}/charge_now")" 2030000
# A voltage that guarantees little: left alone (3.75 V reads 55%, 10%).
gauge Discharging 0 2900000 -400000 3750000
ROUNDS=3 run
check "a middle voltage: left alone" "$(cat "${BAT}/charge_now")" 0
# Over 2 A, or on a charger and in the 10 minutes after it: left alone.
gauge Discharging 0 2900000 -2500000 3990000
ROUNDS=3 run
check "over 2 A: left alone" "$(cat "${BAT}/charge_now")" 0
gauge Charging 0 2900000 500000 4100000
echo Discharging >"${TMP}/next_status"
cat >"${TMP}/tick" <<TICK
#!/bin/bash
step=10
[ -s "${TMP}/next_status" ] && { cat "${TMP}/next_status" >"${BAT}/status"; echo -400000 >"${BAT}/current_avg"; echo 3990000 >"${BAT}/voltage_avg"; rm -f "${TMP}/next_status"; }
[ -s "${TMP}/jump" ] && { step=\$(cat "${TMP}/jump"); rm -f "${TMP}/jump"; }
[ -s "${TMP}/next_now" ] && { cat "${TMP}/next_now" >"${BAT}/charge_now"; rm -f "${TMP}/next_now"; }
echo \$((\$(cat "${TMP}/clock") + step)) >"${TMP}/clock"
TICK
ROUNDS=5 run
check "just after a charger: left alone" "$(cat "${BAT}/charge_now")" 0
# The same, 10 minutes later: raised.
gauge Charging 0 2900000 500000 4100000
echo Discharging >"${TMP}/next_status"
echo 600 >"${TMP}/jump"
ROUNDS=5 run
check "10 minutes after a charger: raised" "$(cat "${BAT}/charge_now")" 2494000
# The kernel set the counter down (near empty) in this discharge: no
# raise against it.
gauge Discharging 1000000 2900000 -400000 3990000
echo 0 >"${TMP}/next_now"
ROUNDS=5 run
check "after the kernel set it down: left alone" "$(cat "${BAT}/charge_now")" 0
# Without the device tree's table: left alone.
DT="${TMP}/no-dt"
gauge Discharging 0 2900000 -400000 3990000
ROUNDS=3 run
check "no ocv table: left alone" "$(cat "${BAT}/charge_now")" 0
DT="${TMP}/dt"
# In a cycle, the raise is no charge given: kept out of the drop.
gauge Full 2900000 2900000 0 4150000
run
gauge Discharging 1000000 2900000 -400000 3990000
ROUNDS=3 run
check "a raise in a cycle kept apart" "$(state jumped)" -1494000
unset DT
rm -f "${BAT}/voltage_avg"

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
