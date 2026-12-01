#!/bin/bash
# Host test for archr-remote-support with a fake upterm, curl, systemd-run,
# systemctl, ip, getent and archr-osd: no internet, the unit it starts, the
# inbox file (name and text), the state the launcher reads, the guests
# counted from upterm's log, the pill over a game, the deadline, a stop, the
# relay and the inbox failing, and that nothing but the state is left.
#   bash projects/ArchR/packages/archr/tests/archr_remote_support_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT="${HERE}/../sources/scripts/archr-remote-support"
TMP=$(mktemp -d)
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "${TMP}"' EXIT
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

BIN="${TMP}/bin"
LOG="${TMP}/calls"
mkdir -p "${BIN}" "${TMP}/share"
echo "ssh-ed25519 AAAA team" >"${TMP}/share/authorized_keys"
echo "uptermd.upterm.dev ssh-ed25519 AAAA relay" >"${TMP}/share/known_hosts"

# ip: a default route unless NO_ROUTE; getent: names unless NO_DNS.
cat >"${BIN}/ip" <<'EOF'
#!/bin/bash
# As BusyBox prints it: every route, the default one only when there is one.
[ -n "${NO_ROUTE:-}" ] || echo "default via 192.168.3.1 dev wlan0"
echo "192.168.3.0/24 dev wlan0 scope link"
EOF
cat >"${BIN}/getent" <<'EOF'
#!/bin/bash
[ -z "${NO_DNS:-}" ] && echo "1.2.3.4 $2"
EOF
# systemctl: is-active reads ACTIVE; stop is recorded.
cat >"${BIN}/systemctl" <<'EOF'
#!/bin/bash
echo "systemctl $*" >>"${CALLS}"
[ "$1" = is-active ] && { [ -n "${ACTIVE:-}" ]; exit; }
exit 0
EOF
cat >"${BIN}/systemd-run" <<'EOF'
#!/bin/bash
printf 'systemd-run' >>"${CALLS}"; printf ' %s' "$@" >>"${CALLS}"; echo >>"${CALLS}"
EOF
# upterm: "host" starts a sleeper (the session) and prints its JSON;
# "session stop" kills it. HOST_FAILS makes host fail.
cat >"${BIN}/upterm" <<'EOF'
#!/bin/bash
echo "upterm $1 $2 HOME=${HOME} STATE=${XDG_STATE_HOME}" >>"${CALLS}"
case "$1 ${2:-}" in
  "host "*)
    [ -n "${HOST_FAILS:-}" ] && { echo "dial tcp: no route" >&2; exit 1; }
    printf '%s\n' "$*" >"${FAKE}/host-args"
    mkdir -p "${XDG_STATE_HOME}/upterm"
    : >"${XDG_STATE_HOME}/upterm/upterm.log"
    sleep 300 &
    echo $! >"${FAKE}/session-pid"
    printf '{\n  "status": "ready",\n  "pid": %s,\n  "sshCommand": "ssh SECRETid123@uptermd.upterm.dev",\n  "guestCount": 0\n}\n' $!
    ;;
  "session stop")
    kill "$(cat "${FAKE}/session-pid")" 2>/dev/null
    ;;
  "session info")
    # After a reconnect some relays give a new string (NEW_SSH file).
    ssh="ssh SECRETid123@uptermd.upterm.dev"
    [ -s "${FAKE}/new-ssh" ] && ssh=$(cat "${FAKE}/new-ssh")
    printf '{\n  "status": "ready",\n  "sshCommand": "%s",\n  "guestCount": 0\n}\n' "${ssh}"
    ;;
esac
EOF
# curl: keeps the URL and the body; answers CURL_CODE (201).
cat >"${BIN}/curl" <<'EOF'
#!/bin/bash
url="" data=""
while [ $# -gt 0 ]; do
  case "$1" in
    --data-binary) data=${2#@}; shift ;;
    http*) url=$1 ;;
  esac
  shift
