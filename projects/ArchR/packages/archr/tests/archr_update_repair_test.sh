#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026 ArchR (https://github.com/archr-linux/Arch-R)
#
# Host test for archr-update-repair (the boot oneshot that finishes an
# update a power cut interrupted): the real script against a fake pacman,
# zstd and pidof on PATH, every path moved into a temporary directory.
#   bash projects/ArchR/packages/archr/tests/archr_update_repair_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT="${HERE}/../sources/scripts/archr-update-repair"
UNIT="${HERE}/../sources/systemd/archr-update-repair.service"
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

bash -n "${SCRIPT}" && echo "ok   bash -n" || { echo "FAIL bash -n"; FAILED=1; }

mkdir -p "${TMP}/bin"
# Fake pacman: records -U and its files; FAKE_PACMAN_FAIL makes it fail.
cat >"${TMP}/bin/pacman" <<'EOF'
#!/bin/bash
echo "pacman $*" >>"${FAKE}/calls"
[ -n "${FAKE_PACMAN_FAIL:-}" ] && { echo "error: failed to commit transaction (unexpected error)"; exit 1; }
for a in "$@"; do
  case "${a}" in
    *.pkg.tar.zst) echo "reinstalling ${a##*/}..." ;;
  esac
done
exit 0
EOF
# zstd -t: a package is good when its first line says so.
cat >"${TMP}/bin/zstd" <<'EOF'
#!/bin/bash
f="${!#}"
[ "$(head -c 4 "${f}" 2>/dev/null)" = good ] || { echo "${f} : Unknown frame descriptor" >&2; exit 1; }
EOF
printf '#!/bin/sh\nexit 1\n' >"${TMP}/bin/pidof"
# The boot screen: tocon is recorded.
cat >"${TMP}/functions" <<EOF
tocon() { echo "\$*" >>"${TMP}/tocon"; }
EOF
chmod +x "${TMP}/bin/"*

run() {
  env PATH="${TMP}/bin:${PATH}" FAKE="${TMP}" UPDATE_STATE="${TMP}/state" \
    PACMAN_DB="${TMP}/db" UPDATE_LOG="${TMP}/log/archr-update.log" \
    ARCHR_FUNCTIONS="${TMP}/functions" "$@" bash "${SCRIPT}"
}
reset() {
  rm -rf "${TMP}/state" "${TMP}/db" "${TMP}/cache" "${TMP}/calls" "${TMP}/tocon" "${TMP}/log"
  mkdir -p "${TMP}/state" "${TMP}/db/local/sway-1.11-6" "${TMP}/cache"
  echo desc >"${TMP}/db/local/sway-1.11-6/desc"
  echo files >"${TMP}/db/local/sway-1.11-6/files"
  echo good >"${TMP}/cache/sway-1.11-6-aarch64.pkg.tar.zst"
  echo good >"${TMP}/cache/mesa-26.2.1-1-aarch64.pkg.tar.zst"
}
marker() {
  printf '%s\n' "$@" >"${TMP}/state/pending-install"
}

### No marker: nothing at all
reset
OUT=$(run 2>&1)
check "no marker: exit 0" "$?" 0
check "no marker: no pacman, no screen, no log" \
  "$([ -e "${TMP}/calls" ] && echo pacman)$([ -e "${TMP}/tocon" ] && echo tocon)$([ -e "${TMP}/log" ] && echo log)${OUT}" ""
check "the unit runs only with a marker" \
  "$(grep -c '^ConditionPathExists=/var/lib/archr-update/pending-install$' "${UNIT}")" 1
check "the unit runs before the UI" "$(grep '^Before=' "${UNIT}" | grep -c 'sway.service' )$(grep '^Before=' "${UNIT}" | grep -c 'archr-autostart.service')" 11

### A marker: the recorded packages come back from the cache
reset
marker "sway 1.11-6 ${TMP}/cache/sway-1.11-6-aarch64.pkg.tar.zst" \
       "mesa 26.2.1-1 ${TMP}/cache/mesa-26.2.1-1-aarch64.pkg.tar.zst"
touch "${TMP}/db/db.lck"
OUT=$(run 2>&1)
check "marker: exit 0" "$?" 0
check "marker: one pacman -U with both files, overwriting" "$(grep -c '^pacman -U ' "${TMP}/calls")|$(grep -o -- "--overwrite \*" "${TMP}/calls")|$(grep -c "${TMP}/cache/sway-1.11-6-aarch64.pkg.tar.zst" "${TMP}/calls")|$(grep -c "${TMP}/cache/mesa-26.2.1-1-aarch64.pkg.tar.zst" "${TMP}/calls")" \
  "1|--overwrite *|1|1"
