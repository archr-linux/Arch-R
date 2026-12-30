#!/bin/bash
# Host test for archr-ddr-speed: the speeds a board offers, the saved
# choice applied at once, the boot guard (two unconfirmed boots drop one
# step), a switch the kernel refuses, the 786 MHz test and the rule of one
# change at a time, with a fake sysfs and a fake memtester.
#   bash projects/ArchR/packages/archr/tests/ddr_speed_test.sh
set -u
HERE=$(cd "$(dirname "$0")/.." && pwd)
SCRIPT=${HERE}/sources/scripts/archr-ddr-speed
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
FAILED=0
fail() { echo "FAIL: $1"; FAILED=1; }
expect() { [ "$2" = "$3" ] && echo "ok   $1" || fail "$1: got '$3', expected '$2'"; }
has() { case "$3" in *"$2"*) echo "ok   $1" ;; *) fail "$1: '$2' not in '$3'" ;; esac; }

R=${TMP}/root
export ARCHR_DDR_ROOT=${R}
export ARCHR_DDR_CONFIRM_S=0 ARCHR_DDR_SWITCH_S=1
export ARCHR_DDR_PROFILE=${TMP}/profile
export ARCHR_DDR_TOAST=${TMP}/toast
export ARCHR_DDR_KERNEL=${TMP}/kernel
export ARCHR_DDR_MEMTESTER=${TMP}/memtester
CFG=${TMP}/system.cfg

cat >"${ARCHR_DDR_PROFILE}" <<EOF
get_setting() { sed -n "s/^\$1=//p" "${CFG}"; }
set_setting() { grep -v "^\$1=" "${CFG}" >"${CFG}.new"; echo "\$1=\$2" >>"${CFG}.new"; mv "${CFG}.new" "${CFG}"; }
del_setting() { grep -v "^\$1=" "${CFG}" >"${CFG}.new"; mv "${CFG}.new" "${CFG}"; }
EOF
printf '#!/bin/sh\necho "$*" >>"%s"\n' "${TMP}/toasts" >"${ARCHR_DDR_TOAST}"
# The kernel: the DDR goes where the cap is, unless told to refuse a rate.
cat >"${ARCHR_DDR_KERNEL}" <<EOF
#!/bin/sh
[ -e "${TMP}/refuse-\$1" ] && exit 0
echo "\$1000000" >"${R}/sys/class/devfreq/dmc/cur_freq"
EOF
cat >"${ARCHR_DDR_MEMTESTER}" <<EOF
#!/bin/sh
echo "memtester \$*" >>"${TMP}/memtester.calls"
[ -e "${TMP}/memtester-fails" ] && exit 2
exit 0
EOF
chmod +x "${ARCHR_DDR_TOAST}" "${ARCHR_DDR_KERNEL}" "${ARCHR_DDR_MEMTESTER}"

board() { # compatible model ddr_type
  rm -rf "${R}"
  mkdir -p "${R}/sys/module/px30_dmc/parameters" "${R}/sys/class/devfreq/dmc" \
    "${R}/proc/device-tree" "${R}/storage/.config"
  echo 528 >"${R}/sys/module/px30_dmc/parameters/max_mhz"
  echo "$3" >"${R}/sys/module/px30_dmc/parameters/ddr_type"
  echo "450000000 528000000 666000000 786000000" >"${R}/sys/class/devfreq/dmc/available_frequencies"
  echo 528000000 >"${R}/sys/class/devfreq/dmc/cur_freq"
  printf '%s\0rockchip,rk3326\0' "$1" >"${R}/proc/device-tree/compatible"
  printf '%s\0' "$2" >"${R}/proc/device-tree/model"
  printf 'MemTotal: 1006000 kB\nMemAvailable: 640000 kB\n' >"${R}/proc/meminfo"
  : >"${CFG}"
  rm -f "${TMP}"/toasts "${TMP}"/refuse-* "${TMP}/memtester-fails" "${TMP}/memtester.calls"
}
run() { bash "${SCRIPT}" "$@" 2>/dev/null | tail -n 1; }
cap() { cat "${R}/sys/module/px30_dmc/parameters/max_mhz"; }
cur() { echo $(($(cat "${R}/sys/class/devfreq/dmc/cur_freq") / 1000000)); }
setting() { sed -n 's/^system.ddr.mhz=//p' "${CFG}"; }
S=${R}/storage/.config/archr-ddr