done
echo "curl ${url}" >>"${CALLS}"
cp "${data}" "${FAKE}/put-body"
echo "${url}" >"${FAKE}/put-url"
printf '%s' "${CURL_CODE:-201}"
EOF
cat >"${BIN}/archr-osd" <<'EOF'
#!/bin/bash
echo "osd $*" >>"${FAKE}/osd"
EOF
cat >"${BIN}/archr-console-id" <<'EOF'
#!/bin/bash
echo e119e1afb0fc
EOF
chmod +x "${BIN}"/*

reset() {
  rm -rf "${TMP}/run" "${TMP}/fake"
  mkdir -p "${TMP}/fake"
  : >"${LOG}"
}
export CALLS="${LOG}" FAKE="${TMP}/fake"
export PATH="${BIN}:${PATH}"
export ARCHR_REMOTE_SUPPORT_DIR="${TMP}/run" ARCHR_REMOTE_SUPPORT_SHARE="${TMP}/share"
export ARCHR_REMOTE_SUPPORT_URL="https://inbox.test/api/reports"
export ARCHR_REMOTE_SUPPORT_UPTERM="${BIN}/upterm" ARCHR_REMOTE_SUPPORT_OSD="${BIN}/archr-osd"
export ARCHR_REMOTE_SUPPORT_CURRENT_GAME="${TMP}/current-game"
export ARCHR_REMOTE_SUPPORT_TICK=0.2
export ARCHR_REMOTE_SUPPORT_RECHECK=0
rs() { bash "${SCRIPT}" "$@"; }
state() { sed -n "s/^$1=//p" "${TMP}/run/state"; }
wait_for() { # SECONDS COMMAND...
  local n=$(($1 * 10))
  shift
  while [ "${n}" -gt 0 ]; do
    "$@" 2>/dev/null && return 0
    sleep 0.1
    n=$((n - 1))
  done
  return 1
}

# --- start ---
reset
NO_ROUTE=1 rs start
check "offline: exit 3" "$?" "3"
check "offline: the state says so" "$(state state) $(state reason)" "error offline"
check "offline: no unit" "$(grep -c systemd-run "${LOG}")" "0"
reset
NO_DNS=1 rs start
check "no DNS: exit 3" "$?" "3"
reset
ARCHR_REMOTE_SUPPORT_TTL=120 ARCHR_LAUNCHER_VERSION=0.7.0 rs start
check "online: exit 0" "$?" "0"
check "online: connecting at once" "$(state state)" "connecting"
run_line=$(grep systemd-run "${LOG}")
check "the unit's name" "$(grep -c -- '--unit=archr-remote-support' <<<"${run_line}")" "1"
check "systemd kills it a minute after the deadline" "$(grep -o 'RuntimeMaxSec=[0-9]*' <<<"${run_line}")" "RuntimeMaxSec=180"
check "the test deadline reaches the unit" "$(grep -c -- '--setenv=ARCHR_REMOTE_SUPPORT_TTL=120' <<<"${run_line}")" "1"
check "the launcher's version reaches the unit" "$(grep -c -- '--setenv=ARCHR_LAUNCHER_VERSION=0.7.0' <<<"${run_line}")" "1"
check "the unit runs the supervisor" "${run_line##* }" "run"
reset
ACTIVE=1 rs start
check "already running: exit 0, nothing started" "$?:$(grep -c systemd-run "${LOG}")" "0:0"

# --- a session to its deadline ---
reset
echo "nes /roms/nes/game.nes" >"${TMP}/current-game"
ARCHR_REMOTE_SUPPORT_TTL=6 ARCHR_REMOTE_SUPPORT_GUEST_HOLD=2 ARCHR_LAUNCHER_VERSION=0.7.0 bash "${SCRIPT}" run 2>"${TMP}/err" &
RUN=$!
wait_for 5 grep -q '^state=ready' "${TMP}/run/state"
check "ready" "$(state state)" "ready"
code=$(state code)
check "the code: 6 of the alphabet" "$(grep -cxE '[ABCDEFGHJKMNPQRSTUVWXYZ23456789]{6}' <<<"${code}")" "1"
now=$(date +%s)
expires=$(state expires)
check "expires in the TTL" "$((expires - now <= 6 && expires - now >= 1))" "1"
check "no guest yet" "$(state guests)" "0"
check "the state has no connect string" "$(grep -c SECRET "${TMP}/run/state")" "0"
name=$(sed 's#.*/##' "${FAKE}/put-url")
check "the inbox name" "$(grep -cxE '[0-9]{4}-[0-9]{2}-[0-9]{2}_[0-9]{2}-[0-9]{2}-[0-9]{2}_e119e1afb0fc_[0-9a-f]{4}\.txt' <<<"${name}")" "1"
check "the name's hex is the text's" "${name: -8:4}" "$(sha256sum "${FAKE}/put-body" | cut -c 1-4)"
body=$(cat "${FAKE}/put-body")
check "body: event" "$(sed -n 1p <<<"${body}")" "event: support"
check "body: console" "$(grep '^console:' <<<"${body}")" "console: e119e1afb0fc"
check "body: code" "$(grep '^code:' <<<"${body}")" "code: ${code}"
check "body: expires" "$(grep '^expires:' <<<"${body}")" "expires: ${expires}"
check "body: launcher" "$(grep -c '^device: .* · launcher 0.7.0$' <<<"${body}")" "1"
check "body: the connect string" "$(grep '^ssh:' <<<"${body}")" "ssh: ssh SECRETid123@uptermd.upterm.dev"
check "the text is gone from the console once sent" "$(ls "${TMP}/run" | grep -c inbox)" "0"
args=$(cat "${FAKE}/host-args")
for flag in "--authorized-keys ${TMP}/share/authorized_keys" "--known-hosts ${TMP}/share/known_hosts" \
  --full-access --hide-client-ip --accept --detach "HOME=/storage"; do
  check "upterm host: ${flag%% *}" "$(grep -cF -- "${flag}" <<<"${args}")" "1"
