#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 ArchR (https://github.com/archr-linux/Arch-R)
#
# /usr/lib/archr/run-request.sh: sourced (never run) by start_archplayer.sh
# and start_archfiles.sh, after XDG_RUNTIME_DIR is set.
#
# Arquivos' "executar" (F133, S16k): the app leaves with code 43 after
# writing a request, one line of JSON with two fixed keys, in a 0600 file in
# the runtime folder:
#   {"path":"<absolute path, \" and \\ escaped>","mini":true|false}
# run_request reads it without jq and without eval, checks the path is a
# regular file (not a link) that is a .sh or executable, runs it in its own
# folder (`bash -- FILE` or the binary: the path is one argument, never part
# of a shell string), and goes back to the launcher. With "mini":false the
# flag file archer-player-mini-off exists while the program runs (archr-osd's
# L3+R3 opens nothing); a trap removes it however the program ends.

RUN_REQUEST="${XDG_RUNTIME_DIR}/archer-player-run.json"
MINI_OFF="${XDG_RUNTIME_DIR}/archer-player-mini-off"
EXIT_RUN=43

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
