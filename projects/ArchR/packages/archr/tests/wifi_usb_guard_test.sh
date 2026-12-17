#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Feed iwd 3.12 notices into the real counter, without sysfs or systemd.
set -euo pipefail
script="$(dirname "$0")/../sources/scripts/archr-wifi-usb-guard"
guard=$(mktemp)
trap 'rm -f "$guard"' EXIT
{
    sed -n '/^WINDOW_S=/,/^JOURNAL=/p' "$script"
    echo 'wifi_dev() { echo wlan0; }
          connected() { return 1; }
          replug() { echo replug; }
          log() { :; }'
    sed -n '/^resets=0$/,$p' "$script"
} > "$guard"

failed=0
failure='event: connect-failed, status: 1'
check() {
    local label=$1 expected=$2 actual
    shift 2
    actual=$(printf '%s\n' "$@" | ARCHR_WIFI_GUARD_JOURNAL=cat bash "$guard" | awk '/^replug$/ { n++ } END { print n+0 }')
    if [ "$actual" = "$expected" ]; then
        echo "ok - $label"
    else
        echo "FAIL - $label ($actual re-plugs, expected $expected)"
        failed=1
    fi
}
check "profile errors alone do not re-plug" 0 "Error loading /lab//LabSSID.psk"
check "three failed joins" 1 "$failure" "$failure" "$failure"
for state in connected roaming ft-roaming fw-roaming; do
    check "$state clears earlier failures" 0 "$failure" "$failure" \
        "event: state, old: connecting (auto), new: $state" "$failure"
done
check "leaving connected is not a success" 1 "$failure" "$failure" \
    "event: state, old: connected, new: disconnected" "$failure"
check "legacy success notice" 0 "$failure" "$failure" "event: connected" "$failure"
check "at most two re-plugs" 2 "$failure" "$failure" "$failure" "$failure" "$failure" \
    "$failure" "$failure" "$failure" "$failure"
exit "$failed"