# --- the speeds a board offers ---
board gameconsole,eeclone "R36S Clone" lpddr3
has "a clone has no 786" '"levels":[450,528,666]' "$(run status)"
board "gameconsole,r36s" "Game Console R36S" ddr3
has "DDR3 has no 786 (DDR3-1333 is out of spec)" '"levels":[450,528,666]' "$(run status)"
board "gameconsole,r36s" "R36S Clone" lpddr3
has "a model named clone has no 786" '"levels":[450,528,666]' "$(run status)"
board "gameconsole,soysauce" "Game Console R36S Soysauce" lpddr3
has "Soy Sauce on LPDDR3 has 786" '"levels":[450,528,666,786]' "$(run status)"
has "the type is reported" '"ddr_type":"lpddr3"' "$(run status)"
board "gameconsole,r36s" "Game Console R36S" lpddr3
has "an original R36S on LPDDR3 has 786" '"levels":[450,528,666,786]' "$(run status)"

# --- boot: the default and the guard ---
board "gameconsole,r36s" "Game Console R36S" lpddr3
run >/dev/null
expect "boot lifts the cap to 666 by default" 666 "$(cap)"
expect "devfreq follows" 666 "$(cur)"
expect "a boot that got there is confirmed" "" "$(ls "${S}/pending" 2>/dev/null)"
expect "and the speed it saw is kept" 666 "$(cat "${S}/confirmed")"

echo 0 >"${S}/pending"   # a boot at 666 that died before its confirmation
run >/dev/null
expect "one unconfirmed boot keeps 666" 666 "$(cap)"
echo 1 >"${S}/pending"   # and a second one
run >/dev/null
expect "two drop to 528" 528 "$(cap)"
expect "and the choice says so" 528 "$(setting)"
has "with a toast" "528 MHz" "$(cat "${TMP}/toasts")"
run >/dev/null
expect "528 then holds" 528 "$(cap)"

board "gameconsole,r36s" "Game Console R36S" lpddr3
mkdir -p "${S}"; touch "${S}/safe"
run >/dev/null
expect "the old safe mode still means 528" 528 "$(cap)"
has "set auto clears it" '"ok":true,"mhz":666' "$(run set auto)"
expect "and the safe mark is gone" "" "$(ls "${S}/safe" 2>/dev/null)"

# --- set: applied at once ---
board "gameconsole,r36s" "Game Console R36S" lpddr3
run >/dev/null
has "450 is applied at once" '"ok":true,"mhz":450' "$(run set 450)"
expect "cap at 450" 450 "$(cap)"
expect "devfreq at 450" 450 "$(cur)"
run >/dev/null
expect "and kept at the next boot" 450 "$(cap)"
has "a speed not in the table is refused" '"error":"bad_value"' "$(run set 600)"
has "786 needs its test first" '"error":"needs_test"' "$(run set 786)"
expect "a refused set changes nothing" 450 "$(cap)"
has "auto is 666" '"mhz":666' "$(run set auto)"
expect "a change to a speed already confirmed is no trial" "" "$(ls "${S}/trial" 2>/dev/null)"

# A switch the kernel does not make drops one step, with a toast.
board "gameconsole,r36s" "Game Console R36S" lpddr3
run >/dev/null
run set 528 >/dev/null
touch "${TMP}/refuse-666"
has "a refused switch is an error" '"error":"switch"' "$(run set 666)"
expect "the choice drops to 528" 528 "$(setting)"
has "toast for the drop" "528 MHz" "$(cat "${TMP}/toasts")"

# A crash in the first 180 s after a change counts as the second strike.
board "gameconsole,soysauce" "Game Console R36S Soysauce" lpddr3
run set 528 >/dev/null
rm -f "${S}/confirmed"
run set auto >/dev/null
expect "a new speed is in trial" 666 "$(cat "${S}/trial")"
run >/dev/null   # the boot after a crash: pending was left at 1
expect "a crash right after the change drops it" 528 "$(cap)"

