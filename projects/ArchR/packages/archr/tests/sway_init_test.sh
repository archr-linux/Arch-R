#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Run 080 and 111 in sequence against a temporary DRM tree.
set -eu
packages=$(cd "$(dirname "$0")/../.." && pwd)
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
export root
drm=$root/sys/class/drm
config=$root/storage/.config/sway/config
profile=$root/storage/.config/profile.d
mkdir -p "$profile" "$root"/{bin,usr/share/sway,etc/systemd/system,sys/class/graphics/fbcon}
echo kiosk >"$root/usr/share/sway/config.kiosk"
echo desktop >"$root/usr/share/sway/config.desktop"
cat >"$root/etc/profile" <<'EOF'
. "$root/storage/.config/profile.d/080-dual_screen_mode"
get_setting() {
    case "$1" in
        desktop.enabled) echo "$desktop" ;;
        system.display_mode) echo "$mode" ;;
    esac
}
set_setting() { echo "$*" >>"$root/actions"; }
fbwidth() { echo "${width:-640}"; }
fbheight() { echo "${height:-480}"; }
EOF
for script in "$packages/hardware/quirks/autostart/080-dual_screen_mode" \
              "$packages/wayland/compositor/sway/autostart/111-sway-init"; do
    sed -E "s@/(storage|sys|etc|usr/share)/@$root/\\1/@g" "$script" >"$root/${script##*/}"
done
cat >"$root/bin/stub" <<'EOF'
#!/bin/bash
cmd=${0##*/}
case "$cmd" in
    modetest) printf '%s\n' "$ports" ;;
    systemctl) echo "$*" >>"$root/actions" ;;
    *) echo "$cmd" >>"$root/extra"; exec "/usr/bin/$cmd" "$@" ;;
esac
EOF
chmod +x "$root/bin/stub"
for cmd in modetest systemctl cat wc ls grep head cut basename tr hexdump; do
    ln -s stub "$root/bin/$cmd"
done

display() {
    local card=$1 port
    shift
    rm -rf "$drm"
    mkdir -p "$drm/$card" "$drm/card9-HDMI-A-1"
    export ports='0 0 disconnected'
    for port in "$@"; do
        mkdir -p "$drm/$card/$card-$port"
        ln -s "$card/$card-$port" "$drm/$card-$port"
        echo connected >"$drm/$card-$port/status"
        ports+=$'\n1 2 connected'
    done
}
run() {
    : >"$root/extra"
    : >"$root/actions"
    echo "$1" >"$root/sys/class/graphics/fbcon/rotate"
    export QUIRK_DEVICE=${2-} mode=${3-} desktop=${4-0}
    PATH="$root/bin:$PATH" bash "$root/080-dual_screen_mode"
    PATH="$root/bin:$PATH" bash "$root/111-sway-init" >/dev/null
}
expect() { grep -Fq -- "$2" "$1" || { echo "Missing $2 in $1"; exit 1; }; }
no_extra() {
    if [[ -s $root/extra ]]; then
        echo "Unexpected commands ($1): $(<"$root/extra")"
        exit 1
    fi
}
display card1 DSI-1
mkdir "$drm/card1/card1-HDMI-A-1"
echo disconnected >"$drm/card1/card1-HDMI-A-1/status"
run 1 '' 59.94Hz
expect "$profile/095-sway" 'WLR_DRM_DEVICES=/dev/dri/card1'
expect "$profile/095-sway" 'WLR_CON=DSI-1'
expect "$profile/080-dual_screen_mode" 'DEVICE_HAS_DUAL_SCREEN=false'
expect "$config" 'output DSI-1 transform 90'
expect "$config" 'output DSI-1 mode 480x640@59.94Hz'
[[ ! -s $root/actions ]]
no_extra DSI

# RK3562. fbwidth/fbheight return logical dimensions after fbcon rotation.
export width=1280 height=720
display card0 DSI-1
run 1 'AISLPC RG52 MINI' 60Hz
expect "$config" 'output DSI-1 transform 90'
expect "$config" 'output DSI-1 mode 720x1280@60Hz'
no_extra RG52
export width=1024 height=768
display card0 DSI-1
run 0 'AISLPC RG43V PRO' 60Hz
expect "$config" 'output DSI-1 transform 0'
expect "$config" 'output DSI-1 mode 1024x768@60Hz'
# RK628 shares the video port with DSI. Release it before enabling HDMI.
display card0 HDMI-A-1 DSI-1
run 0 'AISLPC RG43V PRO'
expect "$profile/080-dual_screen_mode" 'DEVICE_HAS_DUAL_SCREEN=true'
expect "$profile/095-sway" 'WLR_CON=HDMI-A-1'
[[ $(sed -n '2,3p' "$config") == $'output DSI-1 disable\noutput HDMI-A-1 transform 0' ]]
expect "$config" 'move window to output DSI-1'
no_extra RK628
unset width height

display card0 HDMI-A-1 DSI-1
run 3 'AYANEO Pocket S 2K'
expect "$config" 'output DSI-1 disable'
expect "$config" 'output HDMI-A-1 transform 0'
expect "$config" 'move window to output DSI-1'
[[ $(tail -1 "$profile/095-sway") == WLR_CON=DSI-1 ]]
display card0 DSI-1 DP-1
touch "$drm/card0-DP-1/edid"
run 2 'AYN Thor'
expect "$config" 'output DSI-1 transform 180'
expect "$config" 'focus output DSI-1'
expect "$config" 'move window to output DP-1'
no_extra 'empty EDID'
printf '\0Lontium\n' >"$drm/card0-DP-1/edid"
run 0
expect "$config" 'output DP-1 transform 270'
expect "$config" 'move window to output DSI-1'
display card0 DSI-2 DSI-1
run 3 'AYANEO Pocket DS' '' 1
expect "$config" 'desktop'
expect "$config" 'output DSI-2 transform 270'
expect "$config" 'move window to output DSI-2'
[[ $(<"$root/actions") == $'mask archr-launcher-session.service\ndesktop.enabled 0' ]]
ln -s /dev/null "$root/etc/systemd/system/archr-launcher-session.service"
run 0 'Anbernic RG DS'
expect "$config" 'focus output DSI-2, output DSI-1 power off'
expect "$root/actions" 'unmask archr-launcher-session.service'
display card0 DSI-1 DSI-2 HDMI-A-1
run 0
expect "$profile/080-dual_screen_mode" 'DEVICE_HAS_DUAL_SCREEN=false'
display card0
mkdir "$drm/card0-DP-1"
run 0
expect "$profile/080-dual_screen_mode" 'DEVICE_HAS_DUAL_SCREEN=false'
expect "$profile/095-sway" 'WLR_DRM_DEVICES=/dev/dri/card0'
echo 'PASS dual screen detection and Sway initialization'
