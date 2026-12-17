#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
set -eu
src=$(dirname "$0")/../sources/scripts/runemu.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
eval "$(sed -n '/^function gpsp_.*() {/,/^}/p' "$src")"
type gpsp_retry >/dev/null
type gpsp_reopen >/dev/null
EMULATOR=retroarch PLATFORM=gba CORE=gpsp NETPLAY_SESSION_MODE=""
LIBRETRO_DIR=$tmp
! gpsp_retry 139 2
touch "$tmp/mgba_libretro.so"
gpsp_retry 139 14
gpsp_retry 132 0
for code in 0 1 134 137 143;do if gpsp_retry "$code" 1;then exit 1;fi;done
if gpsp_retry 139 15;then exit 1;fi
for x in CORE=mgba PLATFORM=gb EMULATOR=standalone NETPLAY_SESSION_MODE=client;do
    if (export "$x"; gpsp_retry 139 1);then exit 1;fi
done
get_setting() { echo pt_BR; }
archr-toast() { echo "$*" >"$tmp/toast"; }
cat >"$tmp/runemu.sh" <<'SH'
#!/bin/sh
printf '%s\n' "$@"
SH
chmod +x "$tmp/runemu.sh"
ROMNAME="$tmp/Game series [v2] .gba"
CONTROLLERCONFIG="two pads"
GOVERNOR_OVERRIDE=performance CPU_MAX_OVERRIDE=1200000 MEASURE=1
(gpsp_reopen "$tmp/runemu.sh") >"$tmp/args"
grep -q 'gpSP.*mGBA' "$tmp/toast"
printf '%s\n' "$ROMNAME" -Pgba --emulator=retroarch --core=mgba "--controllers=two pads" --governor=performance --cpu-max=1200000 --measure |diff -u - "$tmp/args"
grep -q 'gpsp_retry "\$ret_error"' "$src"
echo 'ok gpSP early signals, other exits, core availability, startup arguments and one retry'