done
check "upterm keeps its files in the run dir" "$(grep -c "upterm host --detach HOME=${TMP}/run/home STATE=${TMP}/run/state.d" "${LOG}")" "1"
check "nothing in the stderr has the string" "$(grep -c SECRET "${TMP}/err")" "0"
wait_for 3 grep -q 'support wait' "${FAKE}/osd"
check "a game open: the pill with the minutes (at least 1)" "$(head -n 1 "${FAKE}/osd")" "osd send support wait 1"
upterm_log="${TMP}/run/state.d/upterm/upterm.log"
echo '{"msg":"Client joined","client":"x"}' >>"${upterm_log}"
wait_for 3 grep -q '^guests=1' "${TMP}/run/state"
check "a guest joined" "$(state guests)" "1"
wait_for 3 grep -q 'support ok' "${FAKE}/osd"
check "the pill: the team is in" "$(tail -n 1 "${FAKE}/osd")" "osd send support ok"
echo '{"msg":"Client left","client":"x"}' >>"${upterm_log}"
sleep 0.3
check "a guest that just left still counts (one command at a time)" "$(state guests)" "1"
wait_for 3 grep -q '^guests=0' "${TMP}/run/state"
check "the guest left, after the hold" "$(state guests)" "0"
rm -f "${TMP}/current-game"
wait_for 3 grep -q 'support off' "${FAKE}/osd"
check "the game closed: the pill goes" "$(tail -n 1 "${FAKE}/osd")" "osd send support off"
osd_lines=$(wc -l <"${FAKE}/osd")
sleep 0.5
check "the pill is sent on changes only" "$(wc -l <"${FAKE}/osd")" "${osd_lines}"
wait "${RUN}"
check "the deadline ends it" "$(state state) $(state reason)" "ended expired"
check "the end goes to the inbox too" "$(sed -n 1p "${FAKE}/put-body") $(grep '^code:' "${FAKE}/put-body") $(grep '^reason:' "${FAKE}/put-body")" "event: support-end code: ${code} reason: expired"
check "the end has no connect string" "$(grep -c ssh "${FAKE}/put-body")" "0"
check "two PUTs: the session and its end" "$(grep -c '^curl' "${LOG}")" "2"
check "the session stopped" "$(grep -c 'upterm session stop' "${LOG}")" "1"
check "only the state is left" "$(ls -A "${TMP}/run")" "state"
check "the session's process is gone" "$(kill -0 "$(cat "${FAKE}/session-pid")" 2>/dev/null && echo alive)" ""

