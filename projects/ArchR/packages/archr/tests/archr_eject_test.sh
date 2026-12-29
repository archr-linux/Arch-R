#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2025-present ArchR (https://github.com/archr-linux/Arch-R)
#
# Host test for archr-eject: a fake /proc (processes with their folder,
# open files, maps and parents), a fake mount table and udevil, umount,
# systemctl, sync and automount that record their calls. A busy drive is
# never unmounted and nothing is ever killed.
#   bash projects/ArchR/packages/archr/tests/archr_eject_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
PKG=$(dirname "${HERE}")
SCRIPT="${PKG}/sources/scripts/archr-eject"
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
FAILED=0

export EJECT_PROC="${TMP}/proc" EJECT_STORAGE="${TMP}/storage" EJECT_MEDIA="${TMP}/media"
STORAGE="${EJECT_STORAGE}"
EXT="${STORAGE}/games-external"
USB="${EJECT_MEDIA}/KINGSTON"
SPACED="${EJECT_MEDIA}/MY DRIVE"

# Fake tools. ${TMP}/busy names a mount point that refuses to unmount;
# ${TMP}/automount-rc is automount eject's exit status.
BIN="${TMP}/bin"
mkdir -p "${BIN}"
tool() { printf '#!/bin/bash\nT=%s\n%s\n' "${TMP}" "$2" >"${BIN}/$1"; chmod +x "${BIN}/$1"; }
unmount='
dst=${!#}
[ "$(cat "$T/busy" 2>/dev/null)" = "$dst" ] && exit 32
esc=${dst// /\\040}
# The last mount at that folder only: a stacked one stays.
n=$(P=$esc awk "\$2 == ENVIRON[\"P\"] { n = NR } END { print n }" "$T/proc/mounts")
[ -n "$n" ] || exit 1
awk -v n="$n" "NR != n" "$T/proc/mounts" >"$T/m" && mv "$T/m" "$T/proc/mounts"'
tool udevil 'echo "udevil $*" >>"$T/calls"; [ -e "$T/no-udevil" ] && exit 1'"${unmount}"
# umount -N NS DIR: takes DIR out of that process's mountinfo (unless
# ${TMP}/ns-locked says the namespace keeps it).
tool umount 'echo "umount $*" >>"$T/calls"
if [ "$1" = -N ]; then
  [ -e "$T/ns-locked" ] && exit 32
  f="${2%/ns/mnt}/mountinfo"; P=$3 awk "\$5 != ENVIRON[\"P\"]" "$f" >"$T/m" && mv "$T/m" "$f"
  exit 0
fi'"${unmount}"
tool systemctl 'echo "systemctl $*" >>"$T/calls"'
tool sync 'echo sync >>"$T/calls"'
# automount eject takes the card out of the table when it succeeds
# (unless ${TMP}/automount-keeps says it left it there).
tool automount 'echo "automount $*" >>"$T/calls"; rc=$(cat "$T/automount-rc" 2>/dev/null || echo 0)
[ "$rc" = 0 ] && ! [ -e "$T/automount-keeps" ] && awk "\$2 != \"$T/storage/games-external\"" "$T/proc/mounts" >"$T/m" && mv "$T/m" "$T/proc/mounts"
exit "$rc"'
tool kill 'echo "kill $*" >>"$T/calls"'
export PATH="${BIN}:${PATH}"

# Both drives mounted, and processes that hold nothing.
setup() {
  rm -rf "${TMP:?}"/{proc,storage,media,calls,busy,automount-rc,automount-keeps,no-udevil,ns-locked}
  mkdir -p "${TMP}/proc" "${EXT}" "${USB}" "${SPACED}"
  {
    echo "/dev/mmcblk1p3 ${STORAGE} ext4 rw 0 0"
    echo "/dev/mmcblk0p1 ${EXT} exfat rw 0 0"
    echo "/dev/sda1 ${USB} vfat rw 0 0"
    echo "/dev/sdb1 ${SPACED// /\\040} exfat rw 0 0"
  } >"${TMP}/proc/mounts"
  proc 4000001 1 systemd /
  proc 4000002 4000001 archr-launcher "${STORAGE}"
}
# A process: pid, parent, name, folder, then open files.
proc() {
  local dir="${TMP}/proc/$1" f n=3
  mkdir -p "${dir}/fd"
  echo "$3" >"${dir}/comm"
  printf 'Name:\t%s\nPPid:\t%s\n' "$3" "$2" >"${dir}/status"
  printf '%s\0' "$3" >"${dir}/cmdline"
  ln -sfn "$4" "${dir}/cwd"
  ln -sfn / "${dir}/root"
  ln -sfn "/usr/bin/$3" "${dir}/exe"
  : >"${dir}/maps"
  shift 4
  for f in "$@"; do ln -sfn "${f}" "${dir}/fd/${n}"; n=$((n + 1)); done
}
run() { OUT=$(bash "${SCRIPT}" "$@" 2>"${TMP}/err"); RC=$?; }
check() {
  if eval "${2}"; then echo "ok   ${1}"; else echo "FAIL ${1}"; FAILED=1; fi
}
called() { grep -qxF -- "$1" "${TMP}/calls" 2>/dev/null; }
mounted() { local esc=${1// /\\040}; grep -qF " ${esc} " "${TMP}/proc/mounts"; }

bash -n "${SCRIPT}" && echo "ok   bash -n" || { echo "FAIL bash -n"; FAILED=1; }

# An idle pendrive: written out, unmounted by udevil, its unit stopped.
setup
run eject "${USB}"
check "pendrive idle: exit 0, nothing printed" '[ ${RC} = 0 ] && [ -z "${OUT}" ]'
check "pendrive idle: sync, then udevil umount" 'called sync && called "udevil umount ${USB}" && [ "$(head -1 "${TMP}/calls")" = sync ]'
check "pendrive idle: its udevil unit stops (Samba follows)" 'called "systemctl --no-block stop udevil-mount@/dev/sda1.service"'
check "pendrive idle: unmounted, the card untouched" '! mounted "${USB}" && mounted "${EXT}" && ! called "automount eject"'
setup
run eject "${USB}/"
check "a trailing slash is the same drive" '[ ${RC} = 0 ] && ! mounted "${USB}"'

# A label with a space (\040 in the mount table).
setup
run eject "${SPACED}"
check "label with a space: found and unmounted" '[ ${RC} = 0 ] && ! mounted "${SPACED}" && called "systemctl --no-block stop udevil-mount@/dev/sdb1.service"'

# udevil missing or refusing: plain umount.
setup
touch "${TMP}/no-udevil"
run eject "${USB}"
check "udevil refuses: umount does it" '[ ${RC} = 0 ] && called "umount ${USB}" && ! mounted "${USB}"'

# Archer Player playing a song from it.
setup
proc 4000010 4000002 archr-playerd / "${USB}/music/song.mp3"
run eject "${USB}"
check "player: exit 1, says player" '[ ${RC} = 1 ] && [ "${OUT}" = player ]'
check "player: nothing synced, unmounted or killed" '! [ -e "${TMP}/calls" ] && mounted "${USB}"'
run holders "${USB}"
check "holders: player, exit 0" '[ ${RC} = 0 ] && [ "${OUT}" = player ]'

# The PC's access: Samba with a folder open, the web share with a file.
setup
proc 4000020 4000001 smbd "${USB}/fotos"
run eject "${USB}"
check "Samba folder open: share" '[ ${RC} = 1 ] && [ "${OUT}" = share ]'
setup
proc 4000021 4000001 simple-http-ser / "${USB}/a.zip"
run eject "${USB}"
check "web share: share" '[ ${RC} = 1 ] && [ "${OUT}" = share ]'

# A game: a standalone emulator started by runemu.sh, a library mapped.
setup
proc 4000030 4000002 runemu.sh /
proc 4000031 4000030 PPSSPPSDL /
echo "7f00000000-7f00001000 r-xp 00000000 08:01 12 ${EXT}/ports/x/libgame.so" >"${TMP}/proc/4000031/maps"
run eject "${EXT}"
check "game (runemu.sh parent, mapped library): game" '[ ${RC} = 1 ] && [ "${OUT}" = game ]'
check "game: automount not asked" '! called "automount eject"'
setup
proc 4000032 4000002 bash / "${EXT}/snes/A.srm"
printf 'bash\0/usr/bin/runemu.sh\0' >"${TMP}/proc/4000032/cmdline"
run eject "${EXT}"
check "game (runemu in the command line): game" '[ ${RC} = 1 ] && [ "${OUT}" = game ]'

# Someone unknown, and several at once: each kind once, in order.
setup
proc 4000040 4000001 vim "${USB}"
run eject "${USB}"
check "unknown: other" '[ ${RC} = 1 ] && [ "${OUT}" = other ]'
proc 4000041 4000001 smbd / "${USB}/b"
proc 4000042 4000001 smbd / "${USB}/c"
proc 4000043 4000002 retroarch / "${USB}/rom.sfc"
proc 4000044 4000002 archr-player / "${USB}/v.mp4"
run eject "${USB}"
check "several: player game share other, once each" '[ ${RC} = 1 ] && [ "${OUT}" = "$(printf "player\ngame\nshare\nother")" ]'
# A neighbour path is not the drive.
setup
mkdir -p "${USB}2"
proc 4000050 4000001 vim "${USB}2"
run eject "${USB}"
check "a sibling folder (KINGSTON2) holds nothing" '[ ${RC} = 0 ]'

# Busy only at umount time (no process seen): other.
setup
echo "${USB}" >"${TMP}/busy"
run eject "${USB}"
check "umount refused: exit 1, other, still mounted, unit kept" '[ ${RC} = 1 ] && [ "${OUT}" = other ] && mounted "${USB}" && ! called "systemctl --no-block stop udevil-mount@/dev/sda1.service"'

# 0.21.25: "You can remove it" with the FAT still mounted. The same
# filesystem twice at the folder, or also at another: every mount goes.
setup
echo "/dev/sda1 ${USB} vfat rw 0 0" >>"${TMP}/proc/mounts"
run eject "${USB}"
check "stacked twice at the folder: both unmounted, exit 0" '[ ${RC} = 0 ] && ! mounted "${USB}" && [ "$(grep -c "^udevil umount ${USB}$" "${TMP}/calls")" = 2 ]'
setup
mkdir -p "${USB}-1"
echo "/dev/sda1 ${USB}-1 vfat rw 0 0" >>"${TMP}/proc/mounts"
run eject "${USB}"
check "also at another folder: that one goes too" '[ ${RC} = 0 ] && ! mounted "${USB}" && ! mounted "${USB}-1" && called "udevil umount ${USB}-1"'
check "also at another folder: the unit stops after both" '[ "$(tail -1 "${TMP}/calls")" = "systemctl --no-block stop udevil-mount@/dev/sda1.service" ]'
setup
mkdir -p "${USB}-1"
echo "/dev/sda1 ${USB}-1 vfat rw 0 0" >>"${TMP}/proc/mounts"
echo "${USB}-1" >"${TMP}/busy"
run eject "${USB}"
check "the other folder refuses: exit 1, never said done" '[ ${RC} = 1 ] && [ "${OUT}" = other ] && mounted "${USB}-1" && ! called "systemctl --no-block stop udevil-mount@/dev/sda1.service"'
# Another mount namespace (a sandbox) kept its own copy: unmounted there,
# or the drive is still in use.
setup
proc 4000060 4000001 sandboxed /
printf '%s\n' "21 1 8:1 / ${USB} rw,nosuid - vfat /dev/sda1 rw" "22 1 179:3 / ${STORAGE} rw - ext4 /dev/mmcblk1p3 rw" >"${TMP}/proc/4000060/mountinfo"
run eject "${USB}"
check "a namespace's copy: unmounted there, exit 0" '[ ${RC} = 0 ] && called "umount -N ${TMP}/proc/4000060/ns/mnt ${USB}" && ! grep -q sda1 "${TMP}/proc/4000060/mountinfo"'
setup
proc 4000061 4000001 sandboxed /
printf '%s\n' "21 1 8:1 / /media/x rw shared:3 master:1 - vfat /dev/sda1 rw" >"${TMP}/proc/4000061/mountinfo"
touch "${TMP}/ns-locked"
run eject "${USB}"
check "a namespace keeps its copy: exit 1, not done" '[ ${RC} = 1 ] && [ "${OUT}" = other ] && ! called "systemctl --no-block stop udevil-mount@/dev/sda1.service"'

# The second card goes through automount.
setup
run eject "${EXT}"
check "second card idle: sync, automount eject, exit 0" '[ ${RC} = 0 ] && called sync && called "automount eject" && ! called "udevil umount ${EXT}"'
setup
echo 1 >"${TMP}/automount-rc"
run eject "${EXT}"
check "second card, automount says busy: exit 1, other" '[ ${RC} = 1 ] && [ "${OUT}" = other ]'
# Unified storage's mergerfs has the card's ROM folder open: not a user,
# automount eject takes the union down.
setup
proc 4000300 1 mergerfs / "${EXT}/roms"
run eject "${EXT}"
check "second card under mergerfs only: automount eject runs" '[ ${RC} = 0 ] && called "automount eject"'
setup
touch "${TMP}/automount-keeps"
run eject "${EXT}"
check "second card, automount says done but the card is still there: exit 1" '[ ${RC} = 1 ] && [ "${OUT}" = other ]'
setup
echo 2 >"${TMP}/automount-rc"
run eject "${EXT}"
check "second card, automount says none: exit 2" '[ ${RC} = 2 ]'

# Nothing removable there.
setup
awk -v p="${USB}" '$2 != p' "${TMP}/proc/mounts" >"${TMP}/m" && mv "${TMP}/m" "${TMP}/proc/mounts"
run eject "${USB}"
check "pendrive not mounted: exit 2" '[ ${RC} = 2 ] && ! [ -e "${TMP}/calls" ]'
for path in "${STORAGE}/roms" "${STORAGE}" "${EJECT_MEDIA}" "${USB}/music" "${EJECT_MEDIA}/.." /; do
  run eject "${path}"
  check "not a removable drive (${path#${TMP}}): exit 2" '[ ${RC} = 2 ] && ! [ -e "${TMP}/calls" ]'
done

# Bad arguments.
for args in "" "eject" "unmount ${USB}" "eject ${USB} extra"; do
  # shellcheck disable=SC2086
  run ${args}
  check "bad arguments (${args#* }): exit 3" '[ ${RC} = 3 ]'
done

check "nothing was ever killed" '! grep -q "^kill" "${TMP}/calls" 2>/dev/null'
exit ${FAILED}
