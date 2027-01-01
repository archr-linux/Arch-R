#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026 ArchR (https://github.com/archr-linux/Arch-R)
#
# Host test for archr-lib-repair (a library the launcher or sway needs went
# missing or broken: the package that owns it is installed again), against
# a fake ldd and pacman and a fake local database in a temporary folder.
# Also: archr-error-report starts it when the launcher exits with 127, with
# reports on or off.
#   bash projects/ArchR/packages/archr/tests/archr_lib_repair_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT="${HERE}/../sources/scripts/archr-lib-repair"
REPORT="${HERE}/../sources/scripts/archr-error-report"
UNIT="${HERE}/../sources/systemd/archr-lib-repair.service"
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
FAILED=0
check() {
  if [ "$2" = "$3" ]; then echo "ok   $1"; else
    echo "FAIL $1"; echo "     got:      $2"; echo "     expected: $3"; FAILED=1
  fi
}

bash -n "${SCRIPT}" && echo "ok   bash -n" || { echo "FAIL bash -n"; FAILED=1; }

mkdir -p "${TMP}/bin" "${TMP}/db/libjpeg-turbo-3.0.1-1" "${TMP}/db/libglvnd-1.7.0-1" "${TMP}/db/sway-1.10-1"
printf '%%NAME%%\nlibjpeg-turbo\n' >"${TMP}/db/libjpeg-turbo-3.0.1-1/desc"
printf '%%FILES%%\nusr/\nusr/lib/\nusr/lib/libjpeg.so.8\nusr/lib/libjpeg.so.8.3.2\nusr/lib/libturbojpeg.so.0\n' \
  >"${TMP}/db/libjpeg-turbo-3.0.1-1/files"
printf '%%NAME%%\nlibglvnd\n' >"${TMP}/db/libglvnd-1.7.0-1/desc"
printf '%%FILES%%\nusr/lib/libGL.so.1\nusr/lib/libGL.so.1.7.0\n' >"${TMP}/db/libglvnd-1.7.0-1/files"
printf '%%NAME%%\nsway\n' >"${TMP}/db/sway-1.10-1/desc"
printf '%%FILES%%\nusr/bin/sway\n' >"${TMP}/db/sway-1.10-1/files"

# Fake ldd: prints ldd.<binary name> from the test folder, or a good line.
cat >"${TMP}/bin/ldd" <<'EOF'
#!/bin/bash
for b in "$@"; do
  f="${FAKE}/ldd.${b##*/}"
  if [ -f "${f}" ]; then cat "${f}"; else echo "	libc.so.6 => /usr/lib/libc.so.6 (0x0000)"; fi
done
EOF
cat >"${TMP}/bin/pacman" <<'EOF'
#!/bin/bash
echo "pacman $*" >>"${FAKE}/calls"
[ -n "${FAKE_PACMAN_FAIL:-}" ] && { echo "error: failed retrieving file"; exit 1; }
exit 0
EOF
chmod +x "${TMP}/bin/"*

run() {
  rm -f "${TMP}/calls"
  env PATH="${TMP}/bin:${PATH}" FAKE="${TMP}" PACMAN_DB="${TMP}/db" \
    LIB_REPAIR_STATE="${TMP}/state" LIB_REPAIR_LOG="${TMP}/log" \
    LIB_REPAIR_BINS="/usr/bin/archr-launcher /usr/bin/sway" COMPAT_SYMLINKS="${TMP}/none" "$@" bash "${SCRIPT}"
}
calls() { cat "${TMP}/calls" 2>/dev/null; }

# Nothing missing: no pacman.
run; rc=$?
check "nothing missing: exit 0" "${rc}" "0"
check "nothing missing: no pacman" "$(calls)" ""

# libjpeg.so.8 gone (the TheoTown report): libjpeg-turbo comes back.
printf '\tlibjpeg.so.8 => not found\n\tlibc.so.6 => /usr/lib/libc.so.6 (0x0)\n' >"${TMP}/ldd.archr-launcher"
run; rc=$?
check "missing lib: exit 0" "${rc}" "0"
check "missing lib: owner reinstalled" "$(calls)" "pacman -S --noconfirm --overwrite * libjpeg-turbo"
check "missing lib: logged" "$(grep -c 'libjpeg.so.8 -> libjpeg-turbo' "${TMP}/log")" "1"

