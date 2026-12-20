#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026 ArchR (https://github.com/archr-linux/Arch-R)
#
# archr-port-ro runs a port with /usr read-only, and runemu.sh puts it in
# front of every port it runs natively (not the Debian mode, which already
# sees the system read-only). The namespace part needs a user namespace on
# the host (unshare -r): it is skipped where there is none.
#   bash projects/ArchR/packages/archr/tests/port_ro_test.sh

set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
RO="$(dirname "${HERE}")/sources/scripts/archr-port-ro"
RUNEMU="$(dirname "${HERE}")/sources/scripts/runemu.sh"
FAILED=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1 (got '$2', expected '$3')"; FAILED=1; fi; }
T=$(mktemp -d)
trap 'rm -rf "${T}"' EXIT

bash -n "${RO}" && echo "ok   bash -n archr-port-ro" || { echo "FAIL bash -n archr-port-ro"; FAILED=1; }

if unshare -r -m true 2>/dev/null; then
  ns() { LC_ALL=C PORT_RO_OK="${T}/ok" unshare -r -- bash "${RO}" "$@"; }
  # A write into /usr fails, with the system's error.
  out=$(ns /bin/sh -c 'touch /usr/.archr-port-ro-test 2>&1; echo "rc=$?"')
  check "a write into /usr fails" "$(echo "${out}" | tail -1)" "rc=1"
  check "the error is read-only" "$(echo "${out}" | grep -c -i 'read-only')" "1"
  # The rest of the system stays writable: the port's own folders, /tmp.
  check "other folders stay writable" "$(ns /bin/sh -c "touch '${T}/w' && echo yes")" "yes"
  # The port's exit status is runemu's.
  ns /bin/sh -c 'exit 7'
  check "the exit status passes through" "$?" "7"
  # Arguments with spaces reach the script whole.
  check "arguments stay whole" "$(ns /bin/sh -c 'printf "%s|" "$@"' sh 'a b' c)" "a b|c|"
  # A mount the port makes stays in its namespace.
  mkdir -p "${T}/m"
  ns /bin/sh -c "mount -t tmpfs none '${T}/m' && touch '${T}/m/inside'"
  check "the port's mounts stay inside" "$(ls "${T}/m" | wc -l)" "0"
  # What is mounted inside /usr stays (gpudriver binds libmali over the
  # GL libraries and /dev/null over libGL), and read-only too.
  mkdir -p "${T}/sub" && echo mali >"${T}/sub/lib"
  out=$(LC_ALL=C unshare -r -m -- bash -c "mount --bind '${T}/sub' /usr/local &&
    PORT_RO_OK='${T}/ok' bash '${RO}' /bin/sh -c 'cat /usr/local/lib; echo x >/usr/local/lib 2>/dev/null; echo rc=\$?'")
  check "a mount inside /usr is kept" "$(echo "${out}" | head -1)" "mali"
  check "a mount inside /usr is read-only too" "$(echo "${out}" | tail -1)" "rc=1"
  check "the file under it is untouched" "$(cat "${T}/sub/lib")" "mali"
else
  echo "skip namespace checks (no user namespace here)"
fi

# Without a command it says how to use it.
bash "${RO}" >/dev/null 2>&1
check "no command: usage, exit 2" "$?" "2"

# runemu.sh: the prefix, and where it goes.
eval "$(sed -n '/^function port_ro_prefix() {/,/^}/p' "${RUNEMU}")"
printf '#!/bin/sh\n' >"${T}/ro" && chmod +x "${T}/ro"
SETTING=""
get_setting() { echo "${SETTING}"; }
PORT_RO="${T}/ro"
check "prefix by default" "$(port_ro_prefix)" "${T}/ro "
SETTING=0
check "ports.protect_system=0: no prefix" "$(port_ro_prefix)" ""
SETTING=""
PORT_RO="${T}/missing"
check "no archr-port-ro: no prefix" "$(port_ro_prefix)" ""
check "native port runs through the prefix" \
  "$(grep -c "RUNTHIS='\${EMUPERF} \${PORT_RO_RUN}\${RUN_SHELL} \"\${ROMNAME}\"'" "${RUNEMU}")" "1"
check "AppImage port runs through the prefix" \
  "$(grep -c "RUNTHIS='\${EMUPERF} \${PORT_RO_RUN}\"\${ROMNAME}\"'" "${RUNEMU}")" "1"
check "the Debian mode does not" \
  "$(grep -c "RUNTHIS='\${EMUPERF} \${COMPAT} run -- \${RUN_SHELL} \"\${ROMNAME}\"'" "${RUNEMU}")" "1"

exit "${FAILED}"
