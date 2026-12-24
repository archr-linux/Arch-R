#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)
#
# Host test for archr-install-cpu-cap: the ceiling goes down to the highest
# frequency at or below 1296 MHz while pacman installs and comes back after;
# a ceiling already lower is left alone.
#   bash projects/ArchR/packages/archr/tests/install_cpu_cap_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT="${HERE}/../sources/scripts/archr-install-cpu-cap"
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
FAILED=0
check() {
  if [ "${2}" = "${3}" ]; then echo "ok   ${1}"; else echo "FAIL ${1}: got '${2}', want '${3}'"; FAILED=1; fi
}
policy() {
  mkdir -p "${TMP}/cpufreq/${1}"
  echo "600000 816000 1008000 1200000 1296000 1416000" >"${TMP}/cpufreq/${1}/scaling_available_frequencies"
  echo "${2}" >"${TMP}/cpufreq/${1}/scaling_max_freq"
}
cap() { CPUFREQ="${TMP}/cpufreq" STATE="${TMP}/state" bash "${SCRIPT}" "$@"; }
max() { cat "${TMP}/cpufreq/${1}/scaling_max_freq"; }

policy policy0 1416000
cap on
check "1416 MHz goes down to 1296 MHz" "$(max policy0)" 1296000
cap on
cap off
check "off puts 1416 MHz back (on twice keeps the first ceiling)" "$(max policy0)" 1416000
check "off removes the state" "$([ -e "${TMP}/state" ] && echo kept || echo gone)" gone

echo 1200000 >"${TMP}/cpufreq/policy0/scaling_max_freq"
cap on
check "a ceiling already lower stays" "$(max policy0)" 1200000
cap off
check "and is not touched by off" "$(max policy0)" 1200000

echo "600000 1008000 1416000" >"${TMP}/cpufreq/policy0/scaling_available_frequencies"
echo 1416000 >"${TMP}/cpufreq/policy0/scaling_max_freq"
cap on
check "no 1296 MHz step: the highest below it" "$(max policy0)" 1008000
cap off
check "and back" "$(max policy0)" 1416000

cap off
check "off with nothing kept changes nothing" "$(max policy0)" 1416000
CPUFREQ="${TMP}/none" STATE="${TMP}/state2" bash "${SCRIPT}" on
check "no cpufreq: no failure" "$?" 0
check "wrong argument" "$(cap bad 2>/dev/null; echo $?)" 2

exit ${FAILED}
