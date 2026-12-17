#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 ArchR (https://github.com/archr-linux/Arch-R)
#
# start_archplayer.sh [FILE]
# Opens Archer Player. With FILE: it plays at once and the app opens straight
# on the music player (S08a) or the video player (S09a).
# gmu and mpv stay as they are (plan 4 switches the music and mplayer
# systems to this script).
#
# Arquivos' "executar" (F133, S16k): the app leaves with code 43 after
# writing a request, one line of JSON with two fixed keys, in a 0600 file in
# the runtime folder:
#   {"path":"<absolute path, \" and \\ escaped>","mini":true|false}
# This script reads it without jq and without eval, checks the path is a
# regular file (not a link) that is a .sh or executable, runs it in its own
# folder (`bash -- FILE` or the binary: the path is one argument, never part
# of a shell string), and goes back to the launcher. With "mini":false the
# flag file archer-player-mini-off exists while the program runs (archr-osd's
# L3+R3 opens nothing); a trap removes it however the program ends.

# ARCHR_PROFILE and ARCHR_PLAYER_BIN exist for the test of this script
# (tools/arch-player/test_start_script.sh in the launcher's repo).
. "${ARCHR_PROFILE:-/etc/profile}"
set_kill set "archr-player"

export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/var/run/0-runtime-dir}"
# The daemon is wanted by archr.target; start it if it is not running yet.
systemctl is-active -q archr-playerd || systemctl start archr-playerd

RUN_REQUEST="${XDG_RUNTIME_DIR}/archer-player-run.json"
MINI_OFF="${XDG_RUNTIME_DIR}/archer-player-mini-off"
EXIT_RUN=43
# A flag a killed run left behind (SIGKILL cannot be trapped) must not keep
# the Mini-Player off: nothing is running now.
rm -f "${MINI_OFF}"

# run_request: carries out the request of an exit 43; always returns, the
# caller goes back to the launcher whatever happened.
run_request() {
  local line path rest mini bs='\' q='"' dir
  # A link in its place is never followed (and goes away).
  if [ -L "${RUN_REQUEST}" ]; then rm -f "${RUN_REQUEST}"; return 0; fi
  [ -f "${RUN_REQUEST}" ] || return 0
  IFS= read -r line <"${RUN_REQUEST}"
  # Read once: whatever happens next, the request is never run twice.
  rm -f "${RUN_REQUEST}"
  case ${line} in
    '{"path":"'*'","mini":true}') mini=1; rest=${line#'{"path":"'}; path=${rest%'","mini":true}'} ;;
    '{"path":"'*'","mini":false}') mini=0; rest=${line#'{"path":"'}; path=${rest%'","mini":false}'} ;;
    *) return 0 ;;
  esac
  # Undo the two escapes (a placeholder keeps "\\\"" apart from "\\" + quote).
  path=${path//"${bs}${bs}"/$'\001'}
  path=${path//"${bs}${q}"/${q}}
  path=${path//$'\001'/${bs}}
  case ${path} in
    /*) ;;
    *) return 0 ;;
  esac
  case ${path} in
    *[[:cntrl:]]*) return 0 ;;
  esac
  [ -f "${path}" ] && [ ! -L "${path}" ] || return 0
  case ${path} in
    *.sh) ;;
    *) [ -x "${path}" ] || return 0 ;;
  esac
  dir=${path%/*}
  [ -n "${dir}" ] || dir=/
  if [ "${mini}" = 0 ]; then
    trap 'rm -f "${MINI_OFF}"' EXIT
    trap 'exit 129' HUP
    trap 'exit 130' INT
    trap 'exit 143' TERM
    : >"${MINI_OFF}"
  fi
  case ${path} in
    *.sh) ( cd "${dir}" && exec bash -- "${path}" ) ;;
    *) ( cd "${dir}" && exec "${path}" ) ;;
  esac
  rm -f "${MINI_OFF}" "${RUN_REQUEST}"
  return 0
}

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