# Soon after, a second call waits (the session retries every second).
run
check "second call within the pause: no pacman" "$(calls)" ""
rm -rf "${TMP}/state"

# A broken file (libGL.so.1: file too short) in sway's list: its owner too,
# once, with the first.
printf 'sway: error while loading shared libraries: /usr/lib/libGL.so.1: file too short\n' >"${TMP}/ldd.sway"
run
check "broken + missing: both owners, once" "$(calls)" "pacman -S --noconfirm --overwrite * libjpeg-turbo libglvnd"
rm -rf "${TMP}/state"

# No owner known: nothing to install, exit 1.
printf '\tlibwhat.so.3 => not found\n' >"${TMP}/ldd.archr-launcher"
rm -f "${TMP}/ldd.sway"
run; rc=$?
check "unknown lib: exit 1" "${rc}" "1"
check "unknown lib: no pacman" "$(calls)" ""
rm -rf "${TMP}/state"

# pacman fails (no network yet): exit 1, and the pause still holds.
printf '\tlibjpeg.so.8 => not found\n' >"${TMP}/ldd.archr-launcher"
run FAKE_PACMAN_FAIL=1; rc=$?
check "pacman fails: exit 1" "${rc}" "1"
run
check "after a failure: pause holds" "$(calls)" ""

rm -rf "${TMP}/state"
# A compat link gone (libjpeg.so.62 on the RK3562): archr-compat-symlinks
# puts it back, and nothing is installed.
printf '#!/bin/sh\nrm -f "${FAKE}/ldd.archr-launcher"; touch "${FAKE}/linked"\n' >"${TMP}/bin/compat-symlinks"
chmod +x "${TMP}/bin/compat-symlinks"
printf '\tlibjpeg.so.62 => not found\n' >"${TMP}/ldd.archr-launcher"
run COMPAT_SYMLINKS="${TMP}/bin/compat-symlinks"; rc=$?
check "compat link: exit 0" "${rc}" "0"
check "compat link: links made" "$(ls "${TMP}/linked" 2>/dev/null | wc -l)" "1"
check "compat link: no pacman" "$(calls)" ""
rm -rf "${TMP}/state"
# Its package's file itself gone: the owner from /usr/lib/compat.
mkdir -p "${TMP}/db/compat-libjpeg62-3.0.1-1"
printf '%%NAME%%\ncompat-libjpeg62\n' >"${TMP}/db/compat-libjpeg62-3.0.1-1/desc"
printf '%%FILES%%\nusr/lib/compat/libjpeg.so.62\n' >"${TMP}/db/compat-libjpeg62-3.0.1-1/files"
printf '\tlibjpeg.so.62 => not found\n' >"${TMP}/ldd.archr-launcher"
run COMPAT_SYMLINKS="${TMP}/none"
check "compat file gone: its package" "$(calls)" "pacman -S --noconfirm --overwrite * compat-libjpeg62"
rm -rf "${TMP}/state"

# A library ldd lists as good but that crashes whatever loads it (a bad card;
# report fd4216761545, 01/01/2027: the launcher exited with 139 in ld.so).
# A real library, with its dynamic section overwritten, and the real loader.
real=$(ldd /usr/bin/bash | awk '$2 == "=>" && $3 ~ /libc\.so/ {next} $2 == "=>" {print $3; exit}')
cp "$(readlink -f "${real}")" "${TMP}/libgood.so.1"
cp "${TMP}/libgood.so.1" "${TMP}/libbad.so.1"
offset=$(($(LC_ALL=C readelf -lW "${TMP}/libbad.so.1" | awk '$1 == "DYNAMIC" {print $2}')))
head -c 400 /dev/zero | tr '\0' '\245' |
  dd of="${TMP}/libbad.so.1" bs=1 seek="${offset}" conv=notrunc 2>/dev/null
