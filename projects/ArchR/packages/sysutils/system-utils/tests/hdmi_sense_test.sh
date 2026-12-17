#!/bin/bash
# hdmi_sense: the default sink without HDMI, with HDMI connected, and the
# card profile; no more pactl calls than the result needs, and the profile
# sourced only when something in it sets DEVICE_PIPEWIRE_PROFILE.
#   bash projects/ArchR/packages/sysutils/system-utils/tests/hdmi_sense_test.sh
set -u
unset DEVICE_PIPEWIRE_PROFILE
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT="$(dirname "${HERE}")/sources/scripts/hdmi_sense"
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
FAILED=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; FAILED=1; fi; }

mkdir -p "${TMP}/bin" "${TMP}/drm" "${TMP}/profile.d"
cat >"${TMP}/bin/pactl" <<P
#!/bin/sh
echo "\$*" >>"${TMP}/calls"
case "\$*" in
  "list short sinks")
    if [ -e "${TMP}/rk628" ]; then
      printf '0\talsa_output.rk817_int\tx\n1\talsa_output._sys_devices_platform_hdmi-sound.stereo\tx\n'
      exit 0
    fi
    if [ -e "${TMP}/late" ]; then
      if [ -e "${TMP}/seen" ]; then printf '0\talsa_output.rk817_int\tx\n'; fi
      touch "${TMP}/seen"
      exit 0
    fi
    printf '0\talsa_output.hdmi-stereo\tx\n1\talsa_output.speaker\tx\n' ;;
  "list short cards") printf '7\talsa_card.platform\tx\n' ;;
esac
P
chmod +x "${TMP}/bin/pactl"
: >"${TMP}/profile"
run() { rm -f "${TMP}/calls" "${TMP}/run-status"; : >"${TMP}/calls"
  PATH="${TMP}/bin:${PATH}" HDMI_SENSE_DRM="${TMP}/drm" HDMI_SENSE_PROFILE="${TMP}/profile" \
    HDMI_SENSE_PROFILE_D="${TMP}/profile.d" HDMI_SENSE_STATUS="${TMP}/run-status" bash "${SCRIPT}"; }

# No HDMI connector (R36S): the speaker is the default, three calls.
run
check "no HDMI: speaker default" "grep -qx 'set-default-sink alsa_output.speaker' '${TMP}/calls'"
check "no HDMI: monitor source" "grep -qx 'set-default-source alsa_output.speaker.monitor' '${TMP}/calls'"
check "no HDMI: three pactl calls" "[ \$(wc -l <'${TMP}/calls') -eq 3 ]"
check "no HDMI: no card query" "! grep -q 'list short cards' '${TMP}/calls'"

# HDMI connected: its sink.
mkdir -p "${TMP}/drm/card0/card0-HDMI-A-1"; echo connected >"${TMP}/drm/card0/card0-HDMI-A-1/status"
run
check "HDMI connected: hdmi sink default" "grep -qx 'set-default-sink alsa_output.hdmi-stereo' '${TMP}/calls'"
check "HDMI connected: status saved" "[ \"\$(cat '${TMP}/run-status')\" = connected ]"
echo disconnected >"${TMP}/drm/card0/card0-HDMI-A-1/status"
run
check "HDMI disconnected: speaker default" "grep -qx 'set-default-sink alsa_output.speaker' '${TMP}/calls'"

# RK628: the bridge appears after the built-in speaker. Without a
# usable HDMI sink, the speaker may only show up on the fallback query.
touch "${TMP}/rk628"
echo connected >"${TMP}/drm/card0/card0-HDMI-A-1/status"
run
check "RK628 connected" "grep -Fxq 'set-default-sink alsa_output._sys_devices_platform_hdmi-sound.stereo' '${TMP}/calls'"
check "RK628 leaves monitor alone" "! grep -q 'set-default-source' '${TMP}/calls'"
rm "${TMP}/rk628"
touch "${TMP}/late"
run
check "RK628 late speaker fallback" "grep -Fxq 'set-default-sink alsa_output.rk817_int' '${TMP}/calls'"
check "RK628 late monitor" "grep -Fxq 'set-default-source alsa_output.rk817_int.monitor' '${TMP}/calls'"
rm "${TMP}/late"
echo disconnected >"${TMP}/drm/card0/card0-HDMI-A-1/status"

# The export list names it without setting it: the profile stays unsourced.
printf 'export \\\n\tDEVICE_PIPEWIRE_PROFILE \\\n\tOTHER\n' >"${TMP}/profile.d/999-export"
echo ": >'${TMP}/sourced'" >"${TMP}/profile"
run
check "export list only: profile not sourced" "[ ! -e '${TMP}/sourced' ]"
rm -f "${TMP}/profile.d/999-export"

# A card profile set in profile.d: sourced, applied, the sink set again after it.
rm -rf "${TMP}/drm/card0"
echo 'DEVICE_PIPEWIRE_PROFILE=output:analog-stereo' >"${TMP}/profile.d/050-x"
echo ". '${TMP}/profile.d/050-x'" >"${TMP}/profile"
run
check "profile: card profile applied" "grep -qx 'set-card-profile 7 output:analog-stereo' '${TMP}/calls'"
check "profile: sink set after the profile" "[ \"\$(tail -1 '${TMP}/calls')\" = 'set-default-sink alsa_output.speaker' ]"
exit "${FAILED}"
