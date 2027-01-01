#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026 ArchR (https://github.com/archr-linux/Arch-R)
#
# Host test for archr-error-report: the file name, one report per
# signature, the daily and queue limits, what the filter takes out (and
# what it keeps), the size cap, and the queue going out through a fake curl
# (sent, rate limited, refused, offline). Fake commands on PATH; nothing
# real is sent.
#   bash projects/ArchR/packages/archr/tests/archr_error_report_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPTS="${HERE}/../sources/scripts"
SCRIPT="${SCRIPTS}/archr-error-report"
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
if bash -n "${SCRIPT}"; then echo "ok   bash -n"; else echo "FAIL bash -n"; FAILED=1; fi

R="${TMP}/root"
B="${TMP}/bin"
Q="${R}/storage/.cache/error-reports/queue"
S="${R}/storage/.cache/error-reports/sent"
mkdir -p "${B}" "${R}/storage/.config/system/configs" "${R}/storage/.config/retroarch" \
  "${R}/storage/.config/archr-launcher" "${R}/storage/.cache/iwd" "${R}/var/log" \
  "${R}/usr/share/archr" "${R}/proc/device-tree" "${R}/proc/sys/kernel" "${R}/etc" "${R}/tmp" "${R}/sys/fs/pstore"
CFG="${R}/storage/.config/system/configs/system.cfg"
cat >"${CFG}" <<'EOF'
global.retroachievements.username=RaHero
global.netplay.nickname=NetNick
system.loglevel=none
EOF
echo 'cheevos_username = "RaHero"' >"${R}/storage/.config/retroarch/retroarch.cfg"
printf 'user = "ScrapUser"\npassword = "x"\n' >"${R}/storage/.config/archr-launcher/scraper.toml"
: >"${R}/storage/.cache/iwd/MinhaCasa.psk"
# "Café 5G" as iwd writes a name it cannot keep: "=" and hex.
: >"${R}/storage/.cache/iwd/=436166c3a9203547.psk"
echo archr-f01b >"${R}/proc/sys/kernel/hostname"
printf 'Game Console R36S\0' >"${R}/proc/device-tree/model"
printf 'VERSION="20261110"\nBUILD_ID="0123456789abcdef"\nOS_BUILD="community"\n' >"${R}/etc/os-release"
cat >"${R}/usr/share/archr/systems.cfg" <<'EOF'
  <system>
    <name>n64</name>
    <fullname>Nintendo 64</fullname>
EOF
echo 'video_driver = "gl"' >"${R}/tmp/.retroarch.cfg"
# The R36S's OTP: its console id is e119e1afb0fc (archr-console-id).
mkdir -p "${R}/sys/bus/nvmem/devices/rockchip-otp0"
printf '\x52\x4b\x33\x26\x91\xfe\x21\x55\x52\x4b\x43\x33\x35\x30\x30\x34\x00\x00\x00\x00\x12\x24\x0b\x06\x05\x00\x00\x00\x00\x00\x00\x00' \
  >"${R}/sys/bus/nvmem/devices/rockchip-otp0/nvmem"
CID=e119e1afb0fc

fake() { printf '#!/bin/bash\n%s\n' "$2" >"${B}/$1"; chmod +x "${B}/$1"; }
fake archr-report "ARCHR_REPORT_ROOT='${R}' exec bash '${SCRIPTS}/archr-report' \"\$@\""
fake pacman 'echo "archr 20261110-1"; echo "archr-launcher 1:0.git-1"; echo "query: $*"'
fake dmesg 'cat "'"${TMP}"'/dmesg" 2>/dev/null'
# -b <id> reads ${TMP}/journal-<id> when there is one; anything else ${TMP}/journal.
fake journalctl 'id=""; while [ $# -gt 0 ]; do [ "$1" = -b ] && id=$2; shift; done
if [ -n "${id}" ] && [ -f "'"${TMP}"'/journal-${id}" ]; then cat "'"${TMP}"'/journal-${id}"; else cat "'"${TMP}"'/journal" 2>/dev/null; fi'
fake systemctl 'printf "Result=exit-code\nExecMainCode=1\nExecMainStatus=1\nNRestarts=0\nFragmentPath=/usr/lib/systemd/system/archr-x.service\n"'
fake ip 'cat "'"${TMP}"'/route" 2>/dev/null'
fake gpudriver 'echo libmali'
# curl answers with the code in ${TMP}/code and keeps each upload.
fake curl 'url=${!#}; for a; do case "$p" in --data-binary) cp "${a#@}" "'"${TMP}"'/uploads/${url##*/}";; esac; p=$a; done; cat "'"${TMP}"'/code"'
mkdir -p "${TMP}/uploads"

report() { PATH="${B}:${PATH}" ARCHR_ERROR_REPORT_ROUTE_WAIT=1 ARCHR_ERROR_REPORT_ROOT="${R}" ARCHR_ERROR_REPORT_URL="https://test.invalid/api" bash "${SCRIPT}" "$@" 2>>"${TMP}/err"; }
count() { find "$1" -name '*.txt' 2>/dev/null | wc -l; }
# A game run: its output after OFFSET in exec.log.
game() {
  printf 'old run: error in another game\n' >"${R}/var/log/exec.log"
  local offset
  offset=$(stat -c %s "${R}/var/log/exec.log")
  printf '%b' "$2" >>"${R}/var/log/exec.log"
  report game "$1" 42 "${offset}" n64 retroarch mupen64plus_next -- "/storage/roms/n64/${3:-Super Mario 64 (USA).z64}" -Pn64 --core=mupen64plus_next --emulator=retroarch
}

# --- a crash: one report, named by date and time ---
cat >"${TMP}/dmesg" <<'EOF'
[ 12.5] retroarch[812]: unhandled exception: pc 0x0000007f8a1b2c3d in mupen64plus_next_libretro.so[7f8a000000+400000]
[ 12.6] wlan0: connected to bc:1a:e4:63:12:5b, address 192.168.3.10 fe80::be1a:e4ff:fe63:125b%wlan0
EOF
game 139 'Core: Loading 8MB RDRAM\nConnected to RaHero on 10.0.0.7 ssid=MinhaCasa\nVideo: texture cache full\nSegmentation fault at 0x7f8a1b2c\n'
check "one report queued" "$(count "${Q}")" "1"
F=$(find "${Q}" -name '*.txt' | head -n 1)
N=${F##*/}
if [[ "${N}" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}_[0-9]{2}-[0-9]{2}-[0-9]{2}\.txt$ ]]; then echo "ok   name ${N}"; else echo "FAIL name ${N}"; FAILED=1; fi
field() { sed -n "s/^$1: //p" "${F}" | head -n 1; }
check "first line names ArcherOS" "$(head -n 1 "${F}")" "ArcherOS error report"
check "event" "$(field event)" "game"
check "what" "$(field what)" "retroarch/mupen64plus_next"
check "system with its name" "$(field system)" "n64 (Nintendo 64)"
check "game kept (games are public)" "$(field game)" "Super Mario 64 (USA).z64"
check "exit with the signal and the time" "$(field exit)" "139 (SIGSEGV) after 42 s"
check "console id right after when" "$(sed -n '/^when: /{n;p}' "${F}")" "console: ${CID}"
check "console id in the state too" "$(grep -c "^console: ${CID}$" "${F}")" "2"
for want in "--- run output" "Segmentation fault" "unhandled exception" "device: Game Console R36S" \
  "archr: 20261110" "gpu: libmali" 'video_driver = "gl"' "query: -Qo /usr/bin/retroarch" "--- command ---"; do
  if grep -qF -- "${want}" "${F}"; then echo "ok   has ${want}"; else echo "FAIL lacks ${want}"; FAILED=1; fi
done
check "the command, whole" "$(sed -n '/^--- command ---$/{n;p}' "${F}")" "runemu.sh '/storage/roms/n64/Super Mario 64 (USA).z64' '-Pn64' '--core=mupen64plus_next' '--emulator=retroarch'"
check "only this run's output" "$(grep -c 'old run' "${F}")" "0"
check "no personal data" "$(grep -oiE 'RaHero|NetNick|ScrapUser|MinhaCasa|Caf.? 5G|archr-f01b|192\.168\.3\.10|10\.0\.0\.7|bc:1a:e4|fe80::' "${F}" | sort -u | tr '\n' ' ')" ""
check "addresses marked" "$(grep -c '<ip>' "${F}") $(grep -c '<mac>' "${F}")" "2 1"