mkdir -p "${TMP}/db/good-1-1" "${TMP}/db/bad-1-1"
printf '%%NAME%%\ngood\n' >"${TMP}/db/good-1-1/desc"
printf '%%FILES%%\n%s\n' "${TMP#/}/libgood.so.1" >"${TMP}/db/good-1-1/files"
printf '%%NAME%%\nbad\n' >"${TMP}/db/bad-1-1/desc"
printf '%%FILES%%\n%s\n' "${TMP#/}/libbad.so.1" >"${TMP}/db/bad-1-1/files"
printf '\tlinux-vdso.so.1 (0x0)\n\tlibgood.so.1 => %s (0x0)\n\tlibbad.so.1 => %s (0x0)\n' \
  "${TMP}/libgood.so.1" "${TMP}/libbad.so.1" >"${TMP}/ldd.archr-launcher"
run 2>/dev/null; rc=$?
check "crashing lib: exit 0" "${rc}" "0"
check "crashing lib: only its owner reinstalled" "$(calls)" "pacman -S --noconfirm --overwrite * bad"
rm -rf "${TMP}/state"
# A good library that needs the bad one crashes too: only the bad one counts.
printf '\tlibbad.so.1 => %s (0x0)\n' "${TMP}/libbad.so.1" >"${TMP}/ldd.libuser.so.1"
cp "${TMP}/libbad.so.1" "${TMP}/libuser.so.1"
mkdir -p "${TMP}/db/user-1-1"
printf '%%NAME%%\nuser\n' >"${TMP}/db/user-1-1/desc"
printf '%%FILES%%\n%s\n' "${TMP#/}/libuser.so.1" >"${TMP}/db/user-1-1/files"
printf '\tlibuser.so.1 => %s (0x0)\n\tlibbad.so.1 => %s (0x0)\n' \
  "${TMP}/libuser.so.1" "${TMP}/libbad.so.1" >"${TMP}/ldd.archr-launcher"
run 2>/dev/null
check "a lib that needs the crashing one: left alone" "$(calls)" "pacman -S --noconfirm --overwrite * bad"
rm -rf "${TMP}/state"
# All of them load: a crash of the launcher itself reinstalls nothing.
printf '\tlibgood.so.1 => %s (0x0)\n' "${TMP}/libgood.so.1" >"${TMP}/ldd.archr-launcher"
run; rc=$?
check "all libs load: exit 0" "${rc}" "0"
check "all libs load: no pacman" "$(calls)" ""
rm -rf "${TMP}/state"

# archr-error-report asks for it when a library may be why the launcher
# ended, and only then.
printf '#!/bin/sh\necho "systemctl $*" >>"${FAKE}/calls"\n' >"${TMP}/bin/systemctl"
chmod +x "${TMP}/bin/systemctl"
for code in 127 132 135 139 1 143; do
  rm -f "${TMP}/calls"
  env PATH="${TMP}/bin:${PATH}" FAKE="${TMP}" timeout 20 \
    bash <(sed 's/^enabled()/enabled_real()/; /^case "\${1:-}" in/i enabled() { return 1; }' "${REPORT}") \
    launcher "${code}" >/dev/null 2>&1
  case "${code}" in 1 | 143) want=0 ;; *) want=1 ;; esac
  check "launcher exit ${code}: repair asked ${want} times" "$(calls | grep -c 'start archr-lib-repair.service')" "${want}"
done

# The unit and the hook.
check "unit runs the script" "$(grep -c '^ExecStart=/usr/bin/archr-lib-repair$' "${UNIT}" 2>/dev/null)" "1"
check "unit tries again (the network may come later)" "$(grep -cE '^(Restart=on-failure|RestartSec=65|StartLimitBurst=5)$' "${UNIT}" 2>/dev/null)" "3"
check "unit is oneshot" "$(grep -c '^Type=oneshot$' "${UNIT}" 2>/dev/null)" "1"
check "error-report starts it on 127, before the opt-out" \
  "$(awk '/^case "\$\{1:-\}" in/{c=1} c&&/archr-lib-repair/{print "hook"; exit} c&&/enabled \|\| exit 0/{print "late"; exit}' "${REPORT}")" "hook"

exit "${FAILED}"
