#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Run the UI launch and deferred block with a journal that emits a frame
# only after the runner has asked for both RK3562 units.
set -eu
pkg=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export tmp
mkdir "$tmp/bin"
sed -n '/^log() {/,/^}/p; /^log "Starting ${UI_SERVICE}/,/^# Detached:/p' \
    "$pkg/sources/autostart" >"$tmp/phase"
sed "s|/storage/.config/profile.d/090-ui_service|$tmp/units|" \
    "$pkg/../../hardware/quirks/platforms/RK3562/090-ui_service" | sh
cat >"$tmp/bin/journalctl" <<'SH'
#!/bin/bash
printf '%s\n' "$@" >"$tmp/args"
if [[ $mode == unavailable ]]; then exit 1; fi
echo "$$" >"$tmp/pid"
echo ready >"$tmp/ready"
echo 'archr-launcher: first frame 250 ms'
exec sleep 30
SH
chmod +x "$tmp/bin/journalctl"
cat >"$tmp/runner" <<'SH'
. "$tmp/units"
BOOTLOG=$tmp/log
DEFERRED=(network led)
systemctl() { echo "$*" >"$tmp/start"; }
date() { touch "$tmp/date"; }
renice() { :; }
ionice() { :; }
run_common() {
    if [[ $mode == drawn && ! -e $tmp/ready ]]; then touch "$tmp/early"; fi
    echo "$1" >>"$tmp/ran"
}
. "$tmp/phase"
wait
SH
export PATH="$tmp/bin:$PATH"
for mode in drawn unavailable; do
    rm -f "$tmp"/{ready,ran,args,log}
    mode=$mode timeout 4 bash "$tmp/runner"
    [[ $(<"$tmp/start") == 'start sway.service archr-launcher-session.service' ]]
    [[ $(sort "$tmp/ran") == $'led\nnetwork' ]]
    [[ ! -e $tmp/early ]] || { echo 'FAIL phase C ran before the frame'; exit 1; }
    [[ $(awk '/^-u$/ {getline; print}' "$tmp/args") == $'sway.service\narchr-launcher-session.service' ]]
    grep -q 'first frame' "$tmp/args"
    [[ ! -e $tmp/date ]]
    grep -Eq '\[[0-9]+\.[0-9]+\]: Autostart: Starting ' "$tmp/log"
    if [[ $mode == drawn ]]; then
        grep -q 'UI drawn: phase C' "$tmp/log"
    elif grep -q 'UI drawn: phase C' "$tmp/log"; then
        echo 'FAIL reported a frame when the journal was unavailable'
        exit 1
    fi
    echo "ok phase C: $mode"
done
if kill -0 "$(<"$tmp/pid")" 2>/dev/null; then echo 'FAIL journal follower left running'; exit 1; fi
