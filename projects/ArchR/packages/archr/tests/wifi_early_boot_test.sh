#!/bin/bash
# The USB device event precedes driver loading for its interfaces. If it
# arrived before /storage mounted, iwd's own start must still apply the hold.
set -eu
cd "$(dirname "$0")/.."
rule=udev.d/55-archr-internal-wifi.rules
pre=sources/systemd/10-archr-internal-wifi.conf
grep -Fqx 'ACTION=="add", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ATTR{authorized}=="1", ATTR{bDeviceClass}!="09", ATTR{removable}!="removable", PROGRAM=="/usr/bin/archr-wifi-internal blocked /sys%p", ATTR{authorized}="0"' "$rule"
if command -v udevadm >/dev/null && udevadm --help | grep -q verify; then
  udevadm verify "$rule"
fi
grep -Fxq 'ExecStartPre=-/usr/bin/archr-wifi-internal boot' "$pre"
grep -Fq 'iwd.service.d/10-archr-internal-wifi.conf' package.mk
grep -Fqx 'RequiresMountsFor=/storage' ../network/iwd/system.d/iwd.service
bash tests/wifi_internal_test.sh
