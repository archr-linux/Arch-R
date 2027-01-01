#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2025-present ArchR (https://github.com/archr-linux/Arch-R)
#
# Host test for automount with a second card: fake /proc, devices and
# mount/umount/blkid/fsck/mergerfs that record calls and copy a card's files
# in. The fake union never touches files, so the file lists prove that the
# script itself never moves, copies or deletes a ROM.
#   bash projects/ArchR/packages/archr/tests/automount_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
PKG=$(dirname "${HERE}")
SCRIPT="${PKG}/sources/scripts/automount"
FUNCTIONS="${PKG}/profile.d/001-functions"
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
FAILED=0

export AUTOMOUNT_PROFILE="${TMP}/profile" AUTOMOUNT_STORAGE="${TMP}/storage" \
  AUTOMOUNT_PROC="${TMP}/proc" AUTOMOUNT_SYS="${TMP}/sys" AUTOMOUNT_RUN="${TMP}/run"
cat >"${AUTOMOUNT_PROFILE}" <<EOF
. "${FUNCTIONS}"
J_CONF="${TMP}/system.cfg"
J_CONF_LOCK="${TMP}/system.cfg.lock"
set_setting() { rewrite_config config_with "\${1}" "\${2}"; }
log() { echo "\$*" >>"${TMP}/log"; }
# The functions put /usr/bin first: the fake tools must stay ahead of it.
PATH="${TMP}/bin:\${PATH}"
EOF

# Fake tools. A device is ${TMP}/dev/<name>, with <name>.type (blkid) and
# <name>.card/ (its files, copied in on mount). ${TMP}/busy names a mount
# point that refuses umount; <name>.failonce fails the first mount.
BIN="${TMP}/bin"
mkdir -p "${BIN}"
tool() { printf '#!/bin/bash\nT=%s\n%s\n' "${TMP}" "$2" >"${BIN}/$1"; chmod +x "${BIN}/$1"; }
tool blkid '
if [ "$1" = -o ]; then cat "$5.type"; exit; fi
for t in "$T"/dev/*.type; do d=${t%.type}; echo "$d: TYPE=\"$(cat "$t")\""; done'
tool mount '
echo "mount $*" >>"$T/calls"
for a in "$@"; do case $a in -*) ;; *) src=$dst; dst=$a ;; esac; done
case " $* " in
  *" --make-private "*) ;;
  *" --bind "*) echo "$src $dst none rw 0 0" >>"$T/proc/mounts" ;;
  *" -t overlay "*) echo "overlay $dst overlay rw 0 0" >>"$T/proc/mounts" ;;
  *) [ -e "$src.failonce" ] && { rm "$src.failonce"; exit 32; }
     type=$(cat "$src.type"); echo "$src $dst $type rw 0 0" >>"$T/proc/mounts"
     cp -r "$src.card/." "$dst/" ;;
esac'
# As the kernel: the top mount at a path goes; one with mounts on top of it
# (inside it, mounted later) is busy, unless lazy (-l), which takes them too.
tool umount '
echo "umount $*" >>"$T/calls"
dst=${!#}
lazy=; case " $* " in *" -l "*) lazy=1 ;; esac
[ "$(cat "$T/busy" 2>/dev/null)" = "$dst" ] && exit 32
: >"$T/m"
awk -v p="$dst" -v lazy="$lazy" -v out="$T/m" "
  { l[NR] = \$0; m[NR] = \$2; if (\$2 == p) last = NR }
  END {
    if (!last) exit 1
    for (i = last + 1; i <= NR; i++) if (index(m[i], p \"/\") == 1) { if (!lazy) exit 32; gone[i] = 1 }
    gone[last] = 1
    for (i = 1; i <= NR; i++) if (!gone[i]) print l[i] > out
  }" "$T/proc/mounts" || exit $?
mv "$T/m" "$T/proc/mounts"
case $dst in */games-external) find "$dst" -mindepth 1 -delete ;; esac'
tool mergerfs '
echo "mergerfs $*" >>"$T/calls"
[ -e "$T/mergerfs-fails" ] && exit 1
echo "archr-roms ${!#} fuse.mergerfs rw 0 0" >>"$T/proc/mounts"'
tool fsck 'echo "fsck $*" >>"$T/calls"; [ -e "$T/slow" ] && sleep 5; exit "$(cat "$T/fsck-rc" 2>/dev/null || echo 0)"'