# --- a new connect string after a reconnect goes to the inbox again ---
reset
ARCHR_REMOTE_SUPPORT_TTL=60 bash "${SCRIPT}" run 2>"${TMP}/err" &
RUN=$!
wait_for 5 grep -q '^state=ready' "${TMP}/run/state"
sleep 0.5
check "the same string: published once" "$(grep -c '^curl' "${LOG}")" "1"
first_code=$(grep '^code:' "${FAKE}/put-body")
echo "ssh SECRETnew456@uptermd.upterm.dev" >"${FAKE}/new-ssh"
wait_for 5 grep -q SECRETnew456 "${FAKE}/put-body"
check "a new string: published again" "$(grep -c '^curl' "${LOG}")" "2"
check "the new string in the inbox" "$(grep -c '^ssh: ssh SECRETnew456@' "${FAKE}/put-body")" "1"
check "with the same code" "$(grep '^code:' "${FAKE}/put-body")" "${first_code}"
sleep 0.5
check "and only once" "$(grep -c '^curl' "${LOG}")" "2"
check "the new string never in the stderr" "$(grep -c SECRET "${TMP}/err")" "0"
kill -TERM "${RUN}"
wait "${RUN}"
rm -f "${FAKE}/new-ssh"

# --- a stop (TERM from systemctl stop) ---
reset
ARCHR_REMOTE_SUPPORT_TTL=60 bash "${SCRIPT}" run 2>/dev/null &
RUN=$!
wait_for 5 grep -q '^state=ready' "${TMP}/run/state"
kill -TERM "${RUN}"
wait "${RUN}"
check "stopped" "$(state state) $(state reason)" "ended stopped"
check "stopped: the session too" "$(grep -c 'upterm session stop' "${LOG}")" "1"
check "stopped: the end says so" "$(grep '^reason:' "${FAKE}/put-body")" "reason: stopped"
check "stopped: only the state is left" "$(ls -A "${TMP}/run")" "state"

# --- the session dropped by the relay ---
reset
ARCHR_REMOTE_SUPPORT_TTL=60 bash "${SCRIPT}" run 2>/dev/null &
RUN=$!
wait_for 5 grep -q '^state=ready' "${TMP}/run/state"
kill "$(cat "${FAKE}/session-pid")"
wait "${RUN}"
check "dropped: an error" "$(state state) $(state reason)" "error relay"

# --- the relay fails ---
reset
HOST_FAILS=1 rs run 2>/dev/null
check "relay down: an error" "$(state state) $(state reason)" "error relay"
check "relay down: nothing sent" "$(grep -c curl "${LOG}")" "0"
check "relay down: only the state is left" "$(ls -A "${TMP}/run")" "state"

# --- the inbox refuses ---
reset
CURL_CODE=500 rs run 2>/dev/null
check "inbox down: an error" "$(state state) $(state reason)" "error inbox"
check "inbox down: three tries" "$(grep -c curl "${LOG}")" "3"
check "inbox down: the session is stopped" "$(grep -c 'upterm session stop' "${LOG}")" "1"
check "inbox down: no string left" "$(grep -rl SECRET "${TMP}/run" | wc -l)" "0"

# --- stop with no unit left ---
reset
mkdir -p "${TMP}/run"
printf 'state=ready\ncode=ABCDEF\n' >"${TMP}/run/state"
rs stop
check "stop without a unit: ended" "$(state state) $(state reason)" "ended stopped"
reset
ACTIVE=1 rs stop
check "stop: systemctl stop" "$(grep -c 'systemctl stop archr-remote-support' "${LOG}")" "1"

exit "${FAILED}"
