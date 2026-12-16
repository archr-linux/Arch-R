#!/bin/bash
# Host test for archr-leds: the capabilities per model and what each
# command leaves in a fake /sys/class/leds and system.cfg.
#   bash projects/ArchR/packages/archr/tests/archr_leds_test.sh
set -u
HERE=$(cd "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
FAILED=0
check() {
  if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got '$2', want '$3'"; FAILED=1; fi
}

cat >"${TMP}/profile" <<PROFILE
get_setting() { sed -n "s/^\${1}=//p" "${TMP}/system.cfg"; }
set_setting() { grep -v "^\${1}=" "${TMP}/system.cfg" >"${TMP}/n"; echo "\${1}=\${2}" >>"${TMP}/n"; mv "${TMP}/n" "${TMP}/system.cfg"; }
PROFILE

# A console: its model and LEDs ("name trigger brightness max").
console() {
  rm -rf "${TMP}/leds" "${TMP}/dt" "${TMP}/run"
  mkdir -p "${TMP}/leds" "${TMP}/dt"
  : >"${TMP}/system.cfg"
  printf '%s\0' "$1" >"${TMP}/dt/model"
  shift
  local spec name trig level max
  for spec in "$@"; do
    read -r name trig level max <<<"${spec}"
    mkdir -p "${TMP}/leds/${name}"
    echo "none timer default-on heartbeat" | sed "s/\b${trig}\b/[${trig}]/" >"${TMP}/leds/${name}/trigger"
    echo "${level}" >"${TMP}/leds/${name}/brightness"
    echo "${max}" >"${TMP}/leds/${name}/max_brightness"
  done
}
leds() {
  LEDS_DIR="${TMP}/leds" DT_DIR="${TMP}/dt" LEDS_STATE="${TMP}/run" LEDS_PROFILE="${TMP}/profile" \
    bash "${HERE}/sources/scripts/archr-leds" "$@"
}
caps() { leds caps | tr '\n' ' '; }
# A LED as "trigger brightness" (the trigger file holds the last write).
state() { echo "$(sed 's/.*\[\(.*\)\].*/\1/' "${TMP}/leds/$1/trigger") $(cat "${TMP}/leds/$1/brightness")"; }
cfg() { sed -n "s/^$1=//p" "${TMP}/system.cfg"; }

# The R36S: one bicolor line, high red, low green.
console "Game Console R36S" "red:status none 0 1"
check "R36S: colour and blink, no off" "$(caps)" "color blink "
leds power off
check "R36S: power off refused" "$?" "2"
leds color red
check "R36S: red saved" "$(cfg powerled.color)" "red"
check "R36S: red is high" "$(state red:status)" "none 1"
leds alert start
check "R36S: the blink alternates slowly" \
  "$(state red:status) $(cat "${TMP}/leds/red:status/delay_on") $(cat "${TMP}/leds/red:status/delay_off")" "timer 1 1000 1000"
leds color green
check "R36S: a colour during the blink waits" "$(state red:status)" "timer 1"
leds sleep
check "R36S: asleep, the chosen colour, steady" "$(state red:status)" "none 0"
leds restore
check "R36S: awake, the blink again" "$(state red:status)" "timer 0"
leds alert stop
check "R36S: the blink ends in the chosen colour" "$(state red:status)" "none 0"
leds restore
check "R36S: restore without a blink keeps the colour" "$(state red:status)" "none 0"

# The eeclone base: blue power LED and red charging LED.
console "R36S Clone" "blue:power default-on 1 1" "red:charging none 0 1"
check "clone: off and blink" "$(caps)" "power blink "
leds restore
check "clone: boot with the LED on leaves the device tree's state" "$(state blue:power)" "default-on 1"
leds power off
check "clone: off saved" "$(cfg powerled.disabled)" "1"
check "clone: off is dark" "$(state blue:power)" "none 0"
leds power on
check "clone: on gives the trigger back" "$(state blue:power)" "default-on 0"
check "clone: on saved" "$(cfg powerled.disabled)" "0"
leds alert start
check "clone: the red LED blinks" "$(state red:charging) $(cat "${TMP}/leds/red:charging/delay_on")" "timer 0 500"
check "clone: the power LED stays" "$(state blue:power)" "default-on 0"
leds blink off
check "clone: option off stops the blink" "$(state red:charging) $(cfg power.battery.low_led)" "none 0 0"
leds blink on
check "clone: option on only saves" "$(state red:charging) $(cfg power.battery.low_led)" "none 0 1"
echo "powerled.disabled=1" >"${TMP}/system.cfg"
leds restore
check "clone: boot with the LED off" "$(state blue:power)" "none 0"
leds color red
check "clone: no colour" "$?" "2"

# A clone whose DTB had no LED wiring (G80CA v1.3 Panel 8).
console "R36S Clone" "blue:power default-on 1 1" "red:charging none 0 1"
mkdir -p "${TMP}/dt/gpio-leds"
: >"${TMP}/dt/gpio-leds/archr,leds-unverified"
check "clone without LED wiring: nothing" "$(caps)" ""
leds alert start
check "clone without LED wiring: no blink" "$?" "2"

console "Game Console R36S Soysauce" "blue none 1 1"
check "Soysauce: off only" "$(caps)" "power "
console "AISLPC RG43V PRO" "green:charging-0 none 0 1" "red:charging-1 none 0 1"
check "RG43V: blink only" "$(caps)" "blink "
leds alert start
leds alert stop
check "RG43V: the red LED back dark" "$(state red:charging-1)" "none 0"
check "RG43V: green untouched" "$(state green:charging-0)" "none 0"
console "AISLPC RG43H PRO" "green:charging-0 none 1 1" "red:charging-1 none 0 1"
check "RG43H: blink only" "$(caps)" "blink "
leds alert start
check "RG43H: blink on red" "$(state red:charging-1)" "timer 0"
check "RG43H: green untouched" "$(state green:charging-0)" "none 1"
leds alert stop
check "RG43H: red restored" "$(state red:charging-1)" "none 0"
console "AISLPC RG52 MINI" "red:charging-1 none 0 1"
check "RG52 MINI: blink only" "$(caps)" "blink "
console "Anbernic RG351M" "red:charging none 0 1"
check "an unmeasured model: nothing" "$(caps)" ""
console "ODROID-GO Advance" "blue:status heartbeat 255 255" "red:charging none 0 1"
check "ODROID-GO: off and blink" "$(caps)" "power blink "
leds power off
leds power on
check "ODROID-GO: on gives the heartbeat back" "$(state blue:status)" "heartbeat 0"
console "R36S Clone"
check "a model without its LEDs in sysfs: nothing" "$(caps)" ""
leds bogus
check "a bad argument" "$?" "1"

exit ${FAILED}
