#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026 ArchR (https://github.com/archr-linux/Arch-R)
#
# Host test for archr-seatd-check (sway's ExecStartPre: a port that removed
# /run/seatd.sock left sway failing at every restart; seatd starts again),
# against a fake systemctl and a socket in a temporary folder. Also: the
# sway drop-in that runs it.
#   bash projects/ArchR/packages/archr/tests/seatd_check_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT="${HERE}/../sources/scripts/archr-seatd-check"
PKG="${HERE}/../package.mk"
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
FAILED=0
check() {
  if [ "$2" = "$3" ]; then echo "ok   $1"; else
    echo "FAIL $1"; echo "     got:      $2"; echo "     expected: $3"; FAILED=1
  fi
}

sh -n "${SCRIPT}" && echo "ok   sh -n" || { echo "FAIL sh -n"; FAILED=1; }

mksock() { python3 -I -c 'import socket,sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$1"; }

# Fake systemctl: logs its arguments; makes the socket when MAKE_SOCK=1.
mkdir -p "${TMP}/bin"
cat >"${TMP}/bin/systemctl" <<EOF
#!/bin/bash
echo "\$*" >>"${TMP}/calls"
[ "\${MAKE_SOCK:-0}" = 1 ] && python3 -I -c 'import socket,sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "\${SEATD_SOCK}"
exit 0
EOF
chmod +x "${TMP}/bin/systemctl"

run() {
  rm -f "${TMP}/calls"
  PATH="${TMP}/bin:${PATH}" SEATD_SOCK="${TMP}/seatd.sock" SEATD_WAIT=2 "$@" sh "${SCRIPT}" 2>"${TMP}/err"
}

# 1. The socket is there: nothing to do.
mksock "${TMP}/seatd.sock"
run env; rc=$?
check "socket there: exit 0" "${rc}" 0
check "socket there: systemctl not called" "$(cat "${TMP}/calls" 2>/dev/null)" ""
rm -f "${TMP}/seatd.sock"

# 2. The socket is gone: seatd starts again and the socket is back.
run env MAKE_SOCK=1; rc=$?
check "socket gone: exit 0 once seatd is back" "${rc}" 0
check "socket gone: seatd restarted" "$(cat "${TMP}/calls" 2>/dev/null)" "restart seatd.service"
check "socket gone: says so" "$(grep -c 'starting seatd again' "${TMP}/err")" 1
check "socket gone: socket back" "$([ -S "${TMP}/seatd.sock" ] && echo yes)" yes
rm -f "${TMP}/seatd.sock"

# 3. seatd does not come back: exit 1 (the drop-in ignores it, sway retries).
run env MAKE_SOCK=0; rc=$?
check "seatd stays down: exit 1" "${rc}" 1

# 4. The sway drop-in runs it before sway, without failing the start.
check "sway drop-in" "$(grep -c 'ExecStartPre=-/usr/bin/archr-seatd-check' "${PKG}")" 1
check "drop-in path" "$(grep -c 'sway.service.d/20-seatd.conf' "${PKG}")" 1

exit "${FAILED}"
