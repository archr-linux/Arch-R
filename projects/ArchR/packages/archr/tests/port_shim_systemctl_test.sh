#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026 ArchR (https://github.com/archr-linux/Arch-R)

# Host test for the ports' systemctl shim: starting, stopping or restarting
# EmulationStation (which ArchR does not have) or the launcher's own session
# (which holds the running port) succeeds without calling the real
# systemctl; every other call reaches it unchanged, with its exit code.
# runemu.sh puts the shim first on a port's PATH.
#   bash projects/ArchR/packages/archr/tests/port_shim_systemctl_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SHIM="${HERE}/../sources/port-shims/systemctl"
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
if sh -n "${SHIM}"; then echo "ok   sh -n"; else echo "FAIL sh -n"; FAILED=1; fi

cat >"${TMP}/real" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"$CALLS"
exit 5
EOF
chmod +x "${TMP}/real"
export ARCHR_REAL_SYSTEMCTL="${TMP}/real" CALLS="${TMP}/calls"

run() {
  : >"${CALLS}"
  sh "${SHIM}" "$@"
  echo "$?:$(cat "${CALLS}")"
}

check "restart emustation"            "$(run restart emustation)"                  "0:"
check "restart emustation.service"    "$(run restart emustation.service)"          "0:"
check "--no-block restart"            "$(run --no-block restart emulationstation)" "0:"
check "stop emulationstation.service" "$(run stop emulationstation.service)"       "0:"
check "start emustation"              "$(run start emustation)"                    "0:"
check "status passes through"         "$(run status emustation)"                   "5:status emustation"
check "is-active passes through"      "$(run is-active emustation)"                "5:is-active emustation"
check "other unit passes through"     "$(run restart input)"                       "5:restart input"
check "mixed units pass through"      "$(run restart emustation input)"            "5:restart input"
check "stop archr-launcher-session"   "$(run stop archr-launcher-session)"         "0:"
check "stop ...session.service"       "$(run stop archr-launcher-session.service)" "0:"
check "restart ...session"            "$(run restart archr-launcher-session)"      "0:"
check "kill ...session"               "$(run kill -s TERM archr-launcher-session)" "0:"
check "disable --now ...session"      "$(run disable --now archr-launcher-session)" "0:"
check "the launcher is left out of a list" \
  "$(run stop archr-launcher-session archr-playerd smbd)" "5:stop archr-playerd smbd"
check "options stay with the list"    "$(run --no-block stop smbd archr-launcher-session)" "5:--no-block stop smbd"
check "is-active ...session passes"   "$(run is-active archr-launcher-session)"    "5:is-active archr-launcher-session"
check "no arguments pass through"     "$(run)"                                     "5:"

line=$(grep -n 'export PATH="/usr/lib/archr/port-shims:${PATH}"' "${RUNEMU}" | cut -d: -f1)
ports=$(grep -n '^      "ports")' "${RUNEMU}" | cut -d: -f1)
check "runemu puts the shim on the ports' PATH" \
  "$([ -n "${line}" ] && [ -n "${ports}" ] && [ "${line}" -gt "${ports}" ] && [ $((line - ports)) -lt 8 ] && echo yes)" yes

# PortMaster's control.txt reads /etc/profile again, which sets PATH anew:
# the shim was lost there and NFSMW still stopped the launcher it ran in.
PROFILE="${HERE}/../profile.d/102-port-shims"
after() {
  env -u ARCHR_PORT_SHIMS "$@" sh -c '
    PATH="/usr/bin:/usr/sbin"
    [ -f "$0" ] && . "$0"
    [ -f "$0" ] && . "$0"
    echo "$PATH"' "${PROFILE}"
}
check "a port that reads the profile again keeps the shims first, once" \
  "$(after ARCHR_PORT_SHIMS=1)" "/usr/lib/archr/port-shims:/usr/bin:/usr/sbin"
check "outside a port the profile adds nothing" "$(after)" "/usr/bin:/usr/sbin"
check "runemu marks the port for the profile" \
  "$(sed -n "$((line + 1))p" "${RUNEMU}" | tr -d ' ')" "exportARCHR_PORT_SHIMS=1#profile.d/102-port-shimsputsthemback"

exit "${FAILED}"
