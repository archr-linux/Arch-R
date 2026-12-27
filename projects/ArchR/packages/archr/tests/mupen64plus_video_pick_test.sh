#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026 ArchR (https://github.com/archr-linux/Arch-R)
#
# Host test for start_mupen64plus.sh's video plugin pick: Conker's Bad Fur
# Day (cartridge id NFU*) aborts in GLideN64 ("pure virtual method called"
# 5-7 s in, three consoles), so it opens with glide64mk2 unless the player
# chose a plugin for that game. The id is read in all three byte orders.
#   bash projects/ArchR/packages/archr/tests/mupen64plus_video_pick_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT="${HERE}/../../emulators/standalone/mupen64plus-arch/mupen64plus-arch-core/scripts/start_mupen64plus.sh"
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
FAILED=0

# Only the two functions, not the launch around them.
sed -n '/^n64_cart_id()/,/^}/p;/^n64_pick_video()/,/^}/p' "${SCRIPT}" >"${TMP}/fns.sh"
. "${TMP}/fns.sh"

check() {
    if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; FAILED=1; fi
}

# A 64-byte header, big-endian (.z64): magic 80 37 12 40, id at 0x3B.
z64() {
    { printf '\x80\x37\x12\x40'; head -c 55 /dev/zero; printf '%s' "$1"; printf '\x00'; } >"$2"
}
# .v64 swaps each 16-bit pair, .n64 reverses each 32-bit word.
swap() { python3 -I -c '
import sys
d=open(sys.argv[1],"rb").read(); n=int(sys.argv[2])
open(sys.argv[3],"wb").write(b"".join(d[i:i+n][::-1] for i in range(0,len(d),n)))' "$1" "$2" "$3"; }

z64 NFUE "${TMP}/conker.z64"
swap "${TMP}/conker.z64" 2 "${TMP}/conker.v64"
swap "${TMP}/conker.z64" 4 "${TMP}/conker.n64"
z64 NSME "${TMP}/mario.z64"

check "id in .z64"  "$(n64_cart_id "${TMP}/conker.z64")" NFUE
check "id in .v64"  "$(n64_cart_id "${TMP}/conker.v64")" NFUE
check "id in .n64"  "$(n64_cart_id "${TMP}/conker.n64")" NFUE
check "no id in a file that is not a cartridge" "$(printf 'hello' >"${TMP}/x.z64"; n64_cart_id "${TMP}/x.z64")" ""

check "Conker, no choice for the game: glide64mk2" "$(n64_pick_video gliden64 "" "${TMP}/conker.z64")" gl64mk2
check "Conker in .n64 too"                         "$(n64_pick_video gliden64 "" "${TMP}/conker.n64")" gl64mk2
check "Conker, the player chose GLideN64 for it"   "$(n64_pick_video gliden64 gliden64 "${TMP}/conker.z64")" gliden64
check "Conker, the player chose rice for it"       "$(n64_pick_video rice rice "${TMP}/conker.z64")" rice
check "Conker, rice for every game: rice stays"    "$(n64_pick_video rice "" "${TMP}/conker.z64")" rice
check "Conker, ParaLLEl (Vulkan) for every game"   "$(n64_pick_video rmg_parallel "" "${TMP}/conker.z64")" rmg_parallel
check "another game keeps the system plugin"       "$(n64_pick_video gliden64 "" "${TMP}/mario.z64")" gliden64
check "missing file keeps the system plugin"       "$(n64_pick_video gliden64 "" "${TMP}/none.z64")" gliden64

exit ${FAILED}
