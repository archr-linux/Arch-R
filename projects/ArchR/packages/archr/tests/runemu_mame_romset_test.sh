#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# A MAME core that refuses a set from another MAME version says so in a
# toast (which romset it takes and where to change the core), instead of a
# black screen with no word.
set -eu
script=$(dirname "$0")/../sources/scripts/runemu.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
get_setting() { echo "$lang"; }
archr-toast() { echo "$*" >>"$tmp/toast"; }
eval "$(sed -n '/^function mame_romset_.*() {/,/^}/p' "$script")"
type mame_romset_check >/dev/null
OUTPUT_LOG=$tmp/exec.log
printf 'an earlier game\n[libretro ERROR] [MAME 2003+] Required files are missing, the game cannot be run.\n' >"$OUTPUT_LOG"
RUN_OFFSET=$(stat -c %s "$OUTPUT_LOG")
EXPLAINED=""
lang=pt_BR CORE=mame2003_plus ROMNAME=/storage/roms/mame/shinobi.zip
mame_romset_check 1
test ! -s "$tmp/toast"
echo 'ok an earlier run in the log is not this one'
printf '[libretro ERROR] [MAME 2003+] Required files are missing, the game cannot be run.\n' >>"$OUTPUT_LOG"
mame_romset_check 0
mame_romset_check 1
test "$(wc -l <"$tmp/toast")" = 1
grep -q 'error errors shinobi' "$tmp/toast"
grep -q '0.78' "$tmp/toast"
grep -q 'FBNeo' "$tmp/toast"
test "$EXPLAINED" = 1
echo 'ok missing files: one toast (none for a clean exit), set version and other cores'
: >"$tmp/toast"
printf '[libretro ERROR] [MAME 2003+] Driver index counter: 5245. Game driver not found for smgp5!\n' >>"$OUTPUT_LOG"
CORE=mame2003_plus mame_romset_check 1
grep -q '0.78' "$tmp/toast"
echo 'ok a game the core does not know'
: >"$tmp/toast"
CORE=fbneo mame_romset_check 1
CORE=mame mame_romset_check 1
test ! -s "$tmp/toast"
echo 'ok only the versioned MAME cores'
for lang in pt_BR en es ru de zh_CN; do
    CORE=mame2010 mame_romset_check 1
    tail -1 "$tmp/toast" | grep -q '0.139'
done
test "$(sort -u "$tmp/toast" | wc -l)" = 6
echo 'ok six languages'
grep -q '^mame_romset_check "${ret_error}"' "$script"
echo 'ok runemu calls it after the run'
