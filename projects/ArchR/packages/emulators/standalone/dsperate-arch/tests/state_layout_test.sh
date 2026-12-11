#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)
#
# Device test for patches/002-state-layout-option.patch (DSperate issue
# #53): with [video] state_layout = false, loading a save state keeps the
# configured layout. Runs the real dsperate binary off screen on a tiny
# made-up ROM, in a scratch folder; nothing in /storage/.config is used.
#
# A state is made in the single layout, then the game starts from it with
# the config saying horizontal. The auto state's PNG on exit is laid out as
# the window was: 512x192 is horizontal (the config kept), 256x192 single
# (the state's).
#
# On the console (aarch64), from any folder:
#   bash state_layout_test.sh [/path/to/dsperate]

set -u
BIN=${1:-dsperate}
TMP=$(mktemp -d)
trap '[ -n "${KEEP:-}" ] || rm -rf "${TMP}"' EXIT
FAILED=0
fail() { echo "FAIL: $1"; FAILED=1; }
expect() { [ "$2" = "$3" ] && echo "ok: $1" || fail "$1: got '$3', expected '$2'"; }

# A cartridge whose two CPUs spin in place: header, both entry points a
# branch to itself, header CRC.
python3 -I - "${TMP}/Layout Test.nds" <<'EOF'
import struct, sys
def crc16(d):
    c = 0xFFFF
    for b in d:
        c ^= b
        for _ in range(8):
            c = (c >> 1) ^ 0xA001 if c & 1 else c >> 1
    return c
rom = bytearray(0x8000)
rom[0:12] = b"LAYOUTTEST\0\0"
rom[12:16] = b"ATSA"
rom[16:18] = b"01"
def w(o, v): rom[o:o + 4] = struct.pack("<I", v)
w(0x20, 0x4000); w(0x24, 0x02000000); w(0x28, 0x02000000); w(0x2C, 0x200)
w(0x30, 0x6000); w(0x34, 0x02380000); w(0x38, 0x02380000); w(0x3C, 0x200)
w(0x80, len(rom)); w(0x84, 0x4000)
loop = struct.pack("<I", 0xEAFFFFFE)
rom[0x4000:0x4004] = loop
rom[0x6000:0x6004] = loop
rom[0x15C:0x15E] = struct.pack("<H", 0xCF56)
rom[0x15E:0x160] = struct.pack("<H", crc16(rom[0:0x15E]))
open(sys.argv[1], "wb").write(rom)
EOF

# png_size FILE: "WxH" from the IHDR chunk.
png_size() {
  python3 -I -c 'import struct,sys; d=open(sys.argv[1],"rb").read(24); print("%dx%d" % struct.unpack(">II", d[16:24]))' "$1" 2>/dev/null
}

# run NAME LAYOUT FRAMES AUTOLOAD [STATE_LAYOUT]: one start of the game with
# that config; leaves the run's log in ${TMP}/NAME.log.
run() {
  local name=$1 layout=$2 frames=$3 autoload=$4 state_layout=${5:-}
  {
    echo "[video]"
    echo "layout = ${layout}"
    [ -n "${state_layout}" ] && echo "state_layout = ${state_layout}"
    echo "[emu]"
    echo "autosave = true"
    echo "autoload = ${autoload}"
    echo "autosave_png = true"
  } >"${TMP}/${name}.ini"
  mkdir -p "${TMP}/states"
  HOME="${TMP}/home" SDL_VIDEODRIVER=offscreen SDL_AUDIODRIVER=dummy \
    timeout 60 "${BIN}" --config "${TMP}/${name}.ini" --states "${TMP}/states" \
      --sink renderer --no-audio --no-mic --frames "${frames}" "${TMP}/Layout Test.nds" \
      >"${TMP}/${name}.log" 2>&1
}

PNG="${TMP}/states/ATSA.auto.png"
STATE="${TMP}/states/ATSA.auto.dss"

# with_single_state NAME STATE_LAYOUT: a fresh auto state made in single,
# then a start from it with the config on horizontal. The PNG size goes in
# ${SIZE}.
with_single_state() {
  rm -rf "${TMP}/states"
  run "${1}-make" single 60 false || { cat "${TMP}/${1}-make.log"; fail "$1: the state run failed"; }
  [ -s "${STATE}" ] || fail "$1: no auto state was made"
  expect "$1: the state's own picture is single" 256x192 "$(png_size "${PNG}")"
  rm -f "${PNG}"
  run "$1" horizontal 60 true "$2" || { cat "${TMP}/$1.log"; fail "$1: the resume run failed"; }
  grep -q "state: autoloaded" "${TMP}/$1.log" || fail "$1: the state was not loaded"
  SIZE=$(png_size "${PNG}")
}

# state_layout = false: the configured horizontal stays.
with_single_state off false
expect "state_layout = false keeps the config's layout" 512x192 "${SIZE}"
# state_layout = true: the state's single comes back, as upstream.
with_single_state on true
expect "state_layout = true takes the state's layout" 256x192 "${SIZE}"
# Not set: upstream's behaviour.
with_single_state unset ""
expect "no state_layout takes the state's layout" 256x192 "${SIZE}"
# The state is still written with its layout chunk: a later load with
# state_layout = true gets the layout it was saved in.
rm -rf "${TMP}/states"
run keep-make horizontal 60 false
run keep-false single 60 true false
rm -f "${PNG}"
run keep-true vertical 60 true true
expect "a state saved under state_layout = false still carries its layout" 256x192 "$(png_size "${PNG}")"

[ "${FAILED}" = 0 ] && echo "state_layout_test: all passed"
exit "${FAILED}"
