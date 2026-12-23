#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 ArchR (https://github.com/archr-linux/Arch-R)
#
# start_archplayer.sh [FILE]
# Opens Archer Player. With FILE: it plays at once and the app opens straight
# on the music player (S08a) or the video player (S09a).
#
# Arquivos' "executar" (F133, S16k): exit 43 runs the request the app wrote
# (run_request, /usr/lib/archr/run-request.sh).

# ARCHR_PROFILE and ARCHR_PLAYER_BIN exist for the test of this script
# (tools/arch-player/test_start_script.sh in the launcher's repo).
. "${ARCHR_PROFILE:-/etc/profile}"
set_kill set "archr-player"

export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/var/run/0-runtime-dir}"
# The daemon is wanted by sway.service; start it if it is not running yet.
systemctl is-active -q archr-playerd || systemctl start archr-playerd

# RUN_REQUEST, MINI_OFF, EXIT_RUN and run_request (ARCHR_RUN_REQUEST_LIB
# exists for the test of this script too).
. "${ARCHR_RUN_REQUEST_LIB:-/usr/lib/archr/run-request.sh}"
# A flag a killed run left behind (SIGKILL cannot be trapped) must not keep
# the Mini-Player off: nothing is running now.
rm -f "${MINI_OFF}"

ARGS=()
# The app sends the Load itself (it owns the video, as when a file is picked
# in its library) and opens on S08a or S09a.
[ -n "${1}" ] && [ -f "${1}" ] && ARGS=(--open "${1}")

"${ARCHR_PLAYER_BIN:-/usr/bin/archr-player}" "${ARGS[@]}"
RET=$?
# The exit hotkey (set_kill) and a power off end it with a signal: the
# player closed by the user, not an error for the launcher.
case ${RET} in
  129|130|143) RET=0 ;;
  # Arquivos asked to run a script or a program (see the top).
  ${EXIT_RUN}) run_request; RET=0 ;;
esac
exit ${RET}
