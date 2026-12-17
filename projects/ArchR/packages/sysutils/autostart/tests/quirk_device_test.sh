#!/bin/bash
# profile.d/002-autostart: QUIRK_DEVICE without forking strings and sed must
# equal what "strings | echo | sed s#/#-#g" gave, for every model string.
#   bash projects/ArchR/packages/sysutils/autostart/tests/quirk_device_test.sh
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
PROFILE="$(dirname "${HERE}")/profile.d/002-autostart"
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
FAILED=0
old() { local q; q="$(strings "$1")"; echo ${q} | sed -e "s#[/]#-#g"; }
case_() {
  printf "$2" >"${TMP}/model"
  local want got
  want=$(old "${TMP}/model")
  got=$(ARCHR_DT_MODEL="${TMP}/model" bash -c ". '${PROFILE}'; printf '%s' \"\${QUIRK_DEVICE}\"")
  if [ "${got}" = "${want}" ]; then echo "ok   $1"; else echo "FAIL $1: got [${got}] want [${want}]"; FAILED=1; fi
}
case_ "RG43V PRO" 'AISLPC RG43V PRO\0'
case_ "RG43H PRO" 'AISLPC RG43H PRO\0'
case_ "RG52 MINI" 'AISLPC RG52 MINI\0'
case_ "R36S Soysauce" 'Game Console R36S Soysauce\0'
case_ "slash" 'Anbernic RG43V/Pro\0'
case_ "double space" 'Odroid  Go   Super\0'
case_ "no NUL" 'Powkiddy RGB10X'
case_ "trailing space" 'Game Console R36S \0'
exit "${FAILED}"
