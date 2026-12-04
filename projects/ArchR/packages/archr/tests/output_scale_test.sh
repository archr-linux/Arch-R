#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)
# Host test for archr-output-scale (Settings › Games › Output resolution):
#   bash projects/ArchR/packages/archr/tests/output_scale_test.sh

# shellcheck disable=SC2016 # the stub's arguments expand when it runs
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT="$(dirname "${HERE}")/sources/scripts/archr-output-scale"
FUNCTIONS="$(dirname "${HERE}")/profile.d/001-functions"
FAILED=0
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT

check() {
  if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; FAILED=1; fi
}

mkdir -p "${TMP}/bin" "${TMP}/run" "${TMP}/drm/card0-DSI-1"
cat >"${TMP}/profile" <<PROFILE
. "${FUNCTIONS}"
J_CONF="${TMP}/system.cfg"
XDG_RUNTIME_DIR="${TMP}/run"
PROFILE
: >"${TMP}/system.cfg"
printf '#!/bin/sh\necho "$*" >>"%s/sway.log"\n[ "$1" = -t ] && echo "[{\\"name\\": \\"DSI-1\\", \\"active\\": true}]"\nexit 0\n' "${TMP}" >"${TMP}/bin/swaymsg"
chmod +x "${TMP}/bin/swaymsg"
python3 -I -c 'import socket,sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "${TMP}/run/sway-ipc.0.1.sock"
echo connected >"${TMP}/drm/card0-DSI-1/status"

run() {
  env -u SWAYSOCK OUTPUT_SCALE_PROFILE="${TMP}/profile" OUTPUT_SCALE_STATE="${TMP}/state" \
    OUTPUT_SCALE_DRM="${TMP}/drm" SWAYMSG="${TMP}/bin/swaymsg" bash "${SCRIPT}" "$@"
}
log() { cat "${TMP}/sway.log" 2>/dev/null; : >"${TMP}/sway.log"; }

# A 640x480 or 720x720 panel offers nothing.
echo 640x480 >"${TMP}/drm/card0-DSI-1/modes"
run systems >"${TMP}/out"; rc=$?
check "small screen: systems fails" "${rc}:$(cat "${TMP}/out")" "1:"
echo 720x720 >"${TMP}/drm/card0-DSI-1/modes"
run systems >"${TMP}/out"; rc=$?
check "720x720: systems fails" "${rc}:$(cat "${TMP}/out")" "1:"
run apply psp "God of War.iso" >/dev/null
check "small screen: apply leaves the scale" "$(log)" ""

# The RG43V Pro's panel (768x1024, rotated) offers it; the PSP defaults to half.
echo 768x1024 >"${TMP}/drm/card0-DSI-1/modes"
check "big screen: systems lists the half defaults" "$(run systems | tr '\n' ' ')" "psp pspminis "
run apply psp "God of War.iso" >/dev/null
check "psp by default: scale 2 on the panel" "$(log | tail -n1)" "output DSI-1 scale 2"
check "the state names the output" "$(cat "${TMP}/state")" "DSI-1"
run restore
check "restore: scale 1" "$(log)" "output DSI-1 scale 1"
check "restore clears the state" "$([ -e "${TMP}/state" ] && echo kept || echo gone)" "gone"
run restore
check "restore with nothing applied does nothing" "$(log)" ""

run apply snes "Mario.sfc" >/dev/null
check "snes by default: full" "$(log)" ""

echo 'snes.output_scale=half' >>"${TMP}/system.cfg"
run apply snes "Mario.sfc" >/dev/null
check "snes set to half" "$(log | tail -n1)" "output DSI-1 scale 2"
run restore >/dev/null; log >/dev/null

echo 'psp["Tekken 6.iso"].output_scale=full' >>"${TMP}/system.cfg"
run apply psp "Tekken 6.iso" >/dev/null
check "a game set to full over the psp default" "$(log)" ""
run apply psp "God of War.iso" >/dev/null
check "other psp games keep half" "$(log | tail -n1)" "output DSI-1 scale 2"
run restore >/dev/null; log >/dev/null

# Without the sway socket nothing is changed or recorded.
rm -f "${TMP}/run/sway-ipc.0.1.sock"
run apply psp "God of War.iso" >/dev/null
check "no sway: nothing" "$(log):$([ -e "${TMP}/state" ] && echo kept || echo none)" ":none"

exit "${FAILED}"
