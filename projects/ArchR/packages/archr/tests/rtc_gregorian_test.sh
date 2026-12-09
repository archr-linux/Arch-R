#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026 ArchR (https://github.com/archr-linux/Arch-R)
#
# Host test for archr-rtc-gregorian (#89): the kernel stopped counting a
# November 31st on the RK809/RK817, so the chip's value written by older
# kernels (2026-12-09 was written as 2026-11-29) is moved forward once.
#   bash projects/ArchR/packages/archr/tests/rtc_gregorian_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT="$(dirname "${HERE}")/sources/scripts/archr-rtc-gregorian"
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
FAILED=0
check() {
  if [ "$2" = "$3" ]; then echo "ok   $1"; else
    echo "FAIL $1"; echo "     got:      $2"; echo "     expected: $3"; FAILED=1; fi
}
if bash -n "${SCRIPT}"; then echo "ok   bash -n"; else echo "FAIL bash -n"; FAILED=1; fi

DAY=86400
NOW=1796814000                      # 2026-12-09 10:20 UTC
NEW_KERNEL="#1 SMP PREEMPT Wed Dec  9 11:00:00 UTC 2026"
OLD_KERNEL="#1 SMP PREEMPT Tue Dec  8 11:38:09 UTC 2026"

# run <name> <compatible> <rtc seconds> <last entry of the previous boot> <uname -v>
run() {
  local dir="${TMP}/$1"
  mkdir -p "${dir}/rtc"
  printf '%s\0' "$2" >"${dir}/compatible"
  printf '%s\n' "$3" >"${dir}/rtc/since_epoch"
  : >"${dir}/set"
  ARCHR_RTC_SYS="${dir}/rtc" \
  ARCHR_RTC_COMPATIBLE="${dir}/compatible" \
  ARCHR_RTC_MARKER="${dir}/marker" \
  ARCHR_RTC_LAST_SEEN="$4" \
  ARCHR_RTC_KERNEL="$5" \
  ARCHR_RTC_SET="echo >${dir}/set" \
    bash "${SCRIPT}" >/dev/null 2>&1
  echo "$?"
}
set_to() { tr -d ' \n' <"${TMP}/$1/set"; }
marked() { [ -e "${TMP}/$1/marker" ] && echo yes || echo no; }

# The chip holds the translated value: gregorian_to_rockchip() wrote
# 2026-12-09 as 2026-11-29 (11 days back, then one forward over Nov 31st).
rc=$(run behind rockchip,rk817 $((NOW - 10 * DAY)) $((NOW - 3600)) "${NEW_KERNEL}")
check "translated value: exit 0" "${rc}" 0
check "translated value: moved forward 10 days" "$(set_to behind)" "@${NOW}"
check "translated value: done once" "$(marked behind)" yes

# The RK809 too.
run rk809 rockchip,rk809 $((NOW - 10 * DAY)) $((NOW - 3600)) "${NEW_KERNEL}" >/dev/null
check "rk809: moved forward" "$(set_to rk809)" "@${NOW}"

# Another OS wrote the right time (or no time was lost): left as is.
run ahead rockchip,rk817 "${NOW}" $((NOW - 3600)) "${NEW_KERNEL}" >/dev/null
check "already gregorian: not touched" "$(set_to ahead)" ""
check "already gregorian: done once" "$(marked ahead)" yes

# An RK808 still counts November 31st in the kernel: nothing to move.
run rk808 rockchip,rk808 $((NOW - 10 * DAY)) $((NOW - 3600)) "${NEW_KERNEL}" >/dev/null
check "rk808: not touched" "$(set_to rk808)" ""
check "rk808: done once" "$(marked rk808)" yes

# The kernel running is still an old one: wait for the new one.
run old rockchip,rk817 $((NOW - 10 * DAY)) $((NOW - 3600)) "${OLD_KERNEL}" >/dev/null
check "old kernel: not touched" "$(set_to old)" ""
check "old kernel: tried again next boot" "$(marked old)" no

# No previous boot in the journal (a new card): nothing to compare.
run fresh rockchip,rk817 $((NOW - 10 * DAY)) "" "${NEW_KERNEL}" >/dev/null
check "no previous boot: not touched" "$(set_to fresh)" ""
check "no previous boot: done once" "$(marked fresh)" yes

# After December 11th the chip is in December too: 11 days.
DEC20=1797724800                    # 2026-12-20 00:00 UTC, written as 2026-12-09
run december rockchip,rk817 $((DEC20 - 11 * DAY)) $((DEC20 - 3600)) "${NEW_KERNEL}" >/dev/null
check "december: moved forward 11 days" "$(set_to december)" "@${DEC20}"

# In November the translation was 10 days.
NOV=1795046400                      # 2026-11-19 00:00 UTC
run november rockchip,rk817 $((NOV - 10 * DAY)) $((NOV - 3600)) "${NEW_KERNEL}" >/dev/null
check "november: moved forward 10 days" "$(set_to november)" "@${NOV}"

exit "${FAILED}"
