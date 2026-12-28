#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)
#
# Host test for archr-battery-reset: with the charger unplugged it unbinds
# the gauge's driver, sets BAT_CON in GG_STS keeping its other bits, clears
# DATA0-5, removes the learned capacity and powers off; with a charger, or
# on a console without an RK817, it changes nothing.
set -u
SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/sources/scripts/archr-battery-reset"
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
FAILED=0
check() {
  if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; FAILED=1; fi
}

setup() {
  rm -rf "${TMP:?}/w"
  W=${TMP}/w
  mkdir -p "${W}/i2c/1-0020" "${W}/ps/battery" "${W}/ps/usb" "${W}/drv" "${W}/bin" "${W}/learn" "${W}/regs"
  echo rk817 >"${W}/i2c/1-0020/name"
  echo Battery >"${W}/ps/battery/type"
  echo Discharging >"${W}/ps/battery/status"
  echo USB >"${W}/ps/usb/type"
  echo 0 >"${W}/ps/usb/online"
  ln -s /nonexistent "${W}/drv/rk817-charger"
  : >"${W}/drv/unbind"
  echo "fcc" >"${W}/learn/battery-learn"
  # Registers: one file per address; 0x57 starts with bits 0x0c set.
  echo 0x0c >"${W}/regs/0x57"
  for r in 0x9d 0x9e 0x9f 0xa0 0xa1 0xa2; do echo 0x5a >"${W}/regs/${r}"; done
  cat >"${W}/bin/i2cget" <<EOF
#!/bin/sh
[ "\$3" = 1 ] && [ "\$4" = 0x20 ] || exit 1
cat "${W}/regs/\$5"
EOF
  cat >"${W}/bin/i2cset" <<EOF
#!/bin/sh
[ "\$3" = 1 ] && [ "\$4" = 0x20 ] || exit 1
# the driver must be unbound before any write
[ -s "${W}/drv/unbind" ] || { echo "write before unbind" >>"${W}/errors"; exit 1; }
printf '0x%02x\n' "\$((\$6))" >"${W}/regs/\$5"
EOF
  cat >"${W}/bin/systemctl" <<EOF
#!/bin/sh
case "\$*" in *poweroff*) echo off >>"${W}/powered-off" ;; esac
EOF
  chmod +x "${W}/bin/"*
  export I2C="${W}/i2c" PS="${W}/ps" DRIVER="${W}/drv" LEARN="${W}/learn/battery-learn" CACHE="${W}/cache"
  export PATH="${W}/bin:${ORIG_PATH}"
}
ORIG_PATH=$PATH

# Available on an RK817, not without one.
setup
sh "${SCRIPT}" --available; check "available with an RK817" "$?" 0
echo rk809 >"${W}/i2c/1-0020/name"
sh "${SCRIPT}" --available; check "not available without an RK817" "$?" 1

# Charging is seen from the battery's status and from an online charger.
setup
sh "${SCRIPT}" --charging; check "unplugged is not charging" "$?" 1
echo Charging >"${W}/ps/battery/status"
sh "${SCRIPT}" --charging; check "battery Charging is charging" "$?" 0
echo Discharging >"${W}/ps/battery/status"; echo 1 >"${W}/ps/usb/online"
sh "${SCRIPT}" --charging; check "online USB charger is charging" "$?" 0

# A charger plugged in: exit 2, nothing written, no power-off.
setup
echo Charging >"${W}/ps/battery/status"
sh "${SCRIPT}" --run; check "run with a charger exits 2" "$?" 2
check "GG_STS untouched with a charger" "$(cat "${W}/regs/0x57")" 0x0c
check "no power-off with a charger" "$([ -e "${W}/powered-off" ] && echo yes || echo no)" no
check "learned capacity kept with a charger" "$([ -e "${W}/learn/battery-learn" ] && echo yes || echo no)" yes

# The reset itself.
setup
sh "${SCRIPT}" --run; check "run exits 0" "$?" 0
check "driver unbound by name" "$(cat "${W}/drv/unbind")" rk817-charger
check "BAT_CON set, other GG_STS bits kept" "$(cat "${W}/regs/0x57")" 0x1c
for r in 0x9d 0x9e 0x9f 0xa0 0xa1 0xa2; do
  check "${r} cleared" "$(cat "${W}/regs/${r}")" 0x00
done
check "learned capacity removed" "$([ -e "${W}/learn/battery-learn" ] && echo yes || echo no)" no
check "powered off" "$(cat "${W}/powered-off" 2>/dev/null)" off
check "no write before unbind" "$(cat "${W}/errors" 2>/dev/null)" ""
check "log keeps the registers from before" "$(grep -c 'before: 0x57=0x0c 0x9d=0x5a' "${W}/cache/archr-battery-reset.log")" 1

# No RK817: --run does nothing.
setup
echo rk809 >"${W}/i2c/1-0020/name"
sh "${SCRIPT}" --run; check "run without an RK817 exits 1" "$?" 1
check "no power-off without an RK817" "$([ -e "${W}/powered-off" ] && echo yes || echo no)" no

# Wrong argument.
setup
sh "${SCRIPT}" 2>/dev/null; check "no argument is a usage error" "$?" 64

exit "${FAILED}"