# --- the 786 test ---
board "gameconsole,soysauce" "Game Console R36S Soysauce" lpddr3
run >/dev/null
has "the test starts" '"ok":true,"started":true,"mhz":786,"mb":300' "$(run test 786)"
has "memtester ran with 300 MB" "memtester 300M 1" "$(cat "${TMP}/memtester.calls")"
has "a pass saves 786" 786 "$(setting)"
expect "and runs it" 786 "$(cap)"
has "the result says passed" '"state":"passed"' "$(run status)"
has "786 is in trial" '"pending":true' "$(run status)"
has "and the RAM is busy for the CPU" '"busy":"ddr"' "$(run status)"
run confirm >/dev/null
has "a confirmation ends the trial" '"pending":false' "$(run status)"
run >/dev/null
expect "786 at the next boot" 786 "$(cap)"
echo 0 >"${S}/pending"; run >/dev/null; echo 1 >"${S}/pending"; run >/dev/null
expect "two unconfirmed boots at 786 drop to 666" 666 "$(cap)"
expect "the choice is auto again" auto "$(setting)"

board "gameconsole,soysauce" "Game Console R36S Soysauce" lpddr3
run >/dev/null
touch "${TMP}/memtester-fails"
run test 786 >/dev/null
has "a memtester error fails the test" '"state":"failed","mhz":786,"reason":"memtester"' "$(run status)"
expect "back to the speed before" 666 "$(cap)"
expect "786 is not saved" "" "$(setting)"
has "786 still needs a test" '"error":"needs_test"' "$(run set 786)"

board "gameconsole,soysauce" "Game Console R36S Soysauce" lpddr3
mkdir -p "${S}"; echo 786 >"${S}/testing"
run >/dev/null
has "a test the console did not survive failed" '"reason":"crash"' "$(run status)"
has "with a toast" "786 MHz" "$(cat "${TMP}/toasts")"
expect "and the boot runs the default" 666 "$(cap)"

board gameconsole,eeclone "R36S Clone" lpddr3
has "no test where 786 is not offered" '"error":"not_offered"' "$(run test 786)"
board "gameconsole,soysauce" "Game Console R36S Soysauce" lpddr3
printf 'MemTotal: 1006000 kB\nMemAvailable: 180000 kB\n' >"${R}/proc/meminfo"
has "no test without memory for it" '"error":"no_memory"' "$(run test 786)"

# --- one change at a time ---
board "gameconsole,soysauce" "Game Console R36S Soysauce" lpddr3
mkdir -p "${R}/storage/.config/archr-tuning"; touch "${R}/storage/.config/archr-tuning/trial"
has "no change while a CPU step is in trial" '"error":"cpu_busy"' "$(run set 450)"
has "no test either" '"error":"cpu_busy"' "$(run test 786)"
has "status says why" '"busy":"cpu"' "$(run status)"

# --- RK3562: read only ---
board x x x
rm -rf "${R}/sys/module/px30_dmc"
mkdir -p "${R}/sys/kernel/debug/clk/scmi_clk_ddr"; echo 920000000 >"${R}/sys/kernel/debug/clk/scmi_clk_ddr/clk_rate"
expect "without px30_dmc only the speed is read" '{"supported":false,"mhz":920}' "$(PATH=/nonexistent:/usr/bin:/bin run status | sed 's/,"mhz":[0-9]*/,"mhz":920/')"
has "and a change is refused" '"error":"unsupported"' "$(run set 528)"

# --- 099-freqfunctions: the DMC never gets simple_ondemand ---
F=${TMP}/freq
sed -e 's#^\. /etc/os-release##' -e 's#^\[\[ -f \${GOVERNORS} \]\] && source \${GOVERNORS}##' \
  "${HERE}/profile.d/099-freqfunctions" >"${F}"
mkdir -p "${TMP}/dmcdev"
DMC_FREQ=${TMP}/dmcdev
PX30_DMC_PARAMS=${R}/px30
mkdir -p "${PX30_DMC_PARAMS}"; echo 666 >"${PX30_DMC_PARAMS}/max_mhz"
# shellcheck source=/dev/null
. "${F}"
DMC_FREQ=${TMP}/dmcdev
for g in ondemand schedutil simple_ondemand performance; do
  echo x >"${DMC_FREQ}/governor"
  set_dmc_gov "${g}"
  expect "px30_dmc: ${g} becomes performance" performance "$(cat "${DMC_FREQ}/governor")"
done
set_dmc_gov powersave
expect "px30_dmc: powersave stays" powersave "$(cat "${DMC_FREQ}/governor")"
rm -rf "${PX30_DMC_PARAMS}"
set_dmc_gov ondemand
expect "another DMC keeps the old names" ondemand "$(cat "${DMC_FREQ}/governor")"

[ "${FAILED}" = 0 ] && echo "all passed"
exit "${FAILED}"
