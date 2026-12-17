#!/bin/bash
# get_setting in one awk pass must answer exactly what the old one did
# (config_value per candidate key, first non-empty, then global.KEY).
#   bash projects/ArchR/packages/archr/tests/get_setting_test.sh
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
FUNCS="$(dirname "${HERE}")/profile.d/001-functions"
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
FAILED=0
cat >"${TMP}/system.cfg" <<'CFG'
system.kblayout=br
system.kbvariant=
global.ratio=4/3
snes.ratio=16/9
snes["Super Mario World (USA).sfc"].ratio=core
snes.shader=
global.shader=crt
system.language=pt_BR
language=en_US
gba.integerscale=1
gba.integerscale=0
dup.key=first
weird[x].k=v
global.emptyglobal=
CFG
old_get_setting() {
  old_cv() { KEY="${1}=" awk 'BEGIN { key = ENVIRON["KEY"] }
    index($0, key) == 1 { print substr($0, length(key) + 1); exit }' "${J_CONF}"; }
  local value key keys=()
  [ -n "${2:-}" ] && [ -n "${3:-}" ] && keys+=("${2}[\"${3}\"].${1}")
  [ -n "${2:-}" ] && keys+=("${2}.${1}")
  keys+=("system.${1}" "${1}")
  for key in "${keys[@]}"; do
    value=$(old_cv "${key}")
    if [ -n "${value}" ]; then echo "${value}"; return; fi
  done
  old_cv "global.${1}"
}
run_case() {
  local want got
  want=$(J_CONF="${TMP}/system.cfg"; old_get_setting "$@"; echo "|")
  got=$(J_CONF="${TMP}/system.cfg" bash -c '. "$0" 2>/dev/null; J_CONF="$1"; shift; get_setting "$@"; echo "|"' \
    "${FUNCS}" "${TMP}/system.cfg" "$@")
  if [ "${got}" = "${want}" ]; then echo "ok   get_setting $*"; else
    echo "FAIL get_setting $*: got [${got}] want [${want}]"; FAILED=1; fi
}
run_case kblayout
run_case kbvariant
run_case ratio snes
run_case ratio snes "Super Mario World (USA).sfc"
run_case ratio gba
run_case shader snes
run_case language
run_case integerscale gba
run_case key dup
run_case missing
run_case missing snes rom
run_case emptyglobal
run_case k weird
# One awk per lookup, whatever the number of candidate keys.
mkdir -p "${TMP}/bin"
printf '#!/bin/sh
echo x >>"%s/awk-calls"
exec %s "$@"
' "${TMP}" "$(command -v awk)" >"${TMP}/bin/awk"
chmod +x "${TMP}/bin/awk"
bash -c '. "$0" 2>/dev/null; J_CONF="$1"; PATH="$2:$PATH"; get_setting missing snes rom >/dev/null' "${FUNCS}" "${TMP}/system.cfg" "${TMP}/bin"
calls=$(wc -l <"${TMP}/awk-calls" 2>/dev/null || echo 0)
if [ "${calls}" -le 1 ]; then echo "ok   one awk for a missing key (${calls})"; else echo "FAIL one awk for a missing key: ${calls}"; FAILED=1; fi
exit "${FAILED}"