# --- the same crash again: counted, not queued ---
game 139 'Core: Loading 8MB RDRAM\nVideo: texture cache full\nSegmentation fault at 0x7f00ffff\n'
check "repeat not queued" "$(count "${Q}")" "1"
check "repeat counted" "$(awk '{print $2}' "${R}/storage/.cache/error-reports/seen")" "2"

# --- exits from outside are not errors; an OOM kill is ---
game 143 'Terminated\n' 'other.z64'
game 137 'Killed\n' 'other.z64'
check "TERM and KILL ignored" "$(count "${Q}")" "1"
echo "[ 99.0] Out of memory: Killed process 900 (retroarch)" >>"${TMP}/dmesg"
game 137 'Killed\n' 'other.z64'
check "OOM kill reported" "$(count "${Q}")" "2"

# --- a failed service, the kernel, the launcher, a module ---
printf 'archr-x: starting\narchr-x: error: cannot open /dev/foo (code 5)\n' >"${TMP}/journal"
report unit archr-x.service
report unit archr-error-report-game-1.service
report unit archr-mod-weather.service
fake systemctl 'printf "Result=success\nExecMainStatus=0\n"'
report unit iwd.service
# (The daily count and the seen list are kept as they were: these two
# runs must not change what the tests below count.)
cp -a "${R}/storage/.cache/error-reports" "${TMP}/er-saved"
# A unit that restarts on failure and is back a few seconds later
# (archr-gamma when sway comes back, 2026-12-11): no report.
fake systemctl 'case "$1" in
  is-active) echo active ;;
  *) printf "Result=exit-code\nExecMainCode=1\nExecMainStatus=1\nNRestarts=0\nRestart=on-failure\nRestartUSec=1s\nFragmentPath=/usr/lib/systemd/system/archr-gamma.service\n" ;;
esac'
ARCHR_ERROR_REPORT_RESTART_WAIT=2 report unit archr-gamma.service
fake systemctl 'printf "Result=exit-code\nExecMainCode=1\nExecMainStatus=1\nNRestarts=0\nFragmentPath=/usr/lib/systemd/system/archr-x.service\n"'
check "unit reported; own, module and recovered units skipped" "$(count "${Q}")" "3"
check "a unit back by its own restart is not reported" "$(grep -l '^what: archr-gamma' "${Q}"/*.txt 2>/dev/null | wc -l)" "0"
# One that restarts but stays down is reported.
fake systemctl 'case "$1" in
  is-active) echo activating ;;
  *) printf "Result=exit-code\nExecMainCode=1\nExecMainStatus=1\nNRestarts=3\nRestart=on-failure\nRestartUSec=1s\nFragmentPath=/usr/lib/systemd/system/archr-gamma.service\n" ;;
