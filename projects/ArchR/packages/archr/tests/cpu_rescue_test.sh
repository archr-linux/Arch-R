#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2027-present ArchR (https://github.com/archr-linux/Arch-R)
# Host test for archr-cpu-rescue (1296 MHz after repeated kernel crashes):
#   bash projects/ArchR/packages/archr/tests/cpu_rescue_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
PKG=$(dirname "${HERE}")
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
FAILED=0
check() {
  if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; FAILED=1; fi
}
mkdir -p "${TMP}/bin"
cat >"${TMP}/profile" <<'P'
get_setting() { sed -n "s/^$1=//p" "${ARCHR_RESCUE_ROOT}/system.cfg"; }
P
cat >"${TMP}/bin/archr-perf-limits" <<'P'
#!/bin/bash
echo "$*" >>"${ARCHR_RESCUE_ROOT}/limits"
echo "system.cpu.max_khz=$2" >>"${ARCHR_RESCUE_ROOT}/system.cfg"
P
printf '#!/bin/bash\necho "$*" >>"${ARCHR_RESCUE_ROOT}/toast"\n' >"${TMP}/bin/archr-toast"
chmod 755 "${TMP}/bin/"*

N=0 T=0
fresh() { # frequencies, settings
  ROOT="${TMP}/$((N += 1))"
  CPU="${ROOT}/sys/devices/system/cpu/cpufreq/policy0"
  mkdir -p "${ROOT}/sys/fs/pstore" "${CPU}" "${ROOT}/storage/.config"
  echo "$1" >"${CPU}/scaling_available_frequencies"
  printf '%s\n' "system.language=pt_BR" "${2:-}" >"${ROOT}/system.cfg"
  touch "${ROOT}/limits" "${ROOT}/toast"
}
# As seen on a G80CA: the RAM loses bits over the reset, so a record comes
# as "*.enc.z" that does not decompress, or not at all, and an old one
# reads a little different at each boot.
boot() { # a letter per boot: p a new panic, c one only the console kept, o an old record, r a reset, - a clean boot
  local b rec con
  rec="${ROOT}/sys/fs/pstore/dmesg-ramoops-0.enc.z" con="${ROOT}/sys/fs/pstore/console-ramoops-0"
  for b in $(sed 's/./& /g' <<<"$1"); do
    echo '[   36.9] systemd-shutdown: Rebooting.' >"${con}"
    case "${b}" in
      p) head -c $((14000 + (T += 1))) /dev/urandom >"${rec}"; touch -d "@$((1798800000 + T * 60))" "${rec}"
         echo '[   36&91764] Kernel panic - not syncing; sysrq triggered craqh' >"${con}" ;;
      c) rm -f "${rec}"; echo '[   36&91764] Kernel panic - not syncing; sysrq triggered craqh' >"${con}" ;;
      o) was=$(stat -c %Y "${rec}"); head -c 8 /dev/urandom | dd of="${rec}" bs=1 seek=$((RANDOM % 14000)) conv=notrunc status=none; touch -d "@${was}" "${rec}" ;;
      r) echo '[   99.1] last words' >"${con}" ;;
      -) rm -f "${rec}" ;;
    esac
    ARCHR_RESCUE_ROOT="${ROOT}" ARCHR_RESCUE_PROFILE="${TMP}/profile" PATH="${TMP}/bin:${PATH}" \
      bash "${PKG}/sources/scripts/archr-cpu-rescue" >>"${ROOT}/log" 2>&1
  done
  echo "$(wc -l <"${ROOT}/limits") $(wc -l <"${ROOT}/toast")"
}
RK3326="600000 816000 1008000 1200000 1296000 1416000"

fresh "${RK3326}"; check "two crashes: nothing" "$(boot pp)" "0 0"
check "the third drops it, with one notice" "$(boot p)" "1 1"
check "... to 1296 MHz" "$(cat "${ROOT}/limits")" "cpu 1296000"
check "... and says so" "$(grep -c '1296 MHz.*travou 3 vezes' "${ROOT}/toast")" 1
check "more crashes at 1296: nothing else to do" "$(boot pppp)" "1 1"
fresh "${RK3326}"; check "one old record is one crash" "$(boot poooooo)" "0 0"
fresh "${RK3326}"; check "crashes far apart do not add up" "$(boot p---------p---------p---------)" "0 0"
fresh "${RK3326}"; check "good boots between them do" "$(boot p--p--p)" "1 1"
fresh "${RK3326}"; boot ppp >/dev/null; echo system.language=pt_BR >"${ROOT}/system.cfg"
check "taken back by the user, two more do not drop it" "$(boot -pp)" "1 1"
check "... a third does" "$(boot p)" "2 2"
fresh "${RK3326}" system.cpu.max_khz=1200000; check "a lower choice stays" "$(boot ppp) $(grep -c max_khz "${ROOT}/system.cfg")" "0 0 1"
fresh "${RK3326}" system.cpu.max_khz=1416000; check "a higher choice drops" "$(boot ppp)" "1 1"
# The performance module puts its own saved ceiling back as it starts.
page() { PAGE="${ROOT}/storage/.config/archr-launcher/module-settings/desempenho.json"; mkdir -p "${PAGE%/*}"; echo "$1" >"${PAGE}"; }
fresh "${RK3326}" system.cpu.max_khz=1416000; page '{"cpu_max":"1416000","gpu_max":"0"}'; boot pp >/dev/null
check "the module's page is left alone before" "$(jq -c . "${PAGE}")" '{"cpu_max":"1416000","gpu_max":"0"}'
boot p >/dev/null
check "the module's page shows the new ceiling" "$(jq -c . "${PAGE}")" '{"cpu_max":"1296000","gpu_max":"0"}'
check "... and nothing is left beside it" "$(ls -A "${PAGE%/*}")" desempenho.json
fresh "${RK3326}"; page 'not json'
check "a broken page: the CPU drops all the same" "$(boot ppp) $(cat "${PAGE}") $(ls -A "${PAGE%/*}")" "1 1 not json desempenho.json"
fresh "408000 1200000 1416000 2016000"; check "a CPU without the step (RK3562)" "$(boot pppp)" "0 0"
fresh "600000 1296000"; check "a CPU that stops at it already" "$(boot pppp)" "0 0"
fresh "${RK3326}"
check "a reset without a crash record does not count" "$(boot rrrr)" "0 0"
fresh "${RK3326}"; check "a crash only the console kept counts" "$(boot pcp)" "1 1"
fresh "${RK3326}"; check "... once" "$(boot c-----)" "0 0"
fresh "${RK3326}"; boot - >/dev/null; check "the first boot says nothing" "$(cat "${ROOT}/log")" ""
for l in pt_BR en_US es_ES ru_RU de_DE zh_CN; do fresh "${RK3326}"; echo "system.language=${l}" >"${ROOT}/system.cfg"; boot ppp >/dev/null; cat "${ROOT}/toast"; done >"${TMP}/all"
check "six languages" "$(sort -u "${TMP}/all" | wc -l)" 6
check "the unit runs it" "$(grep -c '^ExecStart=/usr/bin/archr-cpu-rescue$' "${PKG}/sources/systemd/archr-cpu-rescue.service")" 1
check "the package turns it on" "$(grep -c 'multi-user.target.wants/archr-cpu-rescue.service$' "${PKG}/package.mk")" 1
check "the script can run" "$([ -x "${PKG}/sources/scripts/archr-cpu-rescue" ] && echo yes)" yes
exit "${FAILED}"
