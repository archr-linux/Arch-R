#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)
#
# Host test for the passphrase wifictl writes into iwd profiles: iwd's
# settings parser (ell) reads "\" as an escape and drops leading spaces, so
# the value goes in escaped (iwd_escape) and saved-key reads it back
# (iwd_unescape). The expected strings are what ell's own escape_value()
# writes for the same input (checked against ell/settings.c of iwd 3.12).
#   bash projects/ArchR/packages/archr/tests/wifictl_passphrase_escape_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
WIFICTL="${HERE}/../sources/scripts/wifictl"
FAILED=0
eval "$(sed -n '/^iwd_escape() {/,/^}/p;/^iwd_unescape() {/,/^}/p' "${WIFICTL}")"

check() {
  local pw=$1 want=$2 got back
  got=$(iwd_escape "$pw")
  back=$(iwd_unescape "$got")
  if [ "$got" = "$want" ] && [ "$back" = "$pw" ]; then
    echo "ok   [$pw]"
  else
    echo "FAIL [$pw]: escaped '$got' (want '$want'), back '$back'"
    FAILED=1
  fi
}

check 'simples123' 'simples123'
check 'com espaço' 'com espaço'
check ' começa com espaço' '\scomeça com espaço'
check '  dois' '\s\sdois'
check 'barra\invertida' 'barra\\invertida'
check 'fim\' 'fim\\'
check '\\duas' '\\\\duas'
check '$dólar#e"aspas' '$dólar#e"aspas'
check "aspa'simples" "aspa'simples"
check $'tab\tmeio' $'tab\tmeio'
check $'\tcomeça' '\tcomeça'

# An escape iwd does not know is refused, as iwd refuses it.
if iwd_unescape 'a\qb' >/dev/null; then echo "FAIL unknown escape accepted"; FAILED=1; else echo "ok   unknown escape refused"; fi

# No passphrase is written raw: every Passphrase= line goes through iwd_escape.
if grep -nE 'Passphrase=' "${WIFICTL}" | grep -vE 'iwd_escape|grep|sed|^[0-9]+:[[:space:]]*#'; then
  echo "FAIL a raw passphrase write is left"; FAILED=1
else
  echo "ok   no raw passphrase write"
fi
grep -q 'KEY=$(iwd_unescape "${KEY}")' "${WIFICTL}" && echo "ok   saved-key unescapes" || { echo "FAIL saved-key does not unescape"; FAILED=1; }

bash -n "${WIFICTL}" && echo "ok   wifictl parses" || { echo "FAIL wifictl syntax"; FAILED=1; }
exit ${FAILED}
