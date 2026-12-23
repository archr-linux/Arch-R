#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 ArchR (https://github.com/archr-linux/Arch-R)
#
# start_archfiles.sh [DIR]
# Opens Arquivos alone (the launcher's system app, from Módulos): the two
# panes of Archer Player's file manager, no splash and no player home. With
# DIR (a folder): the focused pane opens on it. B at Locais goes back to the
# launcher.
#
# Arquivos' "executar" (F133, S16k): exit 43 runs the request the app wrote
# (run_request, /usr/lib/archr/run-request.sh), as start_archplayer.sh does.

# ARCHR_PROFILE, ARCHR_PLAYER_BIN and ARCHR_RUN_REQUEST_LIB exist for the
# test of this script (tools/arch-player/test_start_script.sh in the
# launcher's repo).
. "${ARCHR_PROFILE:-/etc/profile}"
set_kill set "archr-player"

export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/var/run/0-runtime-dir}"
# The daemon is wanted by sway.service; start it if it is not running yet
# (a program run from Arquivos may use the Mini-Player).
systemctl is-active -q archr-playerd || systemctl start archr-playerd

# RUN_REQUEST, MINI_OFF, EXIT_RUN and run_request.
. "${ARCHR_RUN_REQUEST_LIB:-/usr/lib/archr/run-request.sh}"
# A flag a killed run left behind (SIGKILL cannot be trapped) must not keep
# the Mini-Player off: nothing is running now.
rm -f "${MINI_OFF}"

ARGS=(--arquivos)
[ -n "${1}" ] && [ -d "${1}" ] && ARGS+=(--dir "${1}")

"${ARCHR_PLAYER_BIN:-/usr/bin/archr-player}" "${ARGS[@]}"
RET=$?
# The exit hotkey (set_kill) and a power off end it with a signal: closed
# by the user, not an error for the launcher.
case ${RET} in
  129|130|143) RET=0 ;;
  # Arquivos asked to run a script or a program (see the top).
  ${EXIT_RUN}) run_request; RET=0 ;;
esac
exit ${RET}
