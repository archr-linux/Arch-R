#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Feed kernel lines (journalctl -o short-monotonic) into the real counter,
# without sysfs, the journal or a USB device.
set -euo pipefail
script="$(dirname "$0")/../sources/scripts/archr-wifi-mcu-guard"
guard=$(mktemp)
trap 'rm -f "$guard"' EXIT
sed -e '/^eligible() {$/,/^}$/c\eligible() { [ -z "${NOT_ELIGIBLE:-}" ]; }' "$script" > "$guard"

failed=0
mcu() { echo "[ $1.153287] r36s kernel: mt7601u 1-1:1.0: Error: send MCU cmd failed:-110"; }
urb() { echo "[ $1.020000] r36s kernel: mt7601u 1-1:1.0: Error: MCU resp urb failed:-71"; }
burst() { local t; for t in "$@"; do mcu "$t"; done; }

check() {
    local label=$1 expected=$2 input=$3 actual
    actual=$(printf '%s\n' "$input" | ARCHR_WIFI_MCU_JOURNAL=cat ARCHR_WIFI_MCU_REPLUG='echo replug' \
        bash "$guard" | awk '/^replug$/ { n++ } END { print n+0 }')
    if [ "$actual" = "$expected" ]; then
        echo "ok - $label"
    else
        echo "FAIL - $label ($actual re-plugs, expected $expected)"
        failed=1
    fi
}

check "four errors are not a burst" 0 "$(burst 100 101 102 103)"
check "five errors in 30 s re-plug once" 1 "$(burst 3508 3508 3509 3509 3510)"
check "the real 1a28cbd6e04f storm (25 errors in 43 s) re-plugs" 1 \
    "$(burst 3508 3508 3509 3509 3510 3510 3511 3511 3512 3512 3513 3543 3544 3544 3545 3545)"
check "errors spread over minutes are not a burst" 0 "$(burst 100 140 180 220 260 300)"
check "MCU resp urb failures count too" 1 "$(for t in 50 51 52 53 54; do urb "$t"; done)"
check "other adapters and USB bus errors are ignored" 0 "$(for t in 1 2 3 4 5 6; do
    echo "[ $t.000000] r36s kernel: rtl8xxxu 1-1:1.0: Error: send MCU cmd failed:-110"
    echo "[ $t.100000] r36s kernel: mt7601u 1-1:1.0: Vendor request req:07 off:1718 failed:-71"; done)"
check "a line without a kernel timestamp is skipped" 0 "$(for t in 1 2 3 4 5; do
    echo "r36s kernel: mt7601u 1-1:1.0: Error: send MCU cmd failed:-110"; done)"
check "at most three re-plugs in an hour" 3 "$(for b in 0 100 200 300 400; do
    burst $((1000 + b)) $((1000 + b)) $((1001 + b)) $((1001 + b)) $((1002 + b)); done)"
check "a fourth one an hour later is allowed" 4 "$(for b in 0 100 200 3700; do
    burst $((1000 + b)) $((1000 + b)) $((1001 + b)) $((1001 + b)) $((1002 + b)); done)"
actual=$(burst 10 11 12 13 14 | NOT_ELIGIBLE=1 ARCHR_WIFI_MCU_JOURNAL=cat ARCHR_WIFI_MCU_REPLUG='echo replug' \
    bash "$guard" | grep -c '^replug$' || true)
if [ "$actual" = 0 ]; then echo "ok - not eligible: no re-plug"; else echo "FAIL - not eligible re-plugged"; failed=1; fi
exit "$failed"
