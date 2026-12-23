#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Exercise runemu's routing and the real wrapper with a stand-in binary.
set -eu
cd "$(dirname "$0")/../.."
runemu=archr/sources/scripts/runemu.sh
wrapper=multimedia/arch-player/scripts/start_archplayer.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
sed -n '/^# Native media systems/,/^esac/p' "$runemu" >"$tmp/route"
for PLATFORM in music mplayer; do
    EMULATOR=gmu CORE=mplayer
    . "$tmp/route"
    [[ $EMULATOR == archplayer && $CORE == archplayer ]]
    grep -q "add_emu_core $PLATFORM archplayer archplayer true" virtual/emulators/package.mk
done
PLATFORM=nes EMULATOR=retroarch CORE=fceumm
. "$tmp/route"
[[ $EMULATOR == retroarch && $CORE == fceumm ]]
grep -qw arch-player virtual/image/package.mk
! grep -qw gmu virtual/image/package.mk || exit 1
[[ ! -e 'multimedia/arch-player/scripts/Archer Player (teste).sh' ]]
[[ ! -e multimedia/mpv/scripts/start_mplayer.sh ]]
echo 'set_kill() { :; }; systemctl() { :; }' >"$tmp/profile"
printf '%s\n' '#!/bin/bash' 'printf "%s\n" "$@"' > "$tmp/app"
chmod +x "$tmp/app"
export ARCHR_PROFILE=$tmp/profile ARCHR_PLAYER_BIN=$tmp/app XDG_RUNTIME_DIR=$tmp
export ARCHR_RUN_REQUEST_LIB=multimedia/arch-player/scripts/run-request.sh
for file in "My music.flac" "My video.mp4"; do
    touch "$tmp/$file"
    diff -u <(printf '%s\n' --open "$tmp/$file") <(bash "$wrapper" "$tmp/$file")
done
[[ -z $(bash "$wrapper") ]]
echo 'ok native app, media systems, file handoff'
