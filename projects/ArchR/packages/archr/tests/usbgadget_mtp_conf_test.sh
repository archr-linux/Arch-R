#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)
#
# usbgadget's mtp_conf: the MTP storages are the packaged ones plus the
# second card when it is mounted at /storage/games-external, and nothing is
# added without the card or with unified storage on.
#   bash tests/usbgadget_mtp_conf_test.sh
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT=${HERE}/../sources/scripts/usbgadget
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
FAILED=0
fail() { echo "FAIL: $1"; FAILED=1; }

# Only the function under test, from the script itself.
FN=$(sed -n '/^MTP_CONF=/,/^}/p' "${SCRIPT}")
[ -n "${FN}" ] || { echo "FAIL: mtp_conf not found"; exit 1; }

# setup <card mounted yes|no> <merged 0|1>
setup() {
  rm -rf "${TMP:?}/root"
  R=${TMP}/root
  mkdir -p "${R}/etc/umtprd" "${R}/etc/profile.d" "${R}/proc" "${R}/storage/games-external" "${R}/run"
  printf 'loop_on_disconnect 1\nstorage "/storage/roms"  "Roms"\n' >"${R}/etc/umtprd/umtprd.conf"
  : >"${R}/proc/mounts"
  [ "$1" = yes ] && echo "/dev/mmcblk0p1 /storage/games-external exfat rw 0 0" >>"${R}/proc/mounts"
  printf 'get_setting() { [ "$1" = system.merged.storage ] && echo %s; }\n' "$2" >"${R}/etc/profile.d/001-functions"
}
conf() { ( ROOT=${R}; eval "${FN}"; mtp_conf; cat "${MTP_CONF}" ); }

setup yes 0
out=$(conf)
echo "${out}" | grep -qx 'storage "/storage/roms"  "Roms"' || fail "card mounted: Roms missing"
echo "${out}" | grep -qx 'storage "/storage/games-external" "Roms 2"' || fail "card mounted: Roms 2 missing"
[ "$(echo "${out}" | grep -c '^storage ')" = 2 ] || fail "card mounted: not exactly 2 storages"

setup no 0
[ "$(conf | grep -c '^storage ')" = 1 ] || fail "no card: an extra storage was added"

setup yes 1
[ "$(conf | grep -c '^storage ')" = 1 ] || fail "unified storage: the card was added twice"

# A second run starts again from the packaged file (no duplicate line).
setup yes 0
( ROOT=${R}; eval "${FN}"; mtp_conf; mtp_conf )
[ "$(grep -c '"Roms 2"' "${R}/run/archr/umtprd.conf")" = 1 ] || fail "second run duplicated Roms 2"

[ "${FAILED}" = 0 ] && echo "usbgadget_mtp_conf_test: ok"
exit "${FAILED}"