check "marker: removed with its try count" "$(ls -A "${TMP}/state")" ""
check "marker: a stale pacman lock removed" "$([ -e "${TMP}/db/db.lck" ] && echo left || echo gone)" gone
check "marker: the boot screen says so" "$(cat "${TMP}/tocon")" "Repairing an interrupted update..."
check "marker: the journal says what came back" "$(grep -c 'reinstalled 2 package' <<<"${OUT}")" 1
check "marker: the update log too" "$(grep -c 'reinstalled 2 package' "${TMP}/log/archr-update.log")" 1

### A corrupt or missing cache file: skipped, removed, kept for the next update
reset
head -c 64 /dev/zero >"${TMP}/cache/mesa-26.2.1-1-aarch64.pkg.tar.zst"
marker "sway 1.11-6 ${TMP}/cache/sway-1.11-6-aarch64.pkg.tar.zst" \
       "mesa 26.2.1-1 ${TMP}/cache/mesa-26.2.1-1-aarch64.pkg.tar.zst" \
       "libnew 1.0-1 ${TMP}/cache/libnew-1.0-1-aarch64.pkg.tar.zst"
OUT=$(run 2>&1)
check "corrupt cache: exit 0" "$?" 0
check "corrupt cache: only the good file reinstalled" "$(grep -c 'mesa' "${TMP}/calls")|$(grep -c 'sway-1.11-6' "${TMP}/calls")" "0|1"
check "corrupt cache: the corrupt file removed" "$([ -e "${TMP}/cache/mesa-26.2.1-1-aarch64.pkg.tar.zst" ] && echo left || echo gone)" gone
check "corrupt cache: pending for the next online update" "$(cut -d' ' -f1 "${TMP}/state/pending-online" | tr '\n' ' ')" "mesa libnew "
check "corrupt cache: the boot marker is gone (no work next boot)" "$([ -e "${TMP}/state/pending-install" ] && echo left || echo gone)" gone
check "corrupt cache: said in the journal" "$(grep -c 'corrupt' <<<"${OUT}")|$(grep -c 'missing' <<<"${OUT}")" "1|1"

### A half-written db entry of a recorded package: the entry goes, the package comes back
reset
mkdir -p "${TMP}/db/local/tinyxml2-so10-10.0.0-1"
echo desc >"${TMP}/db/local/tinyxml2-so10-10.0.0-1/desc"
echo good >"${TMP}/cache/tinyxml2-so10-10.0.0-1-aarch64.pkg.tar.zst"
# Another broken entry, not in the marker: left alone (archr-update's).
mkdir -p "${TMP}/db/local/other-1-1"
marker "tinyxml2-so10 10.0.0-1 ${TMP}/cache/tinyxml2-so10-10.0.0-1-aarch64.pkg.tar.zst"
OUT=$(run 2>&1)
check "half-written entry: removed" "$([ -e "${TMP}/db/local/tinyxml2-so10-10.0.0-1" ] && echo left || echo gone)" gone
check "half-written entry: the package reinstalled" "$(grep -c 'tinyxml2-so10-10.0.0-1-aarch64' "${TMP}/calls")" 1
check "half-written entry: a complete one is kept" "$([ -e "${TMP}/db/local/sway-1.11-6/files" ] && echo kept)" kept
check "half-written entry: one outside the marker left alone" "$([ -d "${TMP}/db/local/other-1-1" ] && echo kept)" kept

### pacman fails: tried again next boot, three boots at most
reset
marker "sway 1.11-6 ${TMP}/cache/sway-1.11-6-aarch64.pkg.tar.zst"
OUT=$(FAKE_PACMAN_FAIL=1 run 2>&1)
check "failure 1: exit 0, kept for the next boot" "$?|$([ -e "${TMP}/state/pending-install" ] && echo kept)" "0|kept"
OUT=$(FAKE_PACMAN_FAIL=1 run 2>&1)
check "failure 2: kept for the next boot" "$([ -e "${TMP}/state/pending-install" ] && echo kept)|$(cat "${TMP}/state/pending-install.tries")" "kept|2"
OUT=$(FAKE_PACMAN_FAIL=1 run 2>&1)
check "failure 3: gives up, exit 1" "$?" 1
check "failure 3: the boot marker gone, the packages left for the update" \
  "$(ls -A "${TMP}/state" | tr '\n' ' ')|$(cut -d' ' -f1 "${TMP}/state/pending-online")" "pending-online |sway"
check "failure 3: a clear line" "$(grep -c 'giving up after 3 boots' <<<"${OUT}")" 1
check "three pacman runs in all" "$(grep -c '^pacman -U' "${TMP}/calls")" 3
OUT=$(FAKE_PACMAN_FAIL=1 run 2>&1)
check "after giving up: nothing more at boot" "$?|$(grep -c '^pacman -U' "${TMP}/calls")" "0|3"

exit ${FAILED}