esac'
ARCHR_ERROR_REPORT_RESTART_WAIT=2 report unit archr-gamma.service
check "a unit that stays down after its restarts is reported" "$(grep -l '^what: archr-gamma' "${Q}"/*.txt 2>/dev/null | wc -l)" "1"
grep -l '^what: archr-gamma' "${Q}"/*.txt | xargs -r rm -f --
rm -rf "${R:?}/storage/.cache/error-reports"; mv "${TMP}/er-saved" "${R}/storage/.cache/error-reports"
fake systemctl 'printf "Result=exit-code\nExecMainCode=1\nExecMainStatus=1\nNRestarts=0\nFragmentPath=/usr/lib/systemd/system/archr-x.service\n"'
check "the unit is what failed" "$(grep -h '^what: archr-x' "${Q}"/*.txt)" "what: archr-x.service"
check "another unit carries no update log" "$(grep -c 'archr-update.log' "${Q}"/*.txt | awk -F: '{ n += $2 } END { print n }')" "0"
printf 'Unable to handle kernel NULL pointer dereference at virtual address 0000000000000008\npc : panfrost_job_run+0x24/0x1a0\n' \
  >"${R}/sys/fs/pstore/dmesg-ramoops-0"
report kernel
report kernel
check "kernel oops reported once" "$(count "${Q}")" "4"
printf "thread 'main' panicked at src/main.rs:10:5\n" >"${TMP}/journal"
report launcher 101
check "launcher crash" "$(count "${Q}")" "5"
L=$(grep -l '^event: launcher' "${Q}"/*.txt | head -n 1)
check "the full launcher, by name" "$(sed -n 's/^what: //p' "${L}")" "archr-launcher"
check "launcher type, in the event and the state" "$(grep -c '^launcher: full$' "${L}")" "2"
report module ../x 1
check "a bad module id is refused" "$(count "${Q}")" "5"

# --- a boot that ended without a shutdown: a freeze, a reset, a power cut ---
M="${R}/storage/.cache/error-reports/running"
report boot
check "first boot: nothing to report" "$(count "${Q}")" "5"
check "the boot leaves its mark" "$([ -f "${M}" ] && echo yes)" "yes"
report shutdown
check "a clean shutdown takes it away" "$([ -f "${M}" ] && echo yes)" ""
report boot
check "after a clean shutdown: nothing" "$(count "${Q}")" "5"
printf 'Kernel panic - not syncing: sysrq triggered crash\n' >"${R}/sys/fs/pstore/dmesg-ramoops-0"
report boot
check "a new panic is the kernel report, not a second one" "$(count "${Q}")" "6"
printf '[ 120.5] mmc0: card stopped responding\n' >"${R}/sys/fs/pstore/console-ramoops-0"
printf ' -1 abc Sun 2026-11-15 11:48:13 -03 Sun 2026-11-15 11:49:40 -03\n  0 def Sun 2026-11-15 11:49:47 -03 Sun 2026-11-15 11:50:00 -03\n' >"${TMP}/journal"
report boot
check "an old panic left in pstore: not sent again, and the freeze is" "$(count "${Q}")" "7"
check "as such" "$(grep -h '^exit: ' "$(grep -l '^exit: abrupt' "${Q}"/*.txt)")" "exit: abrupt"
check "with the end of its console log" "$(grep -ch 'card stopped responding' "$(grep -l '^exit: abrupt' "${Q}"/*.txt)")" "1"
check "and the end of its journal" "$(grep -c '^--- journal of that boot' "$(grep -l '^exit: abrupt' "${Q}"/*.txt)")" "1"
check "naming that boot" "$(grep -c '^boot: -1 abc Sun 2026-11-15 11:48:13' "$(grep -l '^exit: abrupt' "${Q}"/*.txt)")" "1"
rm -f "${TMP}/journal"
rm -f "${R}/sys/fs/pstore/console-ramoops-0" "${R}/sys/fs/pstore/dmesg-ramoops-0"

# The journal orders boots by their clock: with the clock gone wrong (a
# first boot on 2026-11-28, then the real date), an older boot sorts last
# and -b -1 is not the boot that ended. The boot's own id picks it.
# (The queue and today's count are put back after: the limit test counts.)
SAVED=$(mktemp -d)
cp -a "${Q}" "${SAVED}/queue"; cp -a "${R}/storage/.cache/error-reports/today" "${SAVED}/today"
mkdir -p "${R}/proc/sys/kernel/random"
abrupt_report() { grep -l "^previous boot started: $1" "${Q}"/*.txt; }
echo 'aaaa0001-0000-4000-8000-000000000001' >"${R}/proc/sys/kernel/random/boot_id"
report shutdown
report boot
check "the boot keeps its id" "$(cat "${R}/storage/.cache/error-reports/boot-id")" "aaaa0001000040008000000000000001"
echo 'bbbb0002-0000-4000-8000-000000000002' >"${R}/proc/sys/kernel/random/boot_id"
echo '2026-11-18 05:47:04 -0500' >"${M}"
printf ' -2 aaaa0001000040008000000000000001 Wed 2026-11-18 05:47:04 EST Wed 2026-11-18 05:49:50 EST
 -1 cccc0003000040008000000000000003 Sat 2026-11-28 03:02:20 EST Sat 2026-11-28 03:02:54 EST
  0 bbbb0002000040008000000000000002 Wed 2026-11-18 05:50:01 EST Wed 2026-11-18 05:50:03 EST
' >"${TMP}/journal"
printf '[  170.2] the end of the boot that froze
' >"${TMP}/journal-aaaa0001000040008000000000000001"
report boot
F=$(abrupt_report '2026-11-18 05:47:04')
check "clock jumped: the boot that ended, by its id" "$(grep -c '^boot: -2 aaaa0001000040008000000000000001 Wed' "${F}")" "1"
check "clock jumped: its own journal" "$(grep -c 'the end of the boot that froze' "${F}")" "1"
check "clock jumped: never the boot sorted last" "$(grep -c 'cccc0003' "${F}")" "0"
echo '2026-11-18 05:50:01 -0500' >"${M}"
echo 'dddd0004-0000-4000-8000-000000000004' >"${R}/proc/sys/kernel/random/boot_id"
printf ' -1 aaaa0001000040008000000000000001 Wed 2026-11-18 05:47:04 EST Wed 2026-11-18 05:49:50 EST
  0 dddd0004000040008000000000000004 Wed 2026-11-18 05:52:00 EST Wed 2026-11-18 05:52:03 EST
' >"${TMP}/journal"
report boot
F=$(abrupt_report '2026-11-18 05:50:01')
check "a boot the journal never got: said so" "$(grep -c '^boot bbbb0002000040008000000000000002: not in the journal' "${F}")" "1"
rm -f "${R}/storage/.cache/error-reports/boot-id"
echo '2026-11-18 05:52:00 -0500' >"${M}"
report boot
F=$(abrupt_report '2026-11-18 05:52:00')
check "a mark from before the id: the last but one, as before" "$(grep -c '^boot: -1 aaaa0001' "${F}")" "1"
check "no game mark: in the launcher or an app" "$(grep -c '^game open: none' "${F}")" "1"
# runemu.sh's mark of the game it had open: the report says which game.
# (the day's limit is not what this tests: a fresh queue and count)
rm -f "${Q}"/*.txt "${R}/storage/.cache/error-reports/today"
echo '2026-11-18 05:55:00 -0500' >"${M}"
printf 'Super Mario World\nsnes\nretroarch\nsnes9x\n2026-11-18 05:53:10 -0500\n' >"${R}/storage/.cache/error-reports/game-running"
report boot
F=$(abrupt_report '2026-11-18 05:55:00')
check "the game that was open, by name, system and core" "$(grep -c '^game open: Super Mario World (snes, retroarch/snes9x), started 2026-11-18 05:53:10 -0500$' "${F}")" "1"
check "the game mark is taken at boot" "$([ -f "${R}/storage/.cache/error-reports/game-running" ] && echo yes)" ""
echo '2026-11-18 05:57:00 -0500' >"${M}"
report boot
F=$(abrupt_report '2026-11-18 05:57:00')
check "the boot after: the old game is not named again" "$(grep -c '^game open: none' "${F}")" "1"
# A mark left empty (power off within seconds of the start): a game, no
# name, never "(, )".
rm -f "${Q:?}"/*.txt "${R:?}/storage/.cache/error-reports/today"
echo '2026-11-18 05:59:00 -0500' >"${M}"
: >"${R}/storage/.cache/error-reports/game-running"
report boot
F=$(abrupt_report '2026-11-18 05:59:00')
check "an empty game mark: a game, its name lost" "$(grep -c '^game open: a game that had just started' "${F}")" "1"
check "an empty game mark: no empty fields" "$(grep -c '^game open:  (, )' "${F}")" "0"
rm -f "${TMP}/journal" "${TMP}"/journal-*
rm -rf "${Q}"; cp -a "${SAVED}/queue" "${Q}"; cp -a "${SAVED}/today" "${R}/storage/.cache/error-reports/today"; rm -rf "${SAVED}"

# The RK817/RK809 keeps why it last turned on (0xf5) and off (0xf6) until
# the power goes; a reset of the SoC alone (the watchdog, the reset
# button) leaves both as they were. Every boot keeps them, the abrupt
# report decodes them and says when they did not change.
SAVED=$(mktemp -d)
cp -a "${Q}" "${SAVED}/queue"; cp -a "${R}/storage/.cache/error-reports/today" "${SAVED}/today"
rm -f "${R}/storage/.cache/error-reports/today"   # four reports below; the daily limit is tested later
PMIC="${R}/sys/kernel/debug/regmap/0-0020"
mkdir -p "${PMIC}"
printf 'f4: 00\nf5: 80\nf6: 04\nf7: 1a\n' >"${PMIC}/registers"
echo 'eeee0005-0000-4000-8000-000000000005' >"${R}/proc/sys/kernel/random/boot_id"
echo '2026-12-09 10:00:00 -0300' >"${M}"
report boot
check "the boot keeps the PMIC sources" "$(cat "${R}/storage/.cache/error-reports/pmic")" "80 04"
F=$(abrupt_report '2026-12-09 10:00:00')
check "pmic on: decoded" "$(grep -h '^pmic on: ' "${F}")" "pmic on: 0x80 (power button pressed)"
check "pmic off: decoded" "$(grep -h '^pmic off: ' "${F}")" "pmic off: 0x04 (power button held long)"
printf 'f5: 80\nf6: 04\n' >"${PMIC}/registers"
echo 'ffff0006-0000-4000-8000-000000000006' >"${R}/proc/sys/kernel/random/boot_id"
echo '2026-12-09 10:05:00 -0300' >"${M}"
report boot
F=$(abrupt_report '2026-12-09 10:05:00')
check "same sources as the boot before: a reset of the SoC alone" \
  "$(grep -c '^pmic: unchanged since the boot before' "${F}")" "1"
printf 'f5: 06\nf6: 30\n' >"${PMIC}/registers"
echo '1111000a-0000-4000-8000-00000000000a' >"${R}/proc/sys/kernel/random/boot_id"
echo '2026-12-09 10:10:00 -0300' >"${M}"
report boot
F=$(abrupt_report '2026-12-09 10:10:00')
check "several bits: all named" "$(grep -h '^pmic off: ' "${F}")" "pmic off: 0x30 (overheated (TSD), supply under voltage)"
check "a new cause is not called unchanged" "$(grep -c '^pmic: unchanged' "${F}")" "0"
rm -r "${R}/sys/kernel/debug"
echo '2222000b-0000-4000-8000-00000000000b' >"${R}/proc/sys/kernel/random/boot_id"
echo '2026-12-09 10:15:00 -0300' >"${M}"
report boot
F=$(abrupt_report '2026-12-09 10:15:00')
check "no PMIC registers: no pmic lines" "$(grep -c '^pmic' "${F}")" "0"
rm -r "${Q}"; cp -a "${SAVED}/queue" "${Q}"; cp -a "${SAVED}/today" "${R}/storage/.cache/error-reports/today"; rm -r "${SAVED}"
rm -f "${R}/storage/.cache/error-reports/pmic" "${R}/storage/.cache/error-reports/pmic.previous"

# --- the daily limit: 10 created a day ---
for n in 1 2 3 4 5 6 7; do game 1 "error: case ${n}${n}${n}x\n" "g${n}.z64"; done
check "ten a day" "$(count "${Q}")" "10"
check "today's count" "$(cut -d' ' -f2 "${R}/storage/.cache/error-reports/today")" "10"

# --- size cap: 256 KB ---
echo "$(date +%F) 0 0" >"${R}/storage/.cache/error-reports/today"
rm -f "${Q}"/*.txt
game 1 "error: big\n$(head -c 400000 /dev/zero | tr '\0' 'x' | fold -w 2000)\n" big.z64
F=$(find "${Q}" -name '*.txt' | head -n 1)
check "size capped" "$(($(stat -c %s "${F}") <= 262144))" "1"
check "cut marked" "$(tail -n 1 "${F}")" "[cut at 256 KB]"

# --- sending ---
for n in 1 2 3; do game 1 "error: send ${n}${n}x\n" "s${n}.z64"; sleep 1; done
check "four waiting" "$(count "${Q}")" "4"
echo 201 >"${TMP}/code"
report send
check "offline: nothing sent" "$(count "${Q}") $(ls "${TMP}/uploads" | wc -l)" "4 0"
echo "default via 192.168.3.1 dev wlan0" >"${TMP}/route"
echo 429 >"${TMP}/code"
report send
check "rate limited: all wait" "$(count "${Q}")" "4"
echo 000 >"${TMP}/code"
report send
check "no answer: all wait" "$(count "${Q}")" "4"
echo 400 >"${TMP}/code"
OLDEST=$(find "${Q}" -name '*.txt' | sort | head -n 1)
cp "${OLDEST}" "${TMP}/"
rm -f "${Q}"/*.txt && mv "${TMP}/${OLDEST##*/}" "${Q}/"
report send
check "refused: dropped" "$(count "${Q}")" "0"
check "refusal logged" "$(grep -c 'server refused' "${TMP}/err")" "1"
for n in 4 5 6; do game 1 "error: send ${n}${n}x\n" "s${n}.z64"; sleep 1; done
echo 201 >"${TMP}/code"
rm -f "${TMP}/uploads"/*
report send
check "sent: queue empty, three in sent" "$(count "${Q}") $(count "${S}")" "0 3"
U=$(ls "${TMP}/uploads" | head -n 1)
if [[ "${U}" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}_[0-9]{2}-[0-9]{2}-[0-9]{2}_${CID}_[0-9a-f]{4}\.txt$ ]]; then echo "ok   upload name ${U}"; else echo "FAIL upload name ${U}"; FAILED=1; fi
check "upload is the queued text" "$(cmp -s "${TMP}/uploads/${U}" "${S}/${U%_"${CID}"_*}.txt" && echo same)" "same"
check "sent today" "$(cut -d' ' -f3 "${R}/storage/.cache/error-reports/today")" "3"
# The server kept it but the answer was lost: the retry goes under the
# same name, so the server holds one copy, not two.
game 1 'error: answer lost\n' lost.z64
rm -f "${TMP}/uploads"/*
echo 000 >"${TMP}/code"
report send
check "answer lost: it waits" "$(count "${Q}")" "1"
SENT_BEFORE=$(count "${S}")
echo 409 >"${TMP}/code"
report send
check "answer lost: one name on the server" "$(count "${Q}") $(ls "${TMP}/uploads" | wc -l)" "0 1"
check "answer lost: the 409 counts as sent" "$(count "${S}")" "$((SENT_BEFORE + 1))"
# A 0-byte report (a power-off before it reached the card) is dropped, never sent.
: >"${Q}/2026-01-01_00-00-00_dead.txt"
rm -f "${TMP}/uploads"/*
report send
check "empty report: dropped, not sent" "$(count "${Q}") $(ls "${TMP}/uploads" | wc -l)" "0 0"
# No console id (archr-console-id fails): the report still goes, under
# the old name.
fake archr-console-id 'exit 1'
game 1 'error: no id\n' noid.z64
rm -f "${TMP}/uploads"/*
report send
U=$(ls "${TMP}/uploads" | head -n 1)
if [[ "${U}" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}_[0-9]{2}-[0-9]{2}-[0-9]{2}_[0-9a-f]{4}\.txt$ ]]; then echo "ok   no id: old upload name ${U}"; else echo "FAIL no id: upload name ${U}"; FAILED=1; fi
check "no id: no console line" "$(grep -c '^console:' "${S}/${U%_*}.txt")" "0"
rm -f "${B}/archr-console-id"
# Ten sent a day at most: the rest waits for tomorrow.
echo "$(date +%F) 0 9" >"${R}/storage/.cache/error-reports/today"
for n in 7 8; do game 1 "error: send ${n}${n}x\n" "s${n}.z64"; sleep 1; done
report send
check "daily send limit" "$(count "${Q}") $(cut -d' ' -f3 "${R}/storage/.cache/error-reports/today")" "1 10"
# Only the last 20 sent stay.
for n in $(seq -w 1 25); do : >"${S}/2020-01-01_00-00-${n}.txt"; done
echo "$(date +%F) 0 0" >"${R}/storage/.cache/error-reports/today"
report send
check "sent kept: 20" "$(count "${S}")" "20"

# --- turned off: nothing new, the queue is dropped ---
game 1 'error: waiting\n' w.z64
echo "system.error_reports=0" >>"${CFG}"
before=$(count "${Q}")
game 1 'error: while off\n' off.z64
check "off: nothing queued" "$(count "${Q}")" "${before}"
report send
check "off: queue dropped" "$(count "${Q}")" "0"

# --- ports: the output decides, whatever the script returned ---
sed -i '/^system.error_reports=/d' "${CFG}"
rm -rf "${R}/storage/.cache/error-reports"
P="${R}/storage/roms/ports"
mkdir -p "${P}/asteroludi" "${P}/PortMaster/libs"
echo 2026.04.01-1426 >"${P}/PortMaster/version"
: >"${P}/PortMaster/control.txt"
cat >"${P}/Asteroludi.sh" <<'EOF'
#!/bin/bash
source $controlfolder/control.txt
GAMEDIR=/$directory/ports/asteroludi
> "$GAMEDIR/log.txt" && exec > >(tee "$GAMEDIR/log.txt") 2>&1
$GPTOKEYB "arcajs" &
"./arcajs.${DEVICE_ARCH}" -f asteroludi.ajs
EOF
cat >"${P}/asteroludi/port.json" <<'EOF'
{"version": 4, "name": "asteroludi.zip", "items": ["Asteroludi.sh", "asteroludi/"],
 "attr": {"title": "Asteroludi", "porter": ["eludi"], "runtime": ["frt_3.5.2", "mono-6.12"], "arch": ["aarch64"]},
 "status": {"source": "PortMaster", "md5": "07f4"}}
EOF
printf '<gameList><game><name>asteroludi</name></game></gameList>\n' >"${P}/asteroludi/gameinfo.xml"
: >"${P}/PortMaster/libs/mono-6.12.squashfs"
{ printf '\177ELF'; head -c 2000 /dev/zero; } >"${P}/asteroludi/arcajs.aarch64"
echo "Error: game log line" >"${P}/asteroludi/log.txt"
# A library the port ships in a folder of its own (NextOS ports keep theirs
# in runtime/lib): ldd finds it through LD_LIBRARY_PATH.
mkdir -p "${P}/asteroludi/runtime/lib"
: >"${P}/asteroludi/runtime/lib/libnxrun.so.2"
fake ldd 'echo "	libcurl.so.4 => /usr/lib/libcurl.so.4"; echo "	libSDL2_gfx-1.0.so.0 => not found"
found=""; IFS=: read -ra d <<<"${LD_LIBRARY_PATH}"; for x in "${d[@]}"; do [ -e "$x/libnxrun.so.2" ] && found="$x/libnxrun.so.2"; done
echo "	libnxrun.so.2 => ${found:-not found}"'
fake gpudriver 'echo panfrost'
: >"${TMP}/dmesg"
# What the real Asteroludi prints on a good run (R36S, 2026-11-10).
NOISE='/roms/ports/PortMaster/device_info.txt: line 189: warning: command substitution: ignored null byte in input
CFW_NAME=ArchR
DEVICE_NAME=R36S
DISPLAY_WIDTH=640
./arcajs.aarch64: /usr/lib/libcurl.so.4: no version information available (required by ./arcajs.aarch64)
Attempting to fullscreen app_id=arcajs.aarch64
    "success": false,
    "parse_error": false,
    "error": "No matching node."
r36s_Gamepad :: 19003982010000008811000088010000
Failed, waiting to try again
localStorage load file "/storage/.local/share/eludi/arcajs/asteroludi.json" error: Couldn'"'"'t open /storage/.local/share/eludi/arcajs/asteroludi.json: No such file or directory
(<unknown>:610135): Gtk-WARNING **: 10:39:18.965: gtk_disable_setlocale() must be called before gtk_init()
arm_release_ver: g24p0-00eac0, rk_so_ver: 10
WARN: WindowControllerOpen(0): already opened
** Error ** : Oups, updateDB_stats() failed: failed to load XML stats.xml
** Error ** : Oups, updateDB_favorite() failed: failed to load XML favoriteLevels.xml
startup: video SDL_CreateWindow begin; size=640x480 flags=0x00000005
startup: SDL_Init ready; video driver=wayland
has monolibtic? no (libs/libkoreader-monolibtic.so: cannot open shared object file: No such file or directory)
[DBG]: failed to load tunl_2_bend because TXD roadtunnel is not in memory
[ERROR]: Could not load custom controller mapping (SDL_GAMECONTROLLERCONFIG_FILE env variable'
port() {
  printf 'old run: Segmentation fault\n' >"${R}/var/log/exec.log"
  local offset
  offset=$(stat -c %s "${R}/var/log/exec.log")
  printf '%s\n' "$3" >>"${R}/var/log/exec.log"
  report port "$1" "$2" "${offset}" /storage/roms/ports/Asteroludi.sh -- /storage/roms/ports/Asteroludi.sh -Pports
}
port 0 40 "${NOISE}"
port 0 2 "${NOISE}"
check "a good run's noise is no failure, long or short" "$(count "${Q}")" "0"
port 143 40 "${NOISE}"
port 0 40 "${NOISE}
/storage/roms/ports/Asteroludi.sh: line 6: 4242 Killed  ./arcajs.aarch64 -f asteroludi.ajs"
check "TERM and a Killed without OOM are the user's" "$(count "${Q}")" "0"
port 0 3 "${NOISE}
Error: no game data"
check "an error line on a short run counts" "$(count "${Q}")" "1"
port 0 60 "${NOISE}
Error: no game data, again"
check "the same line on a long run does not" "$(count "${Q}")" "1"
rm -f "${Q}"/*.txt
# The PortMaster bug of 2026-11-10: control.txt missing; the script still
# exits 0.
port 0 1 "/roms/ports/Asteroludi.sh: line 2: /roms/ports/PortMaster/control.txt: No such file or directory
/roms/ports/Asteroludi.sh: line 6: ./arcajs.: No such file or directory"
check "script errors with exit 0 are reported" "$(count "${Q}")" "1"
F=$(find "${Q}" -name '*.txt' | head -n 1)
check "event" "$(field event)" "port"
check "what: the port's title" "$(field what)" "Asteroludi"
check "game: the script" "$(field game)" "Asteroludi.sh"
check "only the failure lines" "$(sed -n '/^--- failure lines ---$/,/^$/p' "${F}" | wc -l)" "4"
check "failure lines come first" "$(sed -n '/^--- failure lines ---$/{n;p}' "${F}")" \
  "/roms/ports/Asteroludi.sh: line 2: /roms/ports/PortMaster/control.txt: No such file or directory"
for want in "porter: eludi" "runtime: frt_3.5.2, mono-6.12" "runtime frt_3.5.2: MISSING from PortMaster/libs" \
  "runtime mono-6.12: present" "portmaster: 2026.04.01-1426" "gameinfo name: asteroludi" \
  "arcajs.aarch64: 	libSDL2_gfx-1.0.so.0 => not found" "gptokeyb: used by the script, no .gptk in the folder" \
  "gpu: panfrost" "--- script (first 80 lines) ---" "--- port log log.txt (last 80 lines) ---" \
  "(the script tees it: same as the run output)"; do
  if grep -qF -- "${want}" "${F}"; then echo "ok   has ${want}"; else echo "FAIL lacks ${want}"; FAILED=1; fi
done
check "libraries found are left out" "$(grep -c 'libcurl.so.4 =>' "${F}")" "0"
check "a library in the port's own folder is not missing" "$(grep -c 'libnxrun.so.2 => not found' "${F}")" "0"
# The same failure on another console (other paths and numbers): counted.
port 0 1 "/storage/roms/ports/Asteroludi.sh: line 2: /storage/roms/ports/PortMaster/control.txt: No such file or directory"
check "signature ignores paths and numbers" "$(count "${Q}")" "1"
for line in "Segmentation fault (core dumped)" "./arcajs.aarch64: error while loading shared libraries: libSDL2.so: cannot open shared object file" \
  "Traceback (most recent call last):" "Error: [string \"main.lua\"]:12: attempt to call nil" "SDL_CreateWindow failed: Could not initialize EGL" \
  "Unhandled Exception: System.DllNotFoundException: libSDL2" "box64: Error loading needed lib libGL.so.1" "FATAL: no GPU"; do
  rm -f "${Q}"/*.txt "${R}/storage/.cache/error-reports/"{seen,today}
  port 0 120 "${NOISE}
${line}"
  check "marker: ${line}" "$(count "${Q}")" "1"
done
# dethrace (Carmageddon) quit with the hotkey: its handler catches the TERM
# and prints a stack trace through addr2line, which the image lacks.
TRACE="******************
Caught SIGTERM
******************

Stack trace:
0: sh: line 1: addr2line: command not found
1: sh: line 1: addr2line: command not found"
rm -f "${Q}"/*.txt "${R}/storage/.cache/error-reports/"{seen,today}
port 0 24 "${NOISE}
[ALOG:4 Unity] Unity Purchasing: Failed to initialize Unity Analytics. The Analytics service has not been initialized."
check "Unity's offline analytics line is not a failure" "$(count "${Q}")" "0"
# Xwayland (weston_pkg) with no glamor on wl_drm: software, the port plays.
port 0 81 "${NOISE}
glamor: 'wl_drm' not supported
Missing Wayland requirements for glamor GBM backend
Failed to initialize glamor, falling back to sw"
check "Xwayland falling back to sw is not a failure" "$(count "${Q}")" "0"
# libpulse (a port's own, as a non-root user) with no /run/user/<uid>: it
# falls back and the port plays (Audiofilus).
port 0 25 "${NOISE}
Failed to create secure directory (/run/user/1000//pulse): No such file or directory"
check "libpulse's secure directory is not a failure" "$(count "${Q}")" "0"
# A NextOS runtime's signal handler logging a crash at shutdown, after the
# game quit from its own menu and the port exited 0.
VITA="[vita:process] exit status=0 caller=0x811d40df
RUNTIME_SIGNAL signal=11 addr=0x24 tid=10769
REG pc=f7cca844 lr=eb88a908 sp=ea7fbc70 r0=00000000"
port 0 154 "${NOISE}
${VITA}"
check "a RUNTIME_SIGNAL line alone with exit 0: no report" "$(count "${Q}")" "0"
port 1 154 "${NOISE}
${VITA}"
check "the same line with a failing exit is reported" "$(count "${Q}")" "1"
rm -f "${Q}"/*.txt "${R}/storage/.cache/error-reports/"{seen,today}
port 0 154 "${NOISE}
${VITA}
Segmentation fault (core dumped)"
check "and so is exit 0 with another failure line" "$(count "${Q}")" "1"
rm -f "${Q}"/*.txt "${R}/storage/.cache/error-reports/"{seen,today}
port 0 3 "${NOISE}
gmloader/main.cpp:160: Failure opening APK '/storage/roms/ports/lostpotato/game.port': No such file"
check "a GameMaker port with no game of the user's: no report" "$(count "${Q}")" "0"
port 0 3 "${NOISE}
gmloader/main.cpp:160: Failure opening APK '/storage/roms/ports/lostpotato/game.port': No such file
Segmentation fault (core dumped)"
check "nor for the crash that follows a missing game" "$(count "${Q}")" "0"
rm -f "${Q}"/*.txt "${R}/storage/.cache/error-reports/"{seen,today}
port 0 58 "${NOISE}
${TRACE}"
check "a port's own TERM handler is the exit hotkey: no report" "$(count "${Q}")" "0"
port 0 58 "${NOISE}
${TRACE/SIGTERM/SIGSEGV}"
check "the same handler catching a SEGV is reported" "$(count "${Q}")" "1"
F=$(find "${Q}" -name '*.txt' | head -n 1)
check "with the signal, not addr2line, as the failure" "$(sed -n '/^--- failure lines ---$/{n;p}' "${F}")" "Caught SIGSEGV"
# A port that writes its own log and nothing to exec.log (NextOS ports):
# the failure lines come from that log.
mkdir -p "${P}/chrono"
cat >"${P}/Chrono Trigger.sh" <<'EOF'
#!/bin/bash
GAMEDIR="/$directory/ports/chrono"
exec > "$GAMEDIR/log.txt" 2>&1
EOF
printf '{"version": 4, "name": "chrono.zip", "items": ["Chrono Trigger.sh", "chrono/"], "attr": {"title": "Chrono Trigger"}}\n' >"${P}/chrono/port.json"
nxport() {
  printf '%s\n' "$3" >"${P}/chrono/log.txt"
  local offset
  offset=$(stat -c %s "${R}/var/log/exec.log")
  report port "$1" "$2" "${offset}" "/storage/roms/ports/Chrono Trigger.sh" -- "/storage/roms/ports/Chrono Trigger.sh" -Pports
}
rm -f "${Q:?}"/*.txt "${R:?}/storage/.cache/error-reports/seen" "${R:?}/storage/.cache/error-reports/today"
nxport 1 13 '== Chrono Trigger | nxbootstrap 0.6.17 | cfw=ArchR ==
[2026-11-11 12:46:48] TERMINAL ERROR NXE2001: no APK, APKM, APKS, XAPK, companion archive or loose payload was found
ERROR: game data installation did not complete'
check "NextOS port with no game data: an answer, no report" "$(count "${Q}")" "0"
nxport 1 12 '[2026-11-11 12:53:44] ERROR: no APK, APKM, APKS, XAPK, companion archive or loose payload was found
ERROR: game data installation did not complete'
check "the same from NXExtract 1.2.6 (no code)" "$(count "${Q}")" "0"
nxport 1 13 '[2026-11-11 12:46:48] TERMINAL ERROR NXE6001: [Errno 1] Operation not permitted'
check "NextOS port failing for another reason is reported" "$(count "${Q}")" "1"
F=$(find "${Q}" -name '*.txt' | head -n 1)
check "its own log gives the failure line" "$(sed -n '/^--- failure lines ---$/{n;p}' "${F}")" \
  "[2026-11-11 12:46:48] TERMINAL ERROR NXE6001: [Errno 1] Operation not permitted"
check "and is attached" "$(grep -c '^--- port log log.txt (last 80 lines) ---$' "${F}")" "1"
rm -f "${Q:?}"/*.txt "${R:?}/storage/.cache/error-reports/seen" "${R:?}/storage/.cache/error-reports/today"
nxport 2 18 '[subsurf] frame 4 keep=0
[subsurf] signal 11 at pc=0xffff85e8cd64 addr=0x1'
check "a crash only the port's log tells is reported" "$(sed -n '/^--- failure lines ---$/{n;p}' "$(find "${Q}" -name '*.txt' | head -n 1)")" \
  "[subsurf] signal 11 at pc=0xffff85e8cd64 addr=0x1"

# NetSurf's missing translation is no failure, even with exit 0 after a
# session of browsing (2026-11-12).
rm -f "${Q:?}"/*.txt "${R:?}/storage/.cache/error-reports/seen" "${R:?}/storage/.cache/error-reports/today"
port 0 330 "${NOISE}
Message translations failed to load"
check "NetSurf's translation line is noise" "$(count "${Q}")" "0"

# --- ports: a toast that says why, when the run says it plainly ---
N="${R}/run/archr/notify"
toast() {
  local f out=""
  for f in "${N}"/*.toast; do
    [ -f "${f}" ] && out+="$(tr '\n' '|' <"${f}")"
  done
  rm -rf "${N}"
  echo "${out}"
}
fresh() { rm -f "${Q:?}"/*.txt "${R:?}/storage/.cache/error-reports/"{seen,today}; rm -rf "${N}"; }
fresh
port 0 3 "${NOISE}
gmloader/main.cpp:160: Failure opening APK '/storage/roms/ports/lostpotato/game.port': No such file"
check "no game files: a toast with the folder" "$(toast)" \
  "error|errors|Asteroludi needs the game files|Copy them to roms/ports/lostpotato|"
nxport 1 13 '[2026-11-11 12:46:48] TERMINAL ERROR NXE2001: no APK, APKM, APKS, XAPK, companion archive or loose payload was found'
check "NextOS with no game files: the port's folder" "$(toast)" \
  "error|errors|Chrono Trigger needs the game files|Copy them to roms/ports/chrono|"
port 0 120 "${NOISE}
Segmentation fault (core dumped)"
check "a crash: the port's own" "$(toast)" "error|errors|Asteroludi closed with an error|The port itself crashed|"
fresh
port 139 120 "${NOISE}
/storage/roms/ports/Asteroludi.sh: line 6: ./arcajs.aarch64: No such file or directory"
check "a SEGV exit is a crash too" "$(toast)" "error|errors|Asteroludi closed with an error|The port itself crashed|"
fresh
port 0 3 "${NOISE}
Error: no game data"
check "an error line alone: report, no toast" "$(toast) $(count "${Q}")" " 1"
fresh
OFFLINE="curl: (6) Could not resolve host: github.com
Error: download failed"
rm -f "${TMP}/route"
port 1 4 "${NOISE}
${OFFLINE}"
check "a download with no network: needs the internet" "$(toast)" \
  "error|errors|Asteroludi needs the internet|Connect once and open it again|"
fresh
echo "default via 192.168.3.1 dev wlan0" >"${TMP}/route"
port 1 4 "${NOISE}
${OFFLINE}"
check "the same with a network now: the port's own error line" "$(toast)" \
  "error|errors|Asteroludi: the port's own error|Error: download failed|"
fresh
port 1 6 "${NOISE}
./asteroludi.aarch64: error while loading shared libraries: libfoo.so.3: cannot open shared object file: No such file or directory"
check "a library the port lacks: named" "$(toast)" \
  "error|errors|Asteroludi: the port lacks a library|libfoo.so.3 should come with the port itself|"
fresh
port 1 30 "${NOISE}
[2026-12-10 21:40:02] FATAL: could not open /storage/roms/ports/asteroludi/data/main.pak"
check "any other failure with exit 1: the port's line, paths shortened" "$(toast)" \
  "error|errors|Asteroludi: the port's own error|FATAL: could not open main.pak|"
fresh
port 1 30 "${NOISE}"
check "exit 1 with no failure line: the code and the log" "$(toast)" \
  "error|errors|Asteroludi: the port's own error|Exit 1, see /var/log/exec.log|"
fresh
port 0 2 "${NOISE}
FATAL: no display"
check "exit 0 but a hard failure line at once: the line" "$(toast)" \
  "error|errors|Asteroludi: the port's own error|FATAL: no display|"
fresh
port 0 120 "${NOISE}
FATAL: shader cache full"
check "exit 0 after a long run with a failure line: no toast" "$(toast)" ""
fresh
port 0 40 "${NOISE}"
check "a good run: no toast" "$(toast)" ""
echo "system.error_reports=0" >>"${CFG}"
echo "system.language=pt_BR" >>"${CFG}"
port 0 120 "${NOISE}
Segmentation fault (core dumped)"
check "reports off: the toast, in the system language, and no report" "$(toast) $(count "${Q}")" \
  "error|errors|Asteroludi fechou com erro|O próprio port travou| 0"
port 0 3 "${NOISE}
gmloader/main.cpp:160: Failure opening APK '/storage/roms/ports/lostpotato/game.port': No such file"
check "no game files, in Portuguese" "$(toast)" \
  "error|errors|Asteroludi precisa dos arquivos do jogo|Copie-os para roms/ports/lostpotato|"
port 1 30 "${NOISE}
FATAL: no display"
check "the port's own error, in Portuguese" "$(toast)" \
  "error|errors|Asteroludi: erro do próprio port|FATAL: no display|"
port 1 6 "${NOISE}
./a: error while loading shared libraries: libfoo.so.3: cannot open shared object file: No such file or directory"
check "a missing library, in Portuguese" "$(toast)" \
  "error|errors|Asteroludi: falta uma biblioteca do port|libfoo.so.3 devia vir com o próprio port|"
report game 139 42 0 n64 retroarch mupen64plus_next -- /storage/roms/n64/x.z64
check "reports off: a game still sends nothing" "$(count "${Q}")" "0"
sed -i '/^system.error_reports=/d; /^system.language=/d' "${CFG}"
fresh

# --- games: a program the user copies in, the command whole ---
pico() {
  printf 'old run: error\n' >"${R}/var/log/exec.log"
  local offset
  offset=$(stat -c %s "${R}/var/log/exec.log")
  printf '%b' "$2" >>"${R}/var/log/exec.log"
  report game "$1" 1 "${offset}" pico-8 pico8 pico8 -- /storage/roms/pico-8/Splore.png -Ppico-8 --core=pico8 --emulator=pico8 \
    '--controllers= -p1index 0 -p1guid 19003982010000008811000088010000 '
}
pico 127 "chmod: cannot access '/storage/roms/pico-8//pico8_64': No such file or directory\n/usr/bin/start_pico8.sh: line 48: /storage/roms/pico-8//pico8_64: No such file or directory\n"
check "PICO-8 without its program: the user's to add, no report" "$(count "${Q}")" "0"
pico 1 'error: cart failed\n'
check "PICO-8 failing otherwise is reported" "$(count "${Q}")" "1"
F=$(find "${Q}" -name '*.txt' | head -n 1)
check "its command keeps the controller options" "$(sed -n '/^--- command ---$/{n;p}' "${F}")" \
  "runemu.sh '/storage/roms/pico-8/Splore.png' '-Ppico-8' '--core=pico8' '--emulator=pico8' '--controllers= -p1index 0 -p1guid 19003982010000008811000088010000 '"

# --- the launcher with no screen yet: a report only if none comes ---
mkdir -p "${R}/run" "${R}/sys/class/drm/card0-DSI-1"
echo disconnected >"${R}/sys/class/drm/card0-DSI-1/status"
rm -f "${Q:?}"/*.txt "${R:?}/storage/.cache/error-reports/seen" "${R:?}/storage/.cache/error-reports/today"
printf '[ 51.2] host archr-launcher-session[3491]: archr-launcher: The video driver did not add any displays\n' >"${TMP}/journal"
fake swaymsg 'printf "[\n  {\n    \"name\": \"DSI-1\",\n    \"active\": true\n  }\n]\n"'
ARCHR_ERROR_REPORT_DISPLAY_WAIT=1 report launcher 1
check "a screen that comes late: no report" "$(count "${Q}")" "0"
fake swaymsg 'printf "[]\n"'
ARCHR_ERROR_REPORT_DISPLAY_WAIT=1 report launcher 1
check "no screen at all: reported" "$(count "${Q}")" "1"
F=$(find "${Q}" -name '*.txt' | head -n 1)
check "with the connectors" "$(grep -c '^card0-DSI-1/status: disconnected$' "${F}")" "1"
exec 8>"${R}/run/archr-error-report.display" && flock -n 8
rm -f "${Q:?}"/*.txt "${R:?}/storage/.cache/error-reports/seen"
ARCHR_ERROR_REPORT_DISPLAY_WAIT=1 report launcher 1
check "while one reporter waits, the session's next tries leave it to it" "$(count "${Q}")" "0"
exec 8>&-

eval "$(sed -n '/^normalize() {/,/^}/p' "${SCRIPT}")"
check "a signature line keeps file names, not paths or numbers" \
  "$(normalize <<<'Segmentation fault at /a/b/c.so 0x12 pid 77')" "Segmentation fault at c.so # pid #"

# runemu.sh: every port run goes to the reporter (it decides), other games
# only when they exit with an error.
# --- the game file: size, space taken and first bytes, and what a .cue/.m3u names ---
rm -f "${Q:?}"/*.txt "${R:?}/storage/.cache/error-reports/seen" "${R:?}/storage/.cache/error-reports/today"
mkdir -p "${R}/storage/roms/psx"
printf 'Dino Crisis.cue\r\n#a note\r\nMissing.cue\r\n' >"${R}/storage/roms/psx/Dino.m3u"
printf 'FILE "Dino Crisis.bin" BINARY\n  TRACK 01 MODE2/2352\n    INDEX 01 00:00:00\n' >"${R}/storage/roms/psx/Dino Crisis.cue"
truncate -s 1M "${R}/storage/roms/psx/Dino Crisis.bin"
report game 1 2 0 psx retroarch pcsx_rearmed -- /storage/roms/psx/Dino.m3u -Ppsx --core=pcsx_rearmed --emulator=retroarch
F=$(find "${Q}" -name '*.txt' | head -n 1)
GF=$(sed -n '/^--- game file ---$/,/^--- /p' "${F}")
check "the m3u listed" "$(grep -c '^Dino.m3u: [0-9]* bytes' <<<"${GF}")" "1"
check "the cue it names" "$(grep -c '^Dino Crisis.cue: [0-9]* bytes' <<<"${GF}")" "1"
check "the bin, sparse: no blocks, zeros" "$(grep '^Dino Crisis.bin:' <<<"${GF}")" \
  "Dino Crisis.bin: 1048576 bytes, 0 blocks of 512 allocated, starts 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00"
check "a named file that is not there" "$(grep -c '^Missing.cue: not found$' <<<"${GF}")" "1"

# --- a KILL counts only with an OOM during the run (42 s here) ---
rm -f "${Q}"/*.txt "${R}/storage/.cache/error-reports/today" "${R}/storage/.cache/error-reports/seen"
mkdir -p "${R}/proc"
echo "1000.00 3000.00" >"${R}/proc/uptime"
echo "[  99.0] Out of memory: Killed process 900 (reVC)" >"${TMP}/dmesg"
game 137 'Killed\n' 'Re-Volt.z64'
check "an OOM of an earlier game is not this run's" "$(count "${Q}")" "0"
echo "[ 980.5] Out of memory: Killed process 901 (retroarch)" >>"${TMP}/dmesg"
game 137 'Killed\n' 'Re-Volt.z64'
check "an OOM during the run is" "$(count "${Q}")" "1"
rm -f "${R}/proc/uptime"
# printk.time off (the R36S): the lines get their times for the read only.
rm -f "${Q}"/*.txt "${R}/storage/.cache/error-reports/today" "${R}/storage/.cache/error-reports/seen"
PT="${R}/sys/module/printk/parameters/time"
mkdir -p "${PT%/*}"
echo N >"${PT}"
echo "1000.00 3000.00" >"${R}/proc/uptime"
printf '[  99.0] Out of memory: Killed process 900 (reVC)\n' >"${TMP}/dmesg-timed"
fake dmesg 'if [ "$(cat "'"${PT}"'")" = Y ]; then cat "'"${TMP}"'/dmesg-timed"; else sed "s/^\[[^]]*\] //" "'"${TMP}"'/dmesg-timed"; fi'
game 137 'Killed\n' 'Re-Volt.z64'
check "printk.time off: an earlier OOM is not this run's" "$(count "${Q}")" "0"
check "printk.time back to N" "$(cat "${PT}")" "N"
printf '[ 980.5] Out of memory: Killed process 901 (retroarch)\n' >>"${TMP}/dmesg-timed"
game 137 'Killed\n' 'Re-Volt.z64'
check "printk.time off: an OOM during the run is" "$(count "${Q}")" "1"
fake dmesg 'cat "'"${TMP}"'/dmesg" 2>/dev/null'
rm -f "${R}/proc/uptime" "${PT}"

BLOCK=$(sed -n "/^### A port's script usually exits 0/,/^fi$/p" "${SCRIPTS}/runemu.sh")
runemu_report() {
  local PLATFORM=$1 ret_error=$2 ROMNAME=/storage/roms/ports/A.sh EMULATOR=x CORE=y RUN_OFFSET=10 RUN_START=0 SECONDS=7
  local ARGV=("${ROMNAME}" -Pports)
  get_setting() { echo 1; }
  : >"${TMP}/runs"
  PATH="${B}:${PATH}" eval "${BLOCK}"
  sed 's/^.*archr-error-report //' "${TMP}/runs"
}
fake systemd-run 'echo "$*" >>"'"${TMP}"'/runs"'
check "runemu: a port that exited 0 still goes" "$(runemu_report ports 0)" "port 0 7 10 /storage/roms/ports/A.sh -- /storage/roms/ports/A.sh -Pports"
check "runemu: a game that exited 0 does not" "$(runemu_report gb 0)" ""
check "runemu: a game that failed does" "$(runemu_report gb 139)" "game 139 7 10 gb x y -- /storage/roms/ports/A.sh -Pports"

# --- a failed update brings the end of its log (own queue and day) ---
rm -f "${Q:?}"/*.txt "${R:?}/storage/.cache/error-reports/seen" "${R:?}/storage/.cache/error-reports/today"
fake systemctl 'printf "Result=exit-code\nExecMainCode=1\nExecMainStatus=1\nNRestarts=0\nFragmentPath=/run/systemd/transient/archr-update.service\n"'
printf 'archr-update: {"phase":"error","reason":"keyring"}\n' >"${TMP}/journal"
printf '2026-11-25 22:25:00 sync\n==> ERROR: keyring file archr.gpg not found\n' >"${R}/storage/.config/archr-update.log"
report unit archr-update.service
check "a failed update brings the end of its log" \
  "$(cat "${Q}"/*.txt 2>/dev/null | grep -A2 -- '--- archr-update.log' | grep -c 'archr.gpg not found')" "1"

# --- sway down: why, in its own log, and who has the display ---
rm -f "${Q:?}"/*.txt "${R:?}/storage/.cache/error-reports/seen" "${R:?}/storage/.cache/error-reports/today"
fake systemctl 'printf "Result=exit-code\nExecMainCode=1\nExecMainStatus=1\nNRestarts=3\nFragmentPath=/usr/lib/systemd/system/sway.service\n"'
printf 'sway.service: Main process exited, code=exited, status=1/FAILURE\n' >"${TMP}/journal"
printf '00:00:00.101 [ERROR] [wlr] [libseat] Could not open seat\n' >"${R}/var/log/sway.log"
mkdir -p "${R}/proc/4321/fd" "${R}/proc/4400/fd"
ln -s /dev/dri/card0 "${R}/proc/4321/fd/9"; ln -s /dev/null "${R}/proc/4400/fd/0"
printf '/usr/bin/sway\0-V\0' >"${R}/proc/4321/cmdline"; printf 'Name:\tsway\nPPid:\t77\n' >"${R}/proc/4321/status"
printf '0::/system.slice/other.service\n' >"${R}/proc/4321/cgroup"
printf 'sleep\0' >"${R}/proc/4400/cmdline"
report unit sway.service
check "sway down: the end of its log" "$(cat "${Q}"/*.txt | grep -A2 -- '--- sway.log' | grep -c 'Could not open seat')" "1"
check "sway down: who has the display" "$(cat "${Q}"/*.txt | sed -n '/^--- display held by/{n;p}')" "4321 (parent 77, /system.slice/other.service): /usr/bin/sway -V"
check "sway down: nobody else listed" "$(cat "${Q}"/*.txt | grep -c '^4400 ')" "0"
check "sway down: seatd's lines" "$(grep -c -- '--- journal of seatd.service' "${Q}"/*.txt)" "1"
rm -rf "${R:?}/proc/4321" "${R:?}/proc/4400"

# --- the launcher's black box: its last lines in a section of their own ---
rm -f "${Q:?}"/*.txt "${R:?}/storage/.cache/error-reports/seen" "${R:?}/storage/.cache/error-reports/today"
fake systemctl 'printf "Result=exit-code\nExecMainCode=1\nExecMainStatus=1\nNRestarts=0\nFragmentPath=/usr/lib/systemd/system/archr-x.service\n"'
{
  for i in $(seq 1 250); do echo "[ ${i}.0] host archr-launcher-session[9]: archr-launcher: line ${i}"; done
  echo "[ 300.0] host archr-launcher-session[9]: archr-launcher: Cover x: cannot open"
  echo "[ 301.0] host archr-launcher-session[9]: archr-launcher: blackbox: launcher 0.13.1 | Mali-G31 | up 400 s, launcher 300 s"
  for i in $(seq 1 15); do
    echo "[ $((301 + i)).0] host archr-launcher-session[9]: archr-launcher: blackbox: anon $((200 + i * 35)) MB | Settings failed page ${i}"
  done
} >"${TMP}/journal"
report launcher 137
F=$(find "${Q}" -name '*.txt' | head -n 1)
check "black box: the header and the last 12 lines" \
  "$(sed -n '/^--- launcher black box/,/^--- /p' "${F}" | grep -c 'archr-launcher: blackbox')" "13"
check "black box: the newest line is there" "$(grep -c 'anon 725 MB' "${F}")" "1"
check "black box: before the journal (the size cap cuts the end)" \
  "$(grep -n '^--- launcher' "${F}" | head -n 1 | grep -c 'black box')" "1"
check "black box: not in the journal's 200 lines" \
  "$(sed -n '/^--- launcher journal/,/^--- session/p' "${F}" | grep -c 'blackbox')" "0"
check "black box: the journal keeps 200 other lines" \
  "$(sed -n '/^--- launcher journal/,/^--- session/p' "${F}" | grep -c 'archr-launcher: ')" "200"
grep -v blackbox "${TMP}/journal" >"${TMP}/journal.plain" && mv "${TMP}/journal.plain" "${TMP}/journal"
report launcher 137
check "black box: not in the signature (same crash without it: one report)" "$(count "${Q}")" "1"


# --- Spotify (Arch Player): the Soloist key and the Web API tokens never leave ---
rm -f "${Q:?}"/*.txt "${R:?}/storage/.cache/error-reports/seen" "${R:?}/storage/.cache/error-reports/today"
SP="${R}/storage/.config/arch-player/spotify"
mkdir -p "${SP}/data"
SKEY=f00dfacecafe0123456789abcdef4242
SACC=BQDx9f3Kq2Lm7Np0Rs4Tv8Wy1Za5Bc6De-Fg_Hi
SREF=AQCw2e4r6t8y0u1i3o5p7a9s-d_fGhJkLzXcVbNm
SBEARER=eyJfakeBearerFromSomewhereElse_0123456789
printf '%s\n' "${SKEY}" >"${SP}/data/soloist.api_key"
printf '{"access":"%s","refresh":"%s","expires_at":1,"first_login":1}\n' "${SACC}" "${SREF}" >"${SP}/webapi.json"
game 139 "soloist: blob ${SKEY} rejected\nwebapi: got ${SREF} and ${SACC}\nAuthorization: Bearer ${SBEARER}\nSegmentation fault at 0x7f00beef\n" "Spotify Crash (USA).z64"
F=$(find "${Q}" -name '*.txt' | head -n 1)
check "spotify: a report was queued" "$(count "${Q}")" "1"
check "spotify: no key, no token, no bearer" "$(grep -oF -e "${SKEY}" -e "${SACC}" -e "${SREF}" -e "${SBEARER}" "${F}" | sort -u | tr '\n' ' ')" ""
check "spotify: secrets marked" "$(grep -c '<secret>' "${F}")" "2"
# Soloist 2.0 keeps its key in data/credentials/api_key.
rm -f "${Q:?}"/*.txt "${R:?}/storage/.cache/error-reports/seen" "${R:?}/storage/.cache/error-reports/today" "${SP:?}/data/soloist.api_key"
SKEY2=0ddba11c0ffee0123456789abcdef77
mkdir -p "${SP}/data/credentials"
printf '%s\n' "${SKEY2}" >"${SP}/data/credentials/api_key"
game 139 "soloist: blob ${SKEY2} rejected\nSegmentation fault at 0x7f00beef\n" "Spotify Crash (USA).z64"
F=$(find "${Q}" -name '*.txt' | head -n 1)
check "spotify: the Soloist 2.0 key file is scrubbed too" "$(grep -cF "${SKEY2}" "${F}")" "0"
# Files under the Spotify folder are never attached, not even through a
# port folder that points there.
rm -f "${Q:?}"/*.txt "${R:?}/storage/.cache/error-reports/seen" "${R:?}/storage/.cache/error-reports/today"
printf 'soloist log marker-7d1e\n' >"${SP}/data/soloist.log"
mkdir -p "${R}/storage/roms/ports"
ln -sfn "${SP}" "${R}/storage/roms/ports/spot"
printf '#!/bin/bash\nGAMEDIR="/storage/roms/ports/spot"\nexit 1\n' >"${R}/storage/roms/ports/Spot.sh"
printf 'old\n' >"${R}/var/log/exec.log"
OFF=$(stat -c %s "${R}/var/log/exec.log")
printf 'Segmentation fault\n' >>"${R}/var/log/exec.log"
report port 139 5 "${OFF}" /storage/roms/ports/Spot.sh --
check "spotify: no file of its folder in a port report" "$(cat "${Q}"/*.txt 2>/dev/null | grep -c 'marker-7d1e')" "0"
rm -rf "${SP:?}" "${R:?}/storage/roms/ports/spot" "${R:?}/storage/roms/ports/Spot.sh"

# pstore records the kernel left compressed (*.enc.z, raw deflate): a whole
# one comes out as text; one the reset cut short keeps the part before the
# cut; one that is noise from the start is left out with a note.
eval "$(sed -n '/^pstore_text() {/,/^}/p' "${SCRIPT}")"
PS=$(mktemp -d)
python3 - "${PS}" <<'PY'
import sys, zlib
d = sys.argv[1]
text = "".join("[%6d.000000] Unable to handle kernel NULL pointer line %d\n" % (n, n) for n in range(400)).encode()
c = zlib.compressobj(6, zlib.DEFLATED, -15)
z = c.compress(text) + c.flush()
open(d + "/whole.enc.z", "wb").write(z)
cut = bytearray(z)
for i in range(len(cut) // 2, len(cut)):
    cut[i] = 0xff
open(d + "/cut.enc.z", "wb").write(bytes(cut))
open(d + "/noise.enc.z", "wb").write(b"\xff" * 512)
PY
check "pstore: whole record decompressed" "$(pstore_text "${PS}/whole.enc.z" | grep -c 'Unable to handle')" "400"
got=$(pstore_text "${PS}/cut.enc.z")
check "pstore: cut record keeps its first line" "$(grep -c 'NULL pointer line 0$' <<<"${got}")" "1"
check "pstore: cut record says where it stops" "$(grep -c 'record cut short here' <<<"${got}")" "1"
check "pstore: noise left out with a note" "$(pstore_text "${PS}/noise.enc.z" | grep -c 'does not decompress')" "1"
rm -rf "${PS:?}"

# --- the Clássico's crash: the session names it, and it signs apart ---
# After 3 failures in a row the session has written launcher.ui=full
# already: the report goes by what the session says, the state by the key.
find "${R}/storage/.cache/error-reports" -mindepth 1 -delete
printf "thread 'main' panicked at src/main.rs:10:5\n" >"${TMP}/journal"
report launcher 101
printf 'launcher.ui=full\n' >>"${CFG}"
ARCHR_LAUNCHER_UI=minimal report launcher 101
check "the Clássico's crash is a report of its own" "$(count "${Q}")" "2"
L=$(grep -l '^what: archr-launcher-mini$' "${Q}"/*.txt | head -n 1)
check "the Clássico, by name" "$(sed -n 's/^launcher: //p' "${L:-/dev/null}" | head -n 1)" "minimal"
check "the state says what launcher.ui says" "$(sed -n 's/^launcher: //p' "${L:-/dev/null}" | tail -n 1)" "full"
sed -i '/^launcher\.ui=/d' "${CFG}"

exit ${FAILED}
