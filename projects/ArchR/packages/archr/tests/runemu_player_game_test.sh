#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026 ArchR (https://github.com/archr-linux/Arch-R)

# Host test for runemu.sh player_game_started: when a game starts, the Arch
# Player daemon is told (game_started), so Spotify pauses unless the player
# chose "Continuar tocando nos jogos". A console without the player, or a
# daemon that does not answer, never holds the game back.
#   bash projects/ArchR/packages/archr/tests/runemu_player_game_test.sh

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

eval "$(sed -n '/^function player_game_started() {/,/^}/p' "${RUNEMU}")"
type player_game_started >/dev/null 2>&1 || { echo "FAIL player_game_started is not in runemu.sh"; exit 1; }

BIN="${TMP}/bin"; mkdir -p "${BIN}"
cat > "${BIN}/archr-playerd" <<STUB
#!/bin/bash
printf '%s|%s\n' "\${XDG_RUNTIME_DIR:-}" "\$*" >> "${TMP}/calls"
[ -n "\${SLOW:-}" ] && sleep 5
exit 0
STUB
chmod +x "${BIN}/archr-playerd"

PATH="${BIN}:${PATH}" XDG_RUNTIME_DIR= player_game_started
check "the daemon hears game_started on its runtime dir" \
  "$(cat "${TMP}/calls" 2>/dev/null)" \
  '/var/run/0-runtime-dir|send {"id":1,"cmd":"game_started"}'

rm -f "${TMP}/calls"
start=${SECONDS}
PATH="${BIN}:${PATH}" SLOW=1 player_game_started
check "a daemon that does not answer holds the game back at most 1 s" \
  "$(( SECONDS - start <= 2 ))" "1"

start=${SECONDS}
PATH="/usr/bin:/bin" player_game_started; rc=$?
check "no player installed: nothing happens" "${rc}" "0"

exit "${FAILED}"
