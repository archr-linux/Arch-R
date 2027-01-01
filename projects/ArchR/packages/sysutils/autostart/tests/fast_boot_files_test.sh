#!/bin/bash
# A fast boot starts the UI on the profile.d files of the boot before. A
# reset right after they were written can bring them back empty: then
# UI_SERVICE named nothing and the screen stayed black.
#   bash projects/ArchR/packages/sysutils/autostart/tests/fast_boot_files_test.sh
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SRC="$(dirname "${HERE}")/sources/autostart"
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
FAILED=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got [$2] want [$3]"; FAILED=1; fi; }
mkdir -p "${TMP}/storage/.config/profile.d" "${TMP}/storage/.cache"
UI="${TMP}/storage/.config/profile.d/090-ui_service"
printf '. "%s" 2>/dev/null\n' "${UI}" >"${TMP}/profile"

# The start of the UI, as the script does it.
sed -n '/^### Re-source the profile/,/^systemctl start/p' "${SRC}" |
  sed -e "s#/etc/profile#${TMP}/profile#; s# &\$##; s#/storage/\.c#${TMP}/storage/.c#g" >"${TMP}/start"
grep -q 'systemctl start' "${TMP}/start" || { echo "FAIL the UI's start was not found"; exit 1; }
start() {
  : >"${TMP}/calls"
  env -u UI_SERVICE T="${TMP}" UI="${UI}" BOOTLOG="${TMP}/log" bash -c '
    log() { :; }
    run_quirks() { echo quirks >>"$T/calls"; echo "UI_SERVICE=\"sway.service ui.service\"" >"$UI"; }
    systemctl() { echo "systemctl $*" >>"$T/calls"; }
    . "$T/start"' 2>/dev/null
  tr '\n' ';' <"${TMP}/calls"
}
echo 'UI_SERVICE="sway.service ui.service"' >"${UI}"
check "good file: no quirks before the UI" "$(start)" "systemctl start sway.service ui.service;"
: >"${UI}"
check "empty file: quirks first, then the UI" "$(start)" "quirks;systemctl start sway.service ui.service;"
head -c 77 /dev/zero >"${UI}"
check "zeros: quirks first, then the UI" "$(start)" "quirks;systemctl start sway.service ui.service;"

# /etc/profile sets a file with zeros aside as .broken, whichever it is.
echo 'UI_SERVICE="sway.service ui.service"' >"${UI}"
DEVICE="${UI%/*}/001-device_config"
: >"${DEVICE}.broken"
check "another file set aside: quirks first" "$(start)" "quirks;systemctl start sway.service ui.service;"
echo ok >"${DEVICE}"; : >"${DEVICE}.broken"
check "set aside once and written since: no quirks" "$(start)" "systemctl start sway.service ui.service;"

: >"${UI%/*}/055-old.broken"
check "one no quirk writes: quirks first" "$(start)" "quirks;systemctl start sway.service ui.service;"
check "and only once, not at every boot" "$(start)" "systemctl start sway.service ui.service;"
check "kept, out of the way" "$(ls "${TMP}/storage/.cache" | grep 055)" "055-old.broken"

# The mark of a finished boot only after the files reached the card.
sed -n '/^fast_done() {/,/^}/p' "${SRC}" >"${TMP}/done"
echo 'UI_SERVICE="sway.service ui.service"' >"${UI}"
got=$(T="${TMP}" FAST_SIG="${TMP}/storage/.cache/sig" FAST_PENDING="${TMP}/storage/.cache/pending" bash -c '
  fast_sig() { echo 1; }
  sync() { [ -e "$FAST_SIG" ] && echo "mark first"; case " $* " in *090-ui_service*) echo synced ;; *) echo "sync $*" ;; esac; }
  sed "s#/storage/.config#$T/storage/.config#g" "$T/done" >"$T/done2"; . "$T/done2"
  : >"$FAST_PENDING"; fast_done; [ -s "$FAST_SIG" ] && [ ! -e "$FAST_PENDING" ] && echo marked' | tr '\n' ';')
check "files synced before the mark" "${got}" "synced;marked;"
exit "${FAILED}"
