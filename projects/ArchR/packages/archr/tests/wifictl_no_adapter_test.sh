#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2027-present ArchR (https://github.com/archr-linux/Arch-R)
#
# Wi-Fi off must work on a console with no adapter: with "disable" failing,
# the launcher's switch went back to on and could never be turned off.
#   bash projects/ArchR/packages/archr/tests/wifictl_no_adapter_test.sh
set -u
here=$(cd "$(dirname "$0")/../sources/scripts" && pwd)
export T
T=$(mktemp -d)
trap 'rm -rf "${T:?}"' EXIT
mkdir -p "$T"/{bin,run,sys/class/net,sys/devices/platform/x.usb2phy}
phy="$T/sys/devices/platform/x.usb2phy"
sed -e 's|/etc/profile.d/001-functions|$T/profile|g' -e 's|/etc/profile|$T/profile|g' \
  -e 's|/run/|$T/run/|g' -e 's|/sys/|$T/sys/|g' "$here/wifictl" >"$T/wifictl"
chmod +x "$T/wifictl"
echo 'get_setting() { case $1 in wifi.internal.enabled) echo "${INTERNAL:-}" ;; wifi.adhoc.channel) echo 6 ;; esac; }; set_setting() { :; }' >"$T/profile"
printf '#!/bin/sh\necho "rfkill $*" >>"$T/calls"\n' >"$T/bin/rfkill"
printf '#!/bin/sh\nexit 0\n' | tee "$T/bin/sleep" "$T/bin/iwctl" "$T/bin/systemctl" >"$T/bin/journalctl"
chmod +x "$T"/bin/*
export PATH="$T/bin:$PATH"
failed=0
check() { if eval "$2"; then echo "ok: $1"; else echo "FAIL: $1"; failed=1; fi; }
run() { : >"$T/calls"; bash "$T/wifictl" "$@" >/dev/null 2>"$T/err"; rc=$?; }

echo unsupported >"$phy/usb_switch_gpio"
echo untouched >"$phy/usb_switch_ext"
run disable
check "no adapter: Wi-Fi off succeeds" '[ "$rc" = 0 ]'
check "no adapter: the radio is blocked" 'grep -qx "rfkill block wifi" "$T/calls"'
check "no mux: the port's supply is left alone" 'grep -qx untouched "$phy/usb_switch_ext"'
run enable
check "no adapter: Wi-Fi on still says so" '[ "$rc" = 1 ] && grep -q "no WiFi interface" "$T/err"'
run scanlist --detail
check "no adapter: a scan still says so" '[ "$rc" = 1 ] && grep -q "no WiFi interface" "$T/err"'

echo 0 >"$phy/usb_switch_gpio"
run disable
check "mux on the internal adapter: the lines go to the port" '[ "$rc" = 0 ] && grep -qx 1 "$phy/usb_switch_gpio" && grep -qx 1 "$phy/usb_switch_ext"'
# The supply is counted: a second reference would never be released.
echo untouched >"$phy/usb_switch_ext"
run disable
check "mux already on the port: no second supply reference" '[ "$rc" = 0 ] && grep -qx untouched "$phy/usb_switch_ext"'

INTERNAL=0 run disable
check "internal Wi-Fi off and no other adapter: Wi-Fi off succeeds" '[ "$rc" = 0 ]'
exit "$failed"
