#!/usr/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Host test for "Start M8C.sh": without a Dirtywave M8 on USB it goes back to
# the launcher with a notice instead of leaving m8c open; with one, m8c runs.
#   bash projects/ArchR/packages/apps/m8c/tests/start_m8c_test.sh
set -eu
pkg=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }
mkdir -p "$tmp/bin" "$tmp/usb/usb1" "$tmp/usb/1-1"
echo 1d6b > "$tmp/usb/usb1/idVendor"; echo 0002 > "$tmp/usb/usb1/idProduct"
for cmd in modprobe aconnect pactl pw-loopback pkill sway_fullscreen; do printf '#!/bin/sh\nexit 0\n' > "$tmp/bin/$cmd"; done
printf '#!/bin/sh\nprintf "%%s\\n" "$@" > "%s/toast"\n' "$tmp" > "$tmp/bin/archr-toast"
printf '#!/bin/sh\ntouch "%s/ran"\n' "$tmp" > "$tmp/bin/m8c"
chmod +x "$tmp/bin/"*
cat > "$tmp/profile" <<PROFILE
PATH="$tmp/bin:\$PATH"
set_kill() { echo "\$*" > "$tmp/kill"; }
get_setting() { [ "\$1" = system.language ] && echo "\${LANGUAGE_SET:-}"; }
PROFILE
sed -e "s#/etc/profile#$tmp/profile#" -e "s#/storage/#$tmp/storage/#g" \
    -e "s#/usr/bin/m8c#$tmp/bin/m8c#" -e "s#/usr/config/#$tmp/config/#g" \
    -e "s#/sys/bus/usb/devices#$tmp/usb#g" "$pkg/scripts/Start M8C.sh" > "$tmp/start"
launch() { rm -f "$tmp/ran" "$tmp/toast"; bash "$tmp/start" >/dev/null 2>&1; }

launch || fail "exit code without an M8"
[ ! -e "$tmp/ran" ] || fail "m8c opened without an M8"
grep -q 'Dirtywave M8' "$tmp/toast" || fail "no notice"
LANGUAGE_SET=pt_BR launch; grep -q 'Ligue' "$tmp/toast" || fail "no notice in Portuguese"
# Another device on the port is not an M8, nor is another Teensy.
echo 16c0 > "$tmp/usb/1-1/idVendor"; echo 0483 > "$tmp/usb/1-1/idProduct"
launch; [ ! -e "$tmp/ran" ] || fail "m8c opened for another device"
for product in 048a 048b; do
  echo $product > "$tmp/usb/1-1/idProduct"
  launch || fail "exit code with an M8 ($product)"
  [ -e "$tmp/ran" ] || fail "m8c did not open with an M8 ($product)"
  [ ! -e "$tmp/toast" ] || fail "notice with an M8 ($product)"
done
echo "Start M8C checks passed"
