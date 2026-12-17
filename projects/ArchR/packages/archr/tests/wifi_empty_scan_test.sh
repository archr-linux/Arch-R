#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Drive the enable → timer → USB guard path with a fake /run and USB tree.
set -eu
here=$(cd "$(dirname "$0")/../sources/scripts" && pwd)
export T
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
mkdir -p "$T"/{run/usbgadget,sys/class/net/wlan0,iwd}
usb="$T/sys/devices/usb1/1-1"
mkdir -p "$usb/1-1:1.0"
ln -s "$usb/1-1:1.0" "$T/sys/class/net/wlan0/device"
echo 1 > "$usb/authorized"
echo 3 > "$T/sys/class/net/wlan0/ifindex"
echo '[Security]' > "$T/iwd/LabSSID.psk"
for script in wifictl archr-wifi-usb-guard; do
    sed -e 's|/etc/profile.d/001-functions|$T/profile|g' -e 's|/etc/profile|$T/profile|g' \
        -e 's|/run/|$T/run/|g' -e 's|/sys/|$T/sys/|g' -e 's|/var/lib/iwd|$T/iwd|g' \
        -e 's|/usr/bin/iwd_get-networks|get_list|g' \
        -e 's|/usr/bin/archr-wifi-usb-guard|$T/archr-wifi-usb-guard|g' \
        "$here/$script" > "$T/$script"
    chmod +x "$T/$script"
done
cat > "$T/profile" <<'MOCK'
get_setting() {
    case "$1" in
        wifi.enabled) if [ "$CASE" = off ]; then echo 0; else echo 1; fi ;;
        wifi.adhoc.enabled) if [ "$CASE" = ap ]; then echo 1; else echo 0; fi ;;
        wifi.adhoc.channel) echo 6 ;;
        wifi.ssid) echo LabSSID ;;
    esac
}
systemd-run() {
    printf '%s\n' "$@" > "$T/timer"
}
journalctl() {
    case " $* " in
        *" --show-cursor "*) echo '-- cursor: cursor-before-enable' ;;
        *" --after-cursor=cursor-before-enable "*)
            case "$CASE" in
                was_online) echo 'event: state, old: connecting, new: connected' ;;
                voluntary) echo 'event: state, old: autoconnect_full, new: disconnected' ;;
                no_history) return 1 ;;
            esac ;;
        *) return 1 ;;
    esac
}
rfkill() {
    [ "$1" = list ] || return 0
    if [ "$CASE" = soft ]; then echo 'Soft blocked: yes'; else echo 'Soft blocked: no'; fi
    if [ "$CASE" = hard ]; then echo 'Hard blocked: yes'; else echo 'Hard blocked: no'; fi
}
systemctl() {
    if [ "$1" = is-active ]; then [ "$CASE" = suspend ]; return; fi
    [ "$*" = 'restart iwd.service' ] && echo restart >> "$T/resets"
}
pidof() { return 0; }
ip() { if [ "$CASE" = address ]; then echo ' inet 192.0.2.1'; fi; }
timeout() {
    [ "$1" = --foreground ] && return 0  # wifictl wraps iwctl itself
    while [[ $1 = -* || $1 =~ ^[0-9]+$ ]]; do shift; done
    "$@"
}
iwctl() {
    case " $* " in
        *" show "*)
            case "$CASE" in
                joined) echo 'State connected' ;;
                joining) echo 'State connecting' ;;
                no_station) return 1 ;;
                *) echo 'State disconnected' ;;
            esac
            if [ "$CASE" = scanning ]; then echo 'Scanning yes'; else echo 'Scanning no'; fi ;;
        *" scan "*) [ "$CASE" != busy ] ;;
    esac
}
get_list() {
    case "$CASE" in
        appeared)
            if [ -e "$T/previous" ]; then echo Neighbour; fi
            touch "$T/previous" ;;
        other) printf 'Neighbour\twpa2\t88\t0\t0\n' ;;
        bus_error) return 1 ;;
    esac
}
iw() { if [ "$CASE" = kernel_bss ]; then echo 'BSS 00:11:22:33:44:55'; fi; }
sleep() {
    if [ "$(cat "$T/sys/devices/usb1/1-1/authorized")" = 0 ]; then echo unplug >> "$T/resets"; fi
}
MOCK
export BASH_ENV="$T/profile" CASE=empty
guard="$T/archr-wifi-usb-guard"
ctl="$T/wifictl"
failed=0
arm() {
    : > "$T/timer"
    "$ctl" enable
    grep -qx -- '--on-active=90s' "$T/timer" || { echo "FAIL - no 90 s timer"; exit 1; }
    mapfile -t args < <(sed -n '\|/archr-wifi-usb-guard$|,$p' "$T/timer")
    [ "${args[0]}" = "$guard" ] || exit 1
}
check() {
    local label=$1 want=$2 got
    : > "$T/resets"
    "${args[@]}"
    got=$(paste -sd, "$T/resets")
    if [ "$got" = "$want" ] && { [ ! -e "$usb/authorized" ] || [ "$(cat "$usb/authorized")" = 1 ]; }; then
        echo "ok - $label"
    else
        echo "FAIL - $label ($got)"
        failed=1
    fi
}
mv "$T/iwd/LabSSID.psk" "$T/saved"
"$ctl" enable
[ ! -s "$T/timer" ] || { echo "FAIL - armed without a saved profile"; exit 1; }
mv "$T/saved" "$T/iwd/LabSSID.psk"
arm
for CASE in other appeared kernel_bss bus_error busy scanning joined joining no_station was_online \
            no_history voluntary address soft hard off ap suspend; do
    check "$CASE" ""
done
CASE=empty
touch "$T/run/usbgadget/wifi-held"; check wifi-held ""; rm "$T/run/usbgadget/wifi-held"
echo wifi=1 > "$T/run/archr-game-services"; check game ""; rm "$T/run/archr-game-services"
touch "$T/run/archr-sleep-governors"; check asleep ""; rm "$T/run/archr-sleep-governors"
mv "$T/iwd/LabSSID.psk" "$T/saved"; check forgot ""; mv "$T/saved" "$T/iwd/LabSSID.psk"
mkdir "$T/sys/class/net/wlan1"; check ambiguous ""; rmdir "$T/sys/class/net/wlan1"
echo 4 > "$T/sys/class/net/wlan0/ifindex"; check replaced ""; echo 3 > "$T/sys/class/net/wlan0/ifindex"
mv "$usb/authorized" "$T/auth"; check "no USB control" ""; mv "$T/auth" "$usb/authorized"
"$ctl" disconnect
check "user disconnected" ""
arm
"$ctl" disable
check disabled ""
arm
old=("${args[@]}")
arm
new=("${args[@]}")
args=("${old[@]}"); check "superseded enable" ""
args=("${new[@]}"); check "empty scan, idle station, one USB adapter" unplug,restart
check "timer replay cannot re-plug twice" ""
: > "$T/timer"
"$ctl" enable
[ ! -s "$T/timer" ] || { echo "FAIL - armed again this boot"; exit 1; }
exit "$failed"