tool systemd-run 'echo "systemd-run $*" >>"$T/calls"; while [ "${1#-}" != "$1" ]; do shift; done; exec "$@"'
for t in lsmod modprobe sync systemd-tmpfiles; do tool "$t" ':'; done
export PATH="${BIN}:${PATH}"

STORAGE="${AUTOMOUNT_STORAGE}"
EXT="${STORAGE}/games-external"
LINK="${AUTOMOUNT_RUN}/roms2"
# The launcher's themes, shown as roms/themes.
THEMES="${STORAGE}/.config/archr-launcher/themes"
THEMES_AT="${STORAGE}/roms/themes"
SD1="${TMP}/dev/mmcblk1p3"
SD2="${TMP}/dev/mmcblk0p1"

# A fresh device: SD1 (system) mounted, its ROMs in place, and the card
# described by: type, size in KiB, and files relative to the card root.
setup() {
  rm -rf "${TMP:?}"/{storage,proc,run,dev,calls,log,busy,system.cfg,fsck-rc,mergerfs-fails}
  mkdir -p "${STORAGE}/roms/snes" "${EXT}" "${TMP}/proc" "${TMP}/dev" "${TMP}/sys"
  touch "${STORAGE}/roms/snes/Internal.sfc"
  printf 'system.merged.storage=%s\n' "${MERGED:-0}" >"${TMP}/system.cfg"
  for p in 1 2 3; do echo ext4 >"${TMP}/dev/mmcblk1p${p}.type"; touch "${TMP}/dev/mmcblk1p${p}"; done
  echo vfat >"${TMP}/dev/mmcblk1p1.type"
  printf '%s %s ext4 rw 0 0\n' "${TMP}/dev/mmcblk1p2" / "${SD1}" "${STORAGE}" >"${TMP}/proc/mounts"
  printf '%s %s vfat ro 0 0\n' "${TMP}/dev/mmcblk1p1" /flash >>"${TMP}/proc/mounts"
  printf 'major minor  #blocks  name\n\n 179 0 31166976 mmcblk1\n 179 3 26169856 mmcblk1p3\n' >"${TMP}/proc/partitions"
  if [ $# -gt 0 ]; then
    echo "$1" >"${SD2}.type"
    touch "${SD2}"
    printf ' 179 8 %s mmcblk0\n 179 9 %s mmcblk0p1\n' "$2" "$2" >>"${TMP}/proc/partitions"
    shift 2
    mkdir -p "${SD2}.card"
    for f in "$@"; do mkdir -p "$(dirname "${SD2}.card/$f")"; touch "${SD2}.card/$f"; done
  fi
}
run() { bash "${SCRIPT}" "$@"; }
check() {
  if eval "${2}"; then echo "ok   ${1}"; else echo "FAIL ${1}"; FAILED=1; fi
}
mounted() { grep -q " $1 " "${TMP}/proc/mounts"; }
called() { grep -q -- "$1" "${TMP}/calls" 2>/dev/null; }
fstype() { awk -v p="$1" '$2 == p {t = $3} END {print t}' "${TMP}/proc/mounts"; }
setting() { grep -x "system.merged.storage=$1" "${TMP}/system.cfg" >/dev/null; }
# Every file on both cards with its size: what must never change.
files() { (cd "${TMP}" && find storage/roms "${SD2#${TMP}/}.card" "${EXT#${TMP}/}" -type f ! -name .tmp-archr -printf '%p %s\n' | sort); }
call_line() { grep -n -- "$1" "${TMP}/calls" | head -1 | cut -d: -f1; }
# Calls other than the themes bind.
not_themes() { grep -vF -- "mount --bind ${THEMES} ${THEMES_AT}" "${TMP}/calls" 2>/dev/null; }
binds() { not_themes | grep -- "--bind"; }
# Themes binds in the table; whether the last one is above what /storage/roms shows.
themes_binds() { grep -c "^${THEMES} ${THEMES_AT} " "${TMP}/proc/mounts"; }
themes_shown() {
  awk -v r="${STORAGE}/roms" -v t="${THEMES_AT}" -v s="${THEMES}" \
    '$2 == r { u = NR } $2 == t { b = NR; src = $1 } END { exit !(b > u && src == s) }' "${TMP}/proc/mounts"
}

bash -n "${SCRIPT}" && echo "ok   bash -n" || { echo "FAIL bash -n"; FAILED=1; }

# Only the system card.
setup
run
check "no second card: nothing mounted but the themes" '! not_themes && ! [ -e "${LINK}" ]'
check "no second card: /storage/roms untouched" '! mounted "${STORAGE}/roms" && [ -f "${STORAGE}/roms/snes/Internal.sfc" ]'
check "no second card: no roms/ made in games-external" '! [ -e "${EXT}/roms" ]'

# A game folder that cannot be made (systemd-tmpfiles exits 73, as on a
# Soysauce whose card had a file where a folder goes) is logged; the
# service still succeeds and the list is not walked again every boot.
setup
export AUTOMOUNT_DIRS_CONF="${TMP}/system-dirs.conf"
echo 'd /storage/roms/snes 0755 root root - -' >"${AUTOMOUNT_DIRS_CONF}"
tool systemd-tmpfiles 'echo "tmpfiles $*" >>"$T/calls"; exit 73'
run
rc=$?
check "game folders failing: automount still exits 0" '[ "${rc}" = 0 ]'
check "game folders failing: the failure is logged" 'grep -q "Some game folders could not be created" "${TMP}/log"'
run
check "game folders failing: not retried on the next boot" '[ "$(grep -c "^tmpfiles" "${TMP}/calls")" = 1 ]'
tool systemd-tmpfiles ':'
unset AUTOMOUNT_DIRS_CONF

# dArkOS layout: exFAT, systems at the card root.
setup exfat 62000000 "snes/Mario (Ü).sfc" "gb/Tetris.gb"
run
check "exfat: mounted on games-external only" 'mounted "${EXT}" && ! mounted "${STORAGE}/roms"'
check "exfat: uid/gid and utf8 options" 'called "mount -t exfat -o noatime,uid=0,gid=0,fmask=0022,dmask=0022,iocharset=utf8 ${SD2} ${EXT}"'
check "exfat: never bound over /storage/roms" '! binds'
check "exfat: ROMs at the card root are published" '[ "$(readlink "${LINK}")" = "${EXT}" ]'
check "exfat: no empty roms/ created on the card" '! [ -e "${EXT}/roms" ]'
check "exfat: SD1 still visible" '[ -f "${STORAGE}/roms/snes/Internal.sfc" ]'

# Systems at the root next to a roms/ another system left (Telegram
# 25/12, 120 GB exFAT): the root holds the games, so the root is listed.
setup exfat 120000000 "snes/Mario.sfc" "gb/Tetris.gb" "roms/readme.txt"
run
check "root systems beside a stray roms/: the root is published" '[ "$(readlink "${LINK}")" = "${EXT}" ]'
# Both hold systems: roms/ with more of them wins.
setup exfat 62000000 "snes/A.sfc" "roms/snes/B.sfc" "roms/gb/C.gb"
mkdir -p "${STORAGE}/roms/gb"
run
check "systems in both: the folder with more wins (roms/)" '[ "$(readlink "${LINK}")" = "${EXT}/roms" ]'

# A card with roms/, FAT32, 4 GiB (under the old 8 GiB floor).
setup vfat 3900000 "roms/snes/Zelda.sfc"
run
check "vfat 4 GiB: mounted with utf8" 'called "mount -t vfat -o noatime,uid=0,gid=0,fmask=0022,dmask=0022,utf8 ${SD2} ${EXT}"'
check "vfat: roms/ is published" '[ "$(readlink "${LINK}")" = "${EXT}/roms" ]'

# Restarted (another add event) while the card is mounted: nothing moves.
: >"${TMP}/calls"
run
check "restart: no remount, /storage/roms not unmounted" '! [ -s "${TMP}/calls" ] && [ "$(readlink "${LINK}")" = "${EXT}/roms" ]'

# Pulled out: only the second card's own device acts, lazily.
run remove "${TMP}/dev/mmcblk1p3"
check "remove: another device is ignored" 'mounted "${EXT}"'
run remove "${SD2}"
check "remove: lazy umount and link gone" 'called "umount -l ${EXT}" && ! mounted "${EXT}" && ! [ -e "${LINK}" ]'
check "remove: /storage/roms never unmounted" '! called "umount -l ${STORAGE}/roms"'

# A tiny partition is not a games card.
setup vfat 32768 "snes/A.sfc"
run
check "32 MiB partition ignored" '! mounted "${EXT}" && ! [ -e "${LINK}" ]'

# Unknown filesystem: left alone, boot goes on.
setup swap 8000000
run
check "swap partition ignored" '! mounted "${EXT}"'

# A card that fails to mount is checked read-only and mounted anyway.
setup exfat 62000000 "snes/A.sfc"
touch "${SD2}.failonce"
run
check "clean check: fsck -n, mounted, no warning" 'called "fsck -n ${SD2}" && mounted "${EXT}" && ! [ -e "${LINK}.errors" ]'
check "never repairs" '! grep -qE "fsck.* -[a-zA-Z]*[ya]" "${TMP}/calls"'
setup exfat 62000000 "snes/A.sfc"
touch "${SD2}.failonce"
echo 4 >"${TMP}/fsck-rc"
run
check "errors found: mounted anyway, warning published" 'mounted "${EXT}" && [ -L "${LINK}" ] && [ -e "${LINK}.errors" ]'
run remove "${SD2}"
check "remove clears the warning" '! [ -e "${LINK}.errors" ]'
setup exfat 62000000 "snes/A.sfc"
touch "${SD2}.failonce" "${TMP}/slow"
START=${SECONDS}
AUTOMOUNT_FSCK_TIMEOUT=1 run
check "a hung check is cut at its limit, mounted, warning published" '[ $((SECONDS - START)) -lt 4 ] && mounted "${EXT}" && [ -e "${LINK}.errors" ]'
rm -f "${TMP}/slow"

# Eject: none, busy (link restored), done.
setup
run eject
RC=$?
check "eject without a card: 2" '[ ${RC} -eq 2 ]'
setup exfat 62000000 "snes/A.sfc"
run
echo "${EXT}" >"${TMP}/busy"
run eject
RC=$?
check "eject busy: 1, card and link stay" '[ ${RC} -eq 1 ] && mounted "${EXT}" && [ -L "${LINK}" ]'
rm "${TMP}/busy"
run eject
RC=$?
check "eject: 0, card and link gone" '[ ${RC} -eq 0 ] && ! mounted "${EXT}" && ! [ -e "${LINK}" ]'

# Unified storage: mergerfs, any filesystem, off by default.
BRANCH="${AUTOMOUNT_RUN}/sd1-roms"
OPTS="category.create=epmfs,func.getattr=newest,minfreespace=1G,moveonenospc=true,cache.files=partial,dropcacheonclose=true,fsname=archr-roms"
MERGED=1 setup exfat 62000000 "snes/Mario.sfc" "gba/Zelda.gba"
touch "${STORAGE}/.ms_unsupported"
run
# Taken once the card is in (the fake mount copies its files in).
BEFORE=$(files)
check "unified exfat: one /storage/roms, SD1 branch first" 'called "mergerfs -o ${OPTS} ${BRANCH}:${EXT} ${STORAGE}/roms" && [ "$(fstype "${STORAGE}/roms")" = fuse.mergerfs ]'
check "unified: the daemon gets its own scope" 'called "systemd-run --scope --quiet --collect mergerfs"'
check "unified: SD1 bound privately as its branch" 'called "mount --bind ${STORAGE}/roms ${BRANCH}" && called "mount --make-private ${BRANCH}"'
check "unified: no second folder for the launcher" '! [ -e "${LINK}" ]'
check "unified: old overlay markers dropped" '! [ -e "${STORAGE}/.ms_unsupported" ]'
: >"${TMP}/calls"
run
check "unified restart: nothing remounted" '! [ -s "${TMP}/calls" ]'

# Off, on, off, on: only mounts change, never a file.
run unify 0
RC=$?
check "unify 0: union gone lazily, both folders listed, setting saved" '[ ${RC} -eq 0 ] && called "umount -l ${STORAGE}/roms" && [ -z "$(fstype "${STORAGE}/roms")" ] && [ "$(readlink "${LINK}")" = "${EXT}" ] && setting 0'
check "unify 0: the card stays mounted, SD1 branch unbound" 'mounted "${EXT}" && ! mounted "${BRANCH}"'
run unify 1
run unify 0
run unify 1
RC=$?
check "unify 1: one union again, no link, setting saved" '[ ${RC} -eq 0 ] && [ "$(grep -c " ${STORAGE}/roms " "${TMP}/proc/mounts")" -eq 1 ] && ! [ -e "${LINK}" ] && setting 1'
check "on/off/on: no file lost, moved or duplicated" '[ "$(files)" = "${BEFORE}" ]'

# Pulled out while unified: the union goes first, SD1 is /storage/roms again.
run remove "${SD2}"
check "remove unified: union, then card, lazily" '[ "$(call_line "umount -l ${STORAGE}/roms")" -lt "$(call_line "umount -l ${EXT}")" ] && ! mounted "${STORAGE}/roms" && ! mounted "${EXT}" && ! [ -e "${LINK}" ]'
check "remove unified: SD1 files in place" '[ -f "${STORAGE}/roms/snes/Internal.sfc" ]'

# A card with roms/ joins through that folder.
MERGED=1 setup vfat 3900000 "roms/snes/Zelda.sfc"
run
check "unified vfat: roms/ is the SD2 branch" 'called "mergerfs -o ${OPTS} ${BRANCH}:${EXT}/roms ${STORAGE}/roms"'
# Eject: busy card puts the union back; then done.
echo "${EXT}" >"${TMP}/busy"
run eject
RC=$?
check "eject busy unified: 1, union back" '[ ${RC} -eq 1 ] && [ "$(fstype "${STORAGE}/roms")" = fuse.mergerfs ] && mounted "${EXT}"'
rm "${TMP}/busy"
run eject
RC=$?
check "eject unified: 0, union and card gone" '[ ${RC} -eq 0 ] && ! mounted "${STORAGE}/roms" && ! mounted "${EXT}"'

# No second card at boot: SD1 alone, the setting waits for a card.
MERGED=1 setup
run
check "unified, no card: plain /storage/roms" '! called mergerfs && ! mounted "${STORAGE}/roms"'
run unify 0
run unify 1
RC=$?
check "unify without a card: saved, nothing mounted" '[ ${RC} -eq 0 ] && setting 1 && ! called mergerfs'
run unify 2
RC=$?
check "unify rejects other values" '[ ${RC} -eq 1 ] && setting 1'

# mergerfs fails: both folders stay listed, the switch goes back.
setup exfat 62000000 "snes/A.sfc"
run
touch "${TMP}/mergerfs-fails"
run unify 1
RC=$?
check "union fails: 1, setting back to 0, link kept, SD1 unbound" '[ ${RC} -eq 1 ] && setting 0 && [ -L "${LINK}" ] && ! mounted "${BRANCH}" && ! mounted "${STORAGE}/roms"'
MERGED=1 setup exfat 62000000 "snes/A.sfc"
touch "${TMP}/mergerfs-fails"
run
RC=$?
check "union fails at boot: card still listed, boot goes on" '[ ${RC} -eq 0 ] && mounted "${EXT}" && [ -L "${LINK}" ]'

# The old overlay's leftovers: its work dir goes, every file stays.
MERGED=1 setup ext4 62000000 "roms/snes/B.sfc" ".tmp/games-workdir/work/x"
mkdir -p "${STORAGE}/.tmp/games-workdir/work" "${STORAGE}/.games-internal-bind/roms"
run
check "overlay leftovers: work dirs and bind dir removed" '! [ -e "${EXT}/.tmp/games-workdir" ] && ! [ -e "${STORAGE}/.tmp/games-workdir" ] && ! [ -e "${STORAGE}/.games-internal-bind" ]'
check "overlay leftovers: ROMs untouched, union mounted" '[ -f "${EXT}/roms/snes/B.sfc" ] && [ -f "${STORAGE}/roms/snes/Internal.sfc" ] && [ "$(fstype "${STORAGE}/roms")" = fuse.mergerfs ]'

# An exFAT card holds no whiteouts: it is not walked (150 s on a big card).
MERGED=1 setup exfat 62000000 "roms/snes/C.sfc" ".tmp/games-workdir/work/x"
run
check "overlay leftovers on exFAT: work dir gone, the card not walked" '! [ -e "${EXT}/.tmp/games-workdir" ] && grep -q "whiteouts in ${STORAGE}/roms\.$" "${TMP}/log" && [ "$(fstype "${STORAGE}/roms")" = fuse.mergerfs ]'
# A work dir that cannot go (a card mounted read-only) starts no walk.
MERGED=1 setup ext4 62000000 "roms/snes/D.sfc" ".tmp/games-workdir/work/x"
chmod 555 "${SD2}.card/.tmp"
run
chmod 755 "${SD2}.card/.tmp" 2>/dev/null; chmod -R u+w "${EXT}/.tmp" 2>/dev/null
check "work dir that stays: no whiteout walk" '! grep -q "whiteouts" "${TMP}/log" 2>/dev/null'

# /roms2 (ArkOS ports): the card's ROM folder, separate or unified; gone with the card.
setup exfat 62000000 "ports/gtactw/x"
run
check "card2 link: the card root (dArkOS layout)" '[ "$(readlink "${TMP}/run/card2")" = "${EXT}" ]'
MERGED=1 setup exfat 62000000 "roms/ports/gtactw/x"
run
check "card2 link kept while unified" '[ "$(readlink "${TMP}/run/card2")" = "${EXT}/roms" ] && ! [ -e "${TMP}/run/roms2" ]'
run eject
check "card2 link removed on eject" '! [ -L "${TMP}/run/card2" ]'

# PortMaster in the card's ports folder: always SD1's, bound while the card is in.
setup exfat 62000000 "ports/Broforce/x" "ports/PortMaster/funcs.txt"
mkdir -p "${STORAGE}/roms/ports/PortMaster"
run
check "card ports: SD1's PortMaster bound over the card's copy" 'called "mount --bind ${STORAGE}/roms/ports/PortMaster ${EXT}/ports/PortMaster" && mounted "${EXT}/ports/PortMaster"'
run
check "card ports: bound once" '[ "$(grep -c -- "--bind ${STORAGE}/roms/ports/PortMaster" "${TMP}/calls")" -eq 1 ]'
run eject
check "eject: the PortMaster bind goes before the card" '! mounted "${EXT}/ports/PortMaster" && ! mounted "${EXT}" && [ "$(call_line "umount ${EXT}/ports/PortMaster")" -lt "$(call_line "umount ${EXT}\$")" ]'
setup exfat 62000000 "roms/ports/x/x"
mkdir -p "${STORAGE}/roms/ports/PortMaster"
run
check "card roms/ports without PortMaster: folder made and bound" 'mounted "${EXT}/roms/ports/PortMaster" && ! [ -e "${EXT}/ports" ]'
MERGED=1 setup exfat 62000000 "roms/ports/x/x"
mkdir -p "${STORAGE}/roms/ports/PortMaster"
run
check "unified: bound from SD1 itself, before the union" 'called "mount --bind ${STORAGE}/roms/ports/PortMaster ${EXT}/roms/ports/PortMaster" && [ "$(call_line "mount --bind ${STORAGE}/roms/ports")" -lt "$(call_line mergerfs)" ]'
setup exfat 62000000 "ports/x/x"
run
check "SD1 without PortMaster yet: nothing bound" '! binds'
mkdir -p "${STORAGE}/roms/ports/PortMaster"
run portmaster
check "automount portmaster: bound once SD1 has it" 'mounted "${EXT}/ports/PortMaster"'
run eject
run portmaster
check "automount portmaster without a card: nothing" '[ "$(binds | grep -c PortMaster)" -eq 1 ]'
setup exfat 62000000 "snes/A.sfc"
mkdir -p "${STORAGE}/roms/ports/PortMaster"
run
check "no ports on the card: nothing made, nothing bound" '! [ -e "${EXT}/ports" ] && ! binds'

# Automount off: never mounts.
setup exfat 62000000 "snes/A.sfc"
echo "system.automount=0" >>"${TMP}/system.cfg"
run
check "automount off: nothing mounted" '! mounted "${EXT}" && ! [ -e "${LINK}" ]'

# A pendrive (USB, /dev/sda1) is udevil's: never the second card, even when
# it is plugged in at boot and tried first, or saved as the games device.
USB="${TMP}/dev/sda1"
usb() {
  echo exfat >"${USB}.type"
  touch "${USB}"
  mkdir -p "${USB}.card/snes"
  touch "${USB}.card/snes/Usb.sfc"
  printf ' 8 0 15000000 sda\n 8 1 15000000 sda1\n' >>"${TMP}/proc/partitions"
  ln -sfn ../devices/platform/ff300000.usb/usb1/1-1/1-1:1.0/host0/target0:0:0/0:0:0:0/block/sda "${TMP}/sys/sda"
}
setup exfat 62000000 "snes/A.sfc"
usb
run
check "pendrive and card at boot: the card is the second card" '[ "$(awk -v p="${EXT}" "\$2 == p {print \$1}" "${TMP}/proc/mounts")" = "${SD2}" ]'
check "pendrive and card at boot: the pendrive is left to udevil" '! called "${USB} ${EXT}" && grep -q "${USB} is a USB drive, left to udevil." "${TMP}/log"'
setup
usb
run
check "pendrive alone at boot: no second card" '! mounted "${EXT}" && ! [ -e "${LINK}" ] && ! called "${USB}"'
setup exfat 62000000 "snes/A.sfc"
usb
echo "system.gamesdevice=${USB}" >>"${TMP}/system.cfg"
run
check "a pendrive set by hand as the games device: taken as set" '[ "$(awk -v p="${EXT}" "\$2 == p {print \$1}" "${TMP}/proc/mounts")" = "${USB}" ]'
rm -rf "${TMP}/sys/sda" "${USB}"*

# The launcher's themes shown as roms/themes, in every mode; the folder is
# made when missing (setup starts without it).
setup
run
check "themes, no card: the folder made and bound onto roms/themes" '[ -d "${THEMES}" ] && called "mount --bind ${THEMES} ${THEMES_AT}" && themes_shown'
run
run themes
check "themes, no card: bound once (restart, automount themes)" '[ "$(themes_binds)" -eq 1 ]'
# SD1's roms is usually its own exFAT partition.
exfat_sd1() { echo "${TMP}/dev/mmcblk1p4 ${STORAGE}/roms exfat rw 0 0" >>"${TMP}/proc/mounts"; }
setup
exfat_sd1
run
check "themes on SD1's exFAT roms partition: bound on it" 'themes_shown && [ "$(themes_binds)" -eq 1 ]'
setup
echo "system.automount=0" >>"${TMP}/system.cfg"
run
check "themes, automount off: still shown" 'themes_shown'

# A second card, two folders: SD1's only, never on the card; eject not held.
setup exfat 62000000 "snes/A.sfc" "themes/es-carbon/theme.xml"
exfat_sd1
run
check "themes, two folders: shown once, from SD1, the card's own left alone" 'themes_shown && [ "$(themes_binds)" -eq 1 ] && ! grep -q " ${EXT}/themes " "${TMP}/proc/mounts" && [ -f "${EXT}/themes/es-carbon/theme.xml" ]'
run eject
RC=$?
check "themes, two folders: eject done, themes still shown" '[ ${RC} -eq 0 ] && ! mounted "${EXT}" && themes_shown'

# Unified: once more on top of the union; its SD1 branch never holds it.
MERGED=1 setup exfat 62000000 "snes/A.sfc"
exfat_sd1
run
check "themes, unified: on top of the union, SD1's under it" 'themes_shown && [ "$(themes_binds)" -eq 2 ] && [ "$(fstype "${STORAGE}/roms")" = fuse.mergerfs ]'
check "themes, unified: SD1's bound before the union, nothing through the branch or the card" '[ "$(call_line "mount --bind ${THEMES}")" -lt "$(call_line mergerfs)" ] && ! grep -q " ${BRANCH}/themes " "${TMP}/proc/mounts" && ! called "${THEMES} ${EXT}" && ! [ -e "${EXT}/themes" ]'
: >"${TMP}/calls"
run
check "themes, unified restart: nothing bound again" '! [ -s "${TMP}/calls" ]'
run unify 0
RC=$?
check "themes, unify 0: the union goes with its bind, SD1's shows, none added" '[ ${RC} -eq 0 ] && themes_shown && [ "$(themes_binds)" -eq 1 ] && ! mounted "${BRANCH}"'
run unify 1
check "themes, unify 1: on top of the union again" 'themes_shown && [ "$(themes_binds)" -eq 2 ]'
echo "${EXT}" >"${TMP}/busy"
run eject
RC=$?
rm "${TMP}/busy"
check "themes, eject busy unified: union and both binds back" '[ ${RC} -eq 1 ] && [ "$(fstype "${STORAGE}/roms")" = fuse.mergerfs ] && themes_shown && [ "$(themes_binds)" -eq 2 ]'
run eject
RC=$?
check "themes, eject unified: done, not held, SD1's shown" '[ ${RC} -eq 0 ] && ! mounted "${EXT}" && [ "$(fstype "${STORAGE}/roms")" = exfat ] && themes_shown && [ "$(themes_binds)" -eq 1 ]'
run
check "themes, card back unified: on top of the union again" '[ "$(fstype "${STORAGE}/roms")" = fuse.mergerfs ] && themes_shown && [ "$(themes_binds)" -eq 2 ]'
run remove "${SD2}"
check "themes, card pulled unified: SD1's shown" '! mounted "${EXT}" && themes_shown && [ "$(themes_binds)" -eq 1 ]'
# The union up without SD1's bind (a system from before it): made at separate.
MERGED=1 setup exfat 62000000 "snes/A.sfc"
exfat_sd1
run
awk -v t="${THEMES_AT}" '$2 == t && !n { n = 1; next } { print }' "${TMP}/proc/mounts" >"${TMP}/m" && mv "${TMP}/m" "${TMP}/proc/mounts"
run unify 0
check "themes, separate without SD1's bind: made then" 'themes_shown && [ "$(themes_binds)" -eq 1 ]'
# No roms/themes while unified: made on SD1 (its branch), never on the card.
MERGED=1 setup exfat 62000000 "snes/A.sfc"
run
grep -v " ${THEMES_AT} " "${TMP}/proc/mounts" >"${TMP}/m" && mv "${TMP}/m" "${TMP}/proc/mounts"
rmdir "${THEMES_AT}"
run themes
check "themes, unified, no folder: made in SD1's branch, not on the card" '[ -d "${BRANCH}/themes" ] && ! [ -e "${EXT}/themes" ] && themes_shown'

# A roms/themes that already holds something is never covered.
setup
mkdir -p "${THEMES_AT}/es-carbon"
touch "${THEMES_AT}/es-carbon/theme.xml"
run
check "themes: a roms/themes with files of its own is left as it is, logged" '! themes_shown && [ -f "${THEMES_AT}/es-carbon/theme.xml" ] && grep -q "holds files of its own" "${TMP}/log"'
setup
mkdir -p "${THEMES_AT}"
touch "${THEMES_AT}/.DS_Store" "${THEMES_AT}/Thumbs.db" "${THEMES_AT}/._x"
run
check "themes: what file browsers leave does not count" 'themes_shown'
setup
touch "${THEMES_AT}"
run
check "themes: a file named themes is left alone" '! themes_shown && [ -f "${THEMES_AT}" ] && grep -q "is not a folder" "${TMP}/log"'
setup
ln -s "${THEMES}" "${THEMES_AT}"
run
check "themes: a link named themes is left alone" '! themes_shown && [ -L "${THEMES_AT}" ]'
# Never while archr-roms-migrate moves roms/ (it copies and deletes).
setup
touch "${STORAGE}/.roms-migrate"
run
check "themes: not while the ROMs are being moved" '! themes_shown && grep -q "being moved" "${TMP}/log"'
# The 0777 line for roms/themes would reach the launcher's folder.
setup
export AUTOMOUNT_DIRS_CONF="${TMP}/system-dirs.conf"
echo 'd /storage/roms/themes 0777 root root - -' >"${AUTOMOUNT_DIRS_CONF}"
tool systemd-tmpfiles 'chmod 0777 "$T/storage/roms/themes" "$T/storage/.config/archr-launcher/themes"'
run
check "themes: the launcher's folder stays 0755 after the game folders" '[ "$(stat -c %a "${THEMES}")" = 755 ]'
tool systemd-tmpfiles ':'
unset AUTOMOUNT_DIRS_CONF

exit ${FAILED}
