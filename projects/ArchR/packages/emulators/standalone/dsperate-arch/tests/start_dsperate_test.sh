#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)
#
# Host test for start_dsperate.sh's changes to the user's dsperate.ini:
# [video] state_layout (DSperate issue #53) and [paths] cheats (#94) are
# added once to a config that lacks them, and a value the user set stays.
# Runs the real script with its fixed paths moved into a scratch folder
# and a stub dsperate.
#   bash projects/ArchR/packages/emulators/standalone/dsperate-arch/tests/start_dsperate_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
PKG=$(dirname "${HERE}")
TMP=$(mktemp -d)
trap '[ -n "${KEEP:-}" ] || rm -rf "${TMP}"' EXIT
FAILED=0
fail() { echo "FAIL: $1"; FAILED=1; }
expect() { [ "$2" = "$3" ] || fail "$1: got '$3', expected '$2'"; }

mkdir -p "${TMP}/bin" "${TMP}/default"
cp "${PKG}/config/dsperate.ini" "${TMP}/default/"
printf '#!/bin/sh\n[ "$DS_AUDIO_SDL" = 1 ]\n' >"${TMP}/bin/dsperate"
chmod +x "${TMP}/bin/dsperate"
cat >"${TMP}/profile" <<PROFILE
set_kill() { :; }
PATH="${TMP}/bin:\${PATH}"
PROFILE
sed -e "s#^\. /etc/profile#. ${TMP}/profile#" \
    -e "s#/usr/config/dsperate#${TMP}/default#g" \
    -e "s#/storage/.config/dsperate#${TMP}/conf#g" \
    -e "s#/storage/.cache#${TMP}/cache#g" \
    -e "s#/storage/roms#${TMP}/roms#g" \
    -e "s#/sys/class/input#${TMP}/input#g" \
    -e "s#^export HOME=/storage#export HOME=${TMP}#" \
    "${PKG}/scripts/start_dsperate.sh" >"${TMP}/start.sh"
bash -n "${TMP}/start.sh" || fail "start_dsperate.sh syntax"
INI="${TMP}/conf/dsperate.ini"

run() { DS_AUDIO_SDL= bash "${TMP}/start.sh" "${TMP}/roms/nds/Game.nds" >/dev/null 2>&1 || fail "start_dsperate.sh exited with $?"; }
# key SECTION KEY: the active values of KEY in [SECTION], one per line.
key() {
  awk -v want="$1" -v k="$2" '
    /^[ \t]*\[/ { s = $0; sub(/^[ \t]*\[[ \t]*/, "", s); sub(/[ \t]*\].*/, "", s); inp = (s == want); next }
    inp && $0 ~ "^[ \t]*" k "[ \t]*=" { v = $0; sub(/^[^=]*=[ \t]*/, "", v); sub(/[ \t]*$/, "", v); print v }
  ' "${INI}"
}
fresh() { rm -rf "${TMP}/conf"; mkdir -p "${TMP}/conf"; cat >"${INI}"; }

# A new install gets the shipped file, which already says false.
rm -rf "${TMP}/conf"
run
expect "new install: state_layout" "false" "$(key video state_layout)"
expect "new install: cheats as shipped" "/storage/roms/cheats/nds/usrcheat.dat" "$(key paths cheats)"

# A config from before, with a [video] section: the key joins it, the
# rest stays.
fresh <<'EOF'
[paths]
states = /x/states

[video]
layout = horizontal
screen = bottom

[emu]
save_file = dsv
EOF
run
expect "old config: state_layout added" "false" "$(key video state_layout)"
expect "old config: layout kept" "horizontal" "$(key video layout)"
expect "old config: screen kept" "bottom" "$(key video screen)"
expect "old config: emu kept" "dsv" "$(key emu save_file)"
expect "old config: not added elsewhere" "" "$(key emu state_layout)"
# A second start adds nothing more.
before=$(cat "${INI}")
run
expect "second start: file unchanged" "${before}" "$(cat "${INI}")"

# No [video] section yet: one is made.
fresh <<'EOF'
[paths]
cheats = /mine/usrcheat.dat
EOF
run
expect "no video section: state_layout added" "false" "$(key video state_layout)"
expect "no video section: one [video]" "1" "$(grep -c '^\[video\]' "${INI}")"
expect "cheats the user set stays" "/mine/usrcheat.dat" "$(key paths cheats)"

# The user's own value stays, whichever it is.
fresh <<'EOF'
[video]
state_layout = true
layout = single
EOF
run
expect "user's true kept" "true" "$(key video state_layout)"
expect "user's true: one line" "1" "$(grep -c 'state_layout' "${INI}")"

# A commented example is not a value: the key is added.
fresh <<'EOF'
[video]
# state_layout = true
EOF
run
expect "commented key: added" "false" "$(key video state_layout)"

# A key left empty is filled in place.
fresh <<'EOF'
[video]
state_layout =
layout = pip
EOF
run
expect "empty key: filled" "false" "$(key video state_layout)"
expect "empty key: one line" "1" "$(grep -c '^state_layout' "${INI}")"

# A symlinked dsperate.ini is edited where it points.
fresh <<'EOF'
[video]
layout = vertical
EOF
mv "${INI}" "${TMP}/real.ini"
ln -s "${TMP}/real.ini" "${INI}"
run
[ -L "${INI}" ] || fail "symlink: replaced by a file"
expect "symlink: target gains the key" "1" "$(grep -c '^state_layout = false' "${TMP}/real.ini")"

[ "${FAILED}" = 0 ] && echo "start_dsperate_test: all passed"
exit "${FAILED}"
