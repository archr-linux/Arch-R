#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)

# Host test for runemu.sh portmaster_ready: before a port, PortMaster is
# prepared when a file is missing or broken, and also when the installed
# PortMaster is older than the release the system bundles (a console that
# never opens the PortMaster app kept 2026.04.01, whose harbourmaster
# crashes on a port.json version "0.5.4" and mounts no runtime). The
# bundled version is read from the zip once per release, not per launch.
#   bash projects/ArchR/packages/archr/tests/runemu_portmaster_ready_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
RUNEMU="${HERE}/../sources/scripts/runemu.sh"
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
FAILED=0
check() {
  if [ "$2" = "$3" ]; then
    echo "ok   $1"
  else
    echo "FAIL $1"
    echo "     got:      $2"
    echo "     expected: $3"
    FAILED=1
  fi
}
if bash -n "${RUNEMU}"; then echo "ok   bash -n runemu.sh"; else echo "FAIL bash -n runemu.sh"; FAILED=1; fi

# The functions, with /storage and /usr under TMP.
eval "$(sed -n '/^function pm_file_ok() {/,/^}/p; /^function portmaster_bundled() {/,/^}/p;
  /^function portmaster_current() {/,/^}/p; /^function portmaster_ready() {/,/^}/p;
  /^PM_RELEASE=/p; /^PM_BUNDLED=/p' "${RUNEMU}" |
  sed "s#/storage/#${TMP}/storage/#g; s#/usr/#${TMP}/usr/#g")"
VERBOSE=false
OUTPUT_LOG="${TMP}/exec.log"
AUTOMOUNT=true
log() { :; }

CFG="${TMP}/usr/config/PortMaster"
PM="${TMP}/storage/roms/ports/PortMaster"
mkdir -p "${CFG}/release" "${PM}" "${TMP}/storage/.config/PortMaster" "${TMP}/usr/bin"
for f in control.txt mod_ArchR.txt libgl_ArchR.txt; do
  echo "${f}" >"${CFG}/${f}"
  cp "${CFG}/${f}" "${PM}/${f}"
done
for f in device_info.txt funcs.txt pugwash harbourmaster; do echo "${f}" >"${PM}/${f}"; done
printf '#!/bin/bash\n' >"${TMP}/storage/.config/PortMaster/mapper.txt"
chmod +x "${TMP}/storage/.config/PortMaster/mapper.txt"
echo 'echo prepared >>"'"${TMP}"'/prepared"' >"${TMP}/usr/bin/portmaster_prepare"

# The bundled release, as PortMaster's zip has it.
release() {
  rm -rf "${TMP}/zip" && mkdir -p "${TMP}/zip/PortMaster"
  printf '%s\n' "$1" >"${TMP}/zip/PortMaster/version"
  printf '%s' "$2" >"${TMP}/zip/PortMaster/pad"
  rm -f "${CFG}/release/PortMaster.zip"
  (cd "${TMP}/zip" && zip -q -r "${CFG}/release/PortMaster.zip" PortMaster)
}
# The version is read in a subshell: count the reads in a file.
unzip() { echo x >>"${TMP}/unzips"; command unzip "$@"; }
unzips() { [ -f "${TMP}/unzips" ] && wc -l <"${TMP}/unzips" || echo 0; rm -f "${TMP}/unzips"; }
ready() {
  rm -f "${TMP}/prepared"
  portmaster_ready
  [ -f "${TMP}/prepared" ] && echo prepared || echo kept
}

release 2026.11.17-0700 a
echo 2026.11.17-0700 >"${PM}/version"
check "the bundled version installed: nothing to do" "$(ready)" kept
echo 2026.04.01-1426 >"${PM}/version"
check "an older PortMaster than the bundled one is prepared" "$(ready)" prepared
printf '2026.04.01-1426\r\n' >"${PM}/version"
check "also with a CRLF version file" "$(ready)" prepared
echo 2027.01.05-0900 >"${PM}/version"
check "a PortMaster that updated itself past it is kept" "$(ready)" kept
echo 2026.11.17-0700 >"${PM}/version"
check "a missing file still prepares" "$(rm -f "${PM}/funcs.txt"; ready)" prepared
echo funcs.txt >"${PM}/funcs.txt"

# Cheap per launch: the zip is read once, then only when it changes.
rm -f "${TMP}/storage/.cache/archr/portmaster-release"
unzips >/dev/null
ready >/dev/null; ready >/dev/null; ready >/dev/null
check "the zip is read once for three launches" "$(unzips)" 1
release 2026.12.01-0800 ab
touch -d '+1 min' "${CFG}/release/PortMaster.zip"
ready >"${TMP}/out"; ready >/dev/null
check "a new bundled release is read again" "$(cat "${TMP}/out")" prepared
check "and only once" "$(unzips)" 1
rm -f "${CFG}/release/PortMaster.zip"
check "no bundled zip: the files decide" "$(ready)" kept

# The compatibility mode's mod: CFW_NAME is "Debian GNU/Linux" in there,
# so the file is "mod_Debian GNU/Linux.txt" (a folder and a file).
mkdir -p "${CFG}/mod_Debian GNU"
echo debian >"${CFG}/mod_Debian GNU/Linux.txt"
check "the compatibility mod missing on the card is prepared" "$(ready)" prepared
mkdir -p "${PM}/mod_Debian GNU"
cp "${CFG}/mod_Debian GNU/Linux.txt" "${PM}/mod_Debian GNU/Linux.txt"
check "the compatibility mod in place: nothing to do" "$(ready)" kept
echo old >"${PM}/mod_Debian GNU/Linux.txt"
check "an older compatibility mod is prepared" "$(ready)" prepared
rm -rf "${CFG}/mod_Debian GNU" "${PM}/mod_Debian GNU"
check "a PortMaster package without it does not prepare at every port" "$(ready)" kept

exit "${FAILED}"
