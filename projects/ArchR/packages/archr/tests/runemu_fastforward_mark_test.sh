#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2025-present ArchR (https://github.com/archr-linux/Arch-R)
#
# Host test for the fast-forward mark around a game. RetroArch and the
# standalones with a fast-forward keep /run/archr/fastforward while it is on
# (archr-perf-probe leaves those seconds out); runemu.sh removes it before
# the emulator starts and after it ends, whatever the emulator, so one killed
# with -9 while fast-forwarding spoils no measure. Each standalone's patch
# writes the same file the probe reads.
#   bash projects/ArchR/packages/archr/tests/runemu_fastforward_mark_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
PKG=$(dirname "${HERE}")
RUNEMU="${PKG}/sources/scripts/runemu.sh"
PROBE="${PKG}/sources/scripts/archr-perf-probe"
EMUS=$(cd "${PKG}/../emulators/standalone" && pwd)
FAILED=0

check() {
  if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; FAILED=1; fi
}
T=$(mktemp -d)
trap 'rm -rf "${T}"' EXIT
MARK="${T}/run/archr/fastforward"

# The launch, from the mark's first removal to the one after the game.
block=$(awk '/^FASTFORWARD_MARK=\/run\/archr\/fastforward$/ { on = 1 }
  on { print }
  on && /^rm -f "\$\{FASTFORWARD_MARK\}"$/ && ++n == 2 { exit }' "${RUNEMU}")
check "the launch block is there" '[ -n "${block}" ]'
check "removed before and after the game" '[ "$(grep -c "^rm -f \"\${FASTFORWARD_MARK}\"$" <<<"${block}")" = 2 ]'
check "every emulator runs between" 'grep -q "eval nice -n -19 \${RUNTHIS} &>>\${OUTPUT_LOG}" <<<"${block}"'
check "a shell-script ROM too" 'grep -q "\"\${ROMNAME}\" &>>\${OUTPUT_LOG}" <<<"${block}"'
check "the probe reads the same file" 'grep -q "^FASTFORWARD=\${ARCHR_FASTFORWARD_MARK:-/run/archr/fastforward}$" "${PROBE}"'

# A standalone's start script that fast-forwards and is killed with -9 (the
# exit hotkey): it notes whether a mark was there when it started.
cat >"${T}/start_fake.sh" <<EOF
#!/bin/bash
if [ -e "${MARK}" ]; then echo stale >"${T}/seen"; else echo clean >"${T}/seen"; fi
mkdir -p "${T}/run/archr" && : >"${MARK}"
kill -9 \$\$
EOF
chmod +x "${T}/start_fake.sh"

run_block() {
  (
    VERBOSE=false OUTPUT_LOG="${T}/exec.log" MEASURE=0 PLATFORM=psp
    ROMNAME=/storage/roms/psp/game.iso RUNTHIS="${T}/start_fake.sh"
    log() { :; }
    nice() { shift 2; "$@"; }
    eval "$(sed "s#/run/archr/fastforward#${MARK}#" <<<"${block}")"
    echo "${ret_error}"
  )
}
ret=$(run_block)
check "killed while fast-forwarding: the emulator saw no mark" '[ "$(cat "${T}/seen")" = clean ]'
check "killed while fast-forwarding: the mark is gone" '[ ! -e "${MARK}" ]'
check "killed while fast-forwarding: its exit kept (137)" '[ "${ret}" = 137 ]'
mkdir -p "${T}/run/archr" && : >"${MARK}"
run_block >/dev/null
check "a stale mark is gone before the emulator starts" '[ "$(cat "${T}/seen")" = clean ]'
check "and after it ends" '[ ! -e "${MARK}" ]'

# Each standalone with a fast-forward carries its patch (where the device
# builds it), on the same file, created without blocking and removed.
for p in ppsspp-arch/patches/017-archr-fastforward-mark.patch \
         archer3000/patches/1000-archr-fastforward-mark.patch \
         flycast-sa/patches/004-archr-fastforward-mark.patch \
         archerfly/patches/1000-archr-fastforward-mark.patch \
         mupen64plus-arch/mupen64plus-arch-core/patches/001-archr-fastforward-mark.patch \
         melonds-sa/patches/004-archr-fastforward-mark.patch \
         dsperate-arch/patches/002-archr-fastforward-mark.patch \
         mednafen/patches/0002-archr-fastforward-mark.patch; do
  pkg_dir="${EMUS}/${p%%/patches/*}"
  [ -d "${pkg_dir}" ] || { echo "skip ${p%%/*} (not in this builder)"; continue; }
  f="${EMUS}/${p}"
  check "${p%%/*}: patch present" '[ -f "${f}" ]'
  [ -f "${f}" ] || continue
  check "${p%%/*}: creates the mark" 'grep -q "^+.*open(\"/run/archr/fastforward\", O_WRONLY | O_CREAT | O_CLOEXEC, 0644)" "${f}"'
  check "${p%%/*}: removes it" 'grep -q "^+.*unlink(\"/run/archr/fastforward\")" "${f}"'
  check "${p%%/*}: clears it on the way out" '[ "$(grep -cE "^\+.*[Ff]ast[Ff]orward_?[Mm]ark\((false|0)\)" "${f}")" -ge 1 ]'
  check "${p%%/*}: only a change touches the file" 'grep -qE "^\+.*if ?\(?(on == marked|marked.load\(std::memory_order_relaxed\) == on)" "${f}"'
done

bash -n "${RUNEMU}" && echo "ok   runemu.sh parses" || { echo "FAIL runemu.sh syntax"; FAILED=1; }
exit ${FAILED}
