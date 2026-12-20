#!/bin/bash
# Exercise the real dispatch and sysfs traversal with a private OTG tree.
set -eu
scripts=$(cd "$(dirname "$0")/../sources/scripts" && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
cd "$t"
port=$t/sys/devices/platform/ff300000.usb/usb1/1-1
mkdir -p "$port" sys/class/{net,udc/otg} run
ln -s "$t/sys/devices/platform/ff300000.usb" sys/class/udc/otg/device
export PATH="$t:$PATH"
for name in wifictl archr-wifi-internal archr-wifi-rebind archr-wifi-usb-guard; do
  [ -e "$scripts/$name" ] || continue
  sed -e "s|}/sys\\\$|}$t/sys\$|;s|/etc/profile.*|$t/profile|;s|/sys/|$t/sys/|g;s|/usr/bin/|$t/|g;s|/run/|$t/run/|g" "$scripts/$name" >"$name"
  chmod +x "$name"
done
cat >profile <<'EOF'
get_setting() { [ ! -f "$1" ] || cat "$1"; }
set_setting() { echo "$2" >"$1"; }
ip() { echo "ip $*" >>log; }
systemctl() { echo "systemctl $*" >>log; }
modprobe() { if [ "$1" = -R ]; then echo wifi_test; return; fi; echo "modprobe $*" >>log; ln -sfn "$dev" sys/class/net/wlan0/device; }
sleep() { :; }
EOF
# A board with the hardware mux (patch 0026): its onboard adapter sits
# straight on the OTG port, so a direct device can be the internal one.
mux=$t/sys/devices/platform/ff2c0000.syscon/ff2c0000.syscon:usb2phy@100
mkdir -p "$mux" sys/bus/usb/devices
echo 0 >"$mux/usb_switch_gpio"
ln -s "$port" sys/bus/usb/devices/1-1
echo 1 >wifi.enabled
echo Lab >wifi.ssid
device() {
  export dev="$1/${1##*/}:1.0"
  mkdir -p "$dev" "sys/class/net/$2"
  ln -sfn "$dev" "sys/class/net/$2/device"
  echo unknown >"$1/removable"
  echo 1 >"$1/authorized"
  echo 00 >"$1/bDeviceClass"
  echo 0bda >"$1/idVendor"
  echo 0179 >"$1/idProduct"
  mkdir -p "$dev/driver" "$t/modules/wifi_test"
  ln -sfn "$t/modules/wifi_test" "$dev/driver/module"
  echo usb:v0BDAp0179 >"$dev/modalias"
}
reject() { if "$@" >/dev/null; then echo "unexpected success: $*"; exit 1; fi; }
ctl() { wifictl internal "$@"; }
reject ctl status
device "$t/sys/usb2/2-1" wlx1
reject ctl off
device "$port" wlan0
echo removable >"$port/removable"
reject ctl off
echo unknown >"$port/removable"
[ "$(ctl status)" = on ]
ctl off
grep -qx 'ip link set dev wlan0 down' log
[ "$(cat wifi.internal.module)" = wifi_test ]
[ "$(cat "$port/authorized")" = 0 ]
[ "$(cat sys/usb2/2-1/authorized)" = 1 ]
archr-wifi-internal blocked "$port"
reject archr-wifi-internal blocked "$t/sys/usb2/2-1"
if [ -f archr-wifi-usb-guard ]; then
  sed -n '/^wifi_dev()/,/^# The empty-scan/p' archr-wifi-usb-guard >guard-functions
  . ./guard-functions
  reject replug wlan0 "$port"
  [ "$(cat "$port/authorized")" = 0 ]
fi
# An interface that lingered after power loss must not trigger recovery.
mv sys/class/net/wlx1 ./external
reject wifictl enable
mv external sys/class/net/wlx1
unlink sys/class/net/wlan0/device
[ "$(ctl status)" = off ]
echo 1 >"$port/authorized"
echo 1234 >"$port/idProduct"
reject ctl boot
reject ctl on
[ "$(cat "$port/authorized")" = 1 ]
echo 0179 >"$port/idProduct"
ctl boot
[ "$(cat "$port/authorized")" = 0 ]
echo 1 >"$port/authorized"
archr-wifi-rebind "${dev#"$t/sys"}"
[ "$(cat "$port/authorized")" = 0 ]
# Re-enable before a netdev exists. Record saved-profile reconnect separately.
mv wifictl dispatch
printf '#!/bin/bash\necho "$*" >>log\n' >wifictl
chmod +x wifictl
dispatch internal on
[ "$(cat "$port/authorized")" = 1 ]
grep -qx 'modprobe -q wifi_test' log
grep -qx 'ip link set dev wlan0 up' log
grep -qx 'systemctl restart iwd.service' log
for i in {1..20}; do grep -qx connect log && break; sleep 0.05; done
grep -qx connect log
[ "$(cat wifi.ssid)" = Lab ] && [ "$(cat wifi.enabled)" = 1 ]
dispatch internal off
# Device reappears with its driver automatically this time.
dispatch internal on
[ "$(grep -c '^modprobe ' log)" = 1 ]
mv dispatch wifictl
unlink sys/class/net/wlan0/device
echo 09 >"$port/bDeviceClass"
device "$port/1-1.3" wlan0
echo abcd >"$port/1-1.3/idVendor"
device "$port/1-1.4" wlan1
reject ctl off
unlink sys/class/net/wlan1/device
ctl off
[ "$(cat "$port/1-1.3/authorized")" = 0 ]
[ "$(cat "$port/authorized")" = 1 ]
[ "$(cat "$port/1-1.4/authorized")" = 1 ]
# No mux (R36S and its clones): the device straight on the OTG port is the
# user's dongle, never the onboard adapter. 3.3.0 let "internal Wi-Fi off"
# save it and block it for good; boot gives it back.
unlink sys/class/net/wlan0/device
echo 00 >"$port/bDeviceClass"
echo 0bda >"$port/idVendor"
device "$port" wlan0
echo 1 >wifi.internal.enabled
: >wifi.internal.usb
echo unsupported >"$mux/usb_switch_gpio"
reject ctl status
reject ctl off
[ "$(cat "$port/authorized")" = 1 ]
echo 0 >wifi.internal.enabled
echo 1-1:0bda:0179 >wifi.internal.usb
echo 0 >"$port/authorized"
reject archr-wifi-internal blocked "$port"
ctl boot || :
[ "$(cat wifi.internal.enabled)" = 1 ]
[ -z "$(cat wifi.internal.usb)" ]
[ "$(cat "$port/authorized")" = 1 ]
mv "$mux/usb_switch_gpio" "$t/gone"
echo 0 >wifi.internal.enabled
echo 1-1:0bda:0179 >wifi.internal.usb
echo 0 >"$port/authorized"
ctl boot || :
[ "$(cat wifi.internal.enabled)" = 1 ] && [ "$(cat "$port/authorized")" = 1 ]
echo 'ok - direct OTG, USB hub, ambiguity, wrong VID:PID, persistence and reconnect'
echo 'ok - without a mux the OTG dongle is never the onboard adapter, and a 3.3.0 block is undone'
