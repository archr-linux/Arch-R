#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2027-present ArchR (https://github.com/archr-linux/Arch-R)
# Host test for the ports that draw straight on the display (runemu.sh
# port_screen_wanted, port_screen_learn) and for archr-own-screen:
#   bash projects/ArchR/packages/archr/tests/runemu_port_screen_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
S="${HERE}/../sources/scripts"
RUNEMU="${S}/runemu.sh"
FAILED=0
TMP=$(mktemp -d)
trap 'rm -rf "${TMP:?}"' EXIT
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; FAILED=1; fi; }
eval "$(sed -n '/^function port_dir() {/,/^}/p; /^function port_title() {/,/^}/p; /^function port_compat_toast() {/,/^}/p
  /^PORT_SCREEN_SIGNS=/p; /^function port_screen_wanted() {/,/^}/p; /^function port_screen_learn() {/,/^}/p' "${RUNEMU}")"
log() { :; }
get_setting() { echo pt_BR; }
archr-toast() { echo "$*" >>"${TMP}/toasts"; }
PORT_SCREEN_STATE="${TMP}/state"
OUTPUT_LOG="${TMP}/exec.log"
P="${TMP}/ports"
SIGN="[KMS present/ERROR]: KMS: surface 3: frame not shown: drmModeSetCrtc failed (-13); is another program holding the screen (DRM master)?"
mkdir -p "${P}/horizon"
printf '#!/bin/bash\nGAMEDIR="/$directory/ports/horizon"\n' >"${P}/Horizon.sh"
wanted() { port_screen_wanted "${P}/Horizon.sh" && echo yes || echo no; }
learn() { # output, seconds, exit, [own screen]
  echo "older line" >"${OUTPUT_LOG}"; local at; at=$(stat -c %s "${OUTPUT_LOG}")
  echo "$1" >>"${OUTPUT_LOG}"; PORT_SCREEN=${4:-0}
  : >"${TMP}/toasts"; port_screen_learn "${P}/Horizon.sh" "${at}" "$2" "$3"
}
check "a port like any other" "$(wanted)" no
learn "all fine" 60 0; check "no message: nothing learnt" "$(wanted) $(wc -l <"${TMP}/toasts")" "no 0"
learn "Failed to acquire DRM master: Device or resource busy" 60 0; check "a hub's own message is not it" "$(wanted)" no
learn "${SIGN}" 284 0; check "screen denied: its own from the next run, and a notice" "$(wanted) $(wc -l <"${TMP}/toasts")" "yes 1"
check "the notice names the port" "$(cat "${TMP}/toasts")" "info errors Horizon Na próxima vez abre com a tela só para ele"
learn "all fine" 284 0 1; check "it drew: stays" "$(wanted)" yes
learn "x" 5 143 1; check "closed by a signal: stays" "$(wanted)" yes
learn "x" 5 137 1; learn "x" 5 137 1; check "ended by the memory guard: stays" "$(wanted)" yes
learn "x" 5 1 1; check "fails at once, once (its files are missing): stays" "$(wanted)" yes
learn "x" 60 0 1; learn "x" 5 1 1; check "a good run in between: counts from the start" "$(wanted)" yes
learn "x" 5 139 1; check "fails at once twice in a row: as any other again" "$(wanted)" no
learn "${SIGN}" 60 0; check "and is not sent there again" "$(wanted) $(wc -l <"${TMP}/toasts")" "no 0"
touch -d '+1 minute' "${P}/Horizon.sh"; learn "${SIGN}" 60 0; check "a new version of the port gets another chance" "$(wanted)" yes
rm -rf "${PORT_SCREEN_STATE:?}"; echo "${SIGN}" >"${P}/horizon/log.txt"
check "its log of an earlier run says it: on the first run already" "$(wanted)" yes
rm -f "${P}/horizon/log.txt"; check "and is remembered" "$(wanted)" yes
rm -rf "${PORT_SCREEN_STATE:?}"; echo "drmModeSetCrtc falhou: Permission denied (outro processo e' master do DRM?)" >"${P}/horizon/game.log"
check "another port's words for it" "$(wanted)" yes

mkdir "${TMP}/bin"
cat >"${TMP}/bin/python3" <<'STUB'
#!/bin/bash
D=$(dirname "$(dirname "$0")")
[ -e "${D}/refuses" ] && exit 1
[ -e "${D}/stays" ] || echo tty3 >"${D}/active"
echo tty3
STUB
printf '#!/bin/bash\n:\n' >"${TMP}/bin/sleep"
printf '#!/bin/bash\necho back >>"%s/back"\n' "${TMP}" >"${TMP}/bin/archr-vt-back"
chmod +x "${TMP}"/bin/*
own() { rm -f "${TMP}"/{refuses,stays,back}; [ -n "${1:-}" ] && : >"${TMP}/$1"; echo tty1 >"${TMP}/active"
  PATH="${TMP}/bin:${PATH}" ARCHR_VT_ACTIVE="${TMP}/active" bash "${S}/archr-own-screen" 2>/dev/null; echo "$? $(cat "${TMP}/active") $([ -e "${TMP}/back" ] && echo back)"; }
check "a spare terminal is in front" "$(own)" "0 tty3 "
check "no terminal: says so" "$(own refuses)" "1 tty1 "
check "sway does not let go: says so and takes it back" "$(own stays)" "1 tty1 back"
check "the ports branch asks, the launch takes the screen, the end learns" \
  "$(grep -cE '^ +port_screen_wanted "\$\{ROMNAME\}" && PORT_SCREEN=1$|^ +archr-own-screen |^ +port_screen_learn ' "${RUNEMU}")" 3
exit "${FAILED}"
