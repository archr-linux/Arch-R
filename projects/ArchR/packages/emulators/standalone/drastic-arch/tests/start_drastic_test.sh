#!/usr/bin/bash
# SPDX-License-Identifier: GPL-2.0
# start_drastic.sh writes an option to drastic.cfg only when the launcher has
# it set: what the player saves in DraStic stays otherwise (#137).
#   bash projects/ArchR/packages/emulators/standalone/drastic-arch/tests/start_drastic_test.sh
set -eu
pkg=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "${tmp:?}"' EXIT
mkdir -p "$tmp/usr/config/drastic/config" "$tmp/storage/.config/gptokeyb" "$tmp/storage/roms" "$tmp/bin"
cp "$pkg/config/RK3326/drastic.cfg" "$tmp/usr/config/drastic/config/"
cp "$pkg/config/drastic.gptk" "$tmp/usr/config/drastic/"
printf '#!/bin/sh\n' > "$tmp/usr/config/drastic/drastic"; chmod +x "$tmp/usr/config/drastic/drastic"
echo 'get_controls() { :; }' > "$tmp/storage/.config/gptokeyb/control.ini"
for c in control-gen_init.sh gptokeyb; do printf '#!/bin/sh\n' > "$tmp/bin/$c"; chmod +x "$tmp/bin/$c"; done
cat > "$tmp/profile" <<P
. "$pkg/../../../archr/profile.d/001-functions"
J_CONF="$tmp/system.cfg"
set_kill() { :; }
GPTOKEYB="$tmp/bin/gptokeyb"
PATH="$tmp/bin:\$PATH"
P
sed -e "s#^\. /etc/profile#. $tmp/profile#" -e '/^\. \/etc\/os-release/d' -e '/^@HOTKEY@$/d' \
    -e '/^export LD_PRELOAD/d' -e '/^kill -9/d' \
    -e "s#/storage/#$tmp/storage/#g" -e "s#\"/storage#\"$tmp/storage#g" \
    -e "s#/usr/config/#$tmp/usr/config/#g" \
    "$pkg/scripts/start_drastic.sh" > "$tmp/start"
cfg="$tmp/storage/.config/drastic/config/drastic.cfg"
launch() { printf '%s\n' "$@" > "$tmp/system.cfg"; bash "$tmp/start" "$tmp/storage/roms/Game.nds" >/dev/null 2>&1 || :; }
key() { local got; got=$(sed -n "s/^$1 = //p" "$cfg"); [ "$got" = "$2" ] || { echo "FAIL: $3: $1 = $got, not $2" >&2; exit 1; }; }

launch
key threaded_3d 0 "a first start, as always"
key hires_3d 0 "a first start, as always"
sed -i -e 's/^threaded_3d = .*/threaded_3d = 1/' -e 's/^hires_3d = .*/hires_3d = 1/' \
  -e 's/^fix_main_2d_screen = .*/fix_main_2d_screen = 1/' "$cfg"
launch
for k in threaded_3d hires_3d fix_main_2d_screen; do key $k 1 "saved in DraStic"; done
launch nds.hires_3d=0 'nds["Game.nds"].threaded_3d=0'
key hires_3d 0 "off in the launcher"
key threaded_3d 0 "off for the game"
key fix_main_2d_screen 1 "left alone"
launch nds.hires_3d=1
key hires_3d 1 "on in the launcher"
echo "start_drastic: ok"
