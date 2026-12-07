#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)
#
# Dolphin standalone (NoGUI), GameCube and Wii, rendering with Vulkan in a
# fullscreen window of the sway session.
#
#   start_dolphin.sh gc|wii ROM PLATFORM CORE
#
# The user folder (configs, memory cards, Wii NAND, states, shader cache)
# lives on the ROM card, in /storage/roms/bios/dolphin, shared by both
# systems: the saves go with the card. A GameCube BIOS, if wanted, goes in
# its GC/USA, GC/EUR or GC/JAP folder as IPL.bin (not needed: SkipIPL).
# Exit: Select + Start (input_sense closes it through set_kill).

. /etc/profile

MODE="${1}"
ROM="${2}"
PLATFORM=$(echo "${3}" | sed "s#^/.*/##")
GAME=$(echo "${ROM}" | sed "s#^/.*/##")

BIN="/usr/bin/dolphin-emu-nogui"
DEFAULTS="/usr/config/dolphin-emu"
USER_DIR="/storage/roms/bios/dolphin"
CONF_DIR="${USER_DIR}/Config"

# SIGTERM: Dolphin stops the game cleanly (memory card and NAND flushed).
set_kill set "dolphin-emu-nogui"

: "${XDG_RUNTIME_DIR:=/var/run/0-runtime-dir}"
: "${WAYLAND_DISPLAY:=wayland-1}"
export XDG_RUNTIME_DIR WAYLAND_DISPLAY

# MangoHud's Vulkan layer crashes Dolphin right after the device is created
# (2026-12-07, RG43V PRO): keep it out even when the overlay is switched on.
export DISABLE_MANGOHUD=1
unset MANGOHUD MANGOHUD_DLSYM
case "${LD_PRELOAD}" in
  *mangohud*|*MangoHud*)
    LD_PRELOAD=$(printf '%s' "${LD_PRELOAD}" | tr ': ' '\n\n' | grep -vi mangohud | paste -sd: -)
    [ -n "${LD_PRELOAD}" ] && export LD_PRELOAD || unset LD_PRELOAD
    ;;
esac

# Vulkan is the only backend with a window here: PanVK under panfrost, or
# the LibMali Next ICD with Arm's WSI layer under mali_kbase.
gpu_vulkan() {
  [ -d /sys/module/panfrost ] && return 0
  [ -d /sys/module/mali_kbase ] && [ -s /usr/share/vulkan/icd.d/mali.json ] && \
    [ -s /usr/share/vulkan/implicit_layer.d/VkLayer_window_system_integration.json ]
}
if ! gpu_vulkan; then
  echo "Dolphin: no Vulkan driver for this GPU, cannot start." >&2
  exit 1
fi

mkdir -p "${CONF_DIR}"
for f in "${DEFAULTS}"/*.ini; do
  [ -f "${CONF_DIR}/${f##*/}" ] || cp "${f}" "${CONF_DIR}/"
done

# ini_set FILE SECTION KEY VALUE: sets KEY in [SECTION], adding what is missing.
ini_set() {
  local file="${1}" section="${2}" key="${3}" value="${4}" tmp
  tmp=$(mktemp "${file}.XXXXXX") || return
  awk -v s="[${section}]" -v k="${key}" -v v="${value}" '
    function put() { print k " = " v; done = 1 }
    /^\[.*\]$/ { if (insec && !done) put(); insec = ($0 == s); seen = seen || insec; print; next }
    insec && $0 ~ "^" k "[ \t]*=" { if (!done) put(); next }
    { print }
    END { if (!seen) print s; if (!done) put() }
  ' "${file}" >"${tmp}" && mv -f "${tmp}" "${file}"
}

# ini_default FILE SECTION KEY: the value the package ships.
ini_default() {
  sed -n "/^\[${2}\]/,/^\[/{s/^${3}[ \t]*=[ \t]*//p}" "${DEFAULTS}/${1}" | head -n1
}

# The built-in pad, by name, for Dolphin's evdev backend (the first joystick).
PAD=$(awk '/^N: Name=/{n=$0; sub(/^N: Name="/, "", n); sub(/"$/, "", n)}
           /^H: Handlers=.*js[0-9]/{print n; exit}' /proc/bus/input/devices)
if [ -n "${PAD}" ]; then
  for f in GCPadNew.ini WiimoteNew.ini; do
    sed -i "s#^Device = evdev/[0-9]*/.*#Device = evdev/0/${PAD}#" "${CONF_DIR}/${f}"
  done
fi

DOLPHIN_INI="${CONF_DIR}/Dolphin.ini"
GFX_INI="${CONF_DIR}/GFX.ini"

# A GameCube pad on port 1 for GameCube; for Wii only the Wii Remote, so the
# one physical pad does not drive both.
if [ "${MODE}" = "wii" ]; then
  ini_set "${DOLPHIN_INI}" Core SIDevice0 0
else
  ini_set "${DOLPHIN_INI}" Core SIDevice0 6
fi
ini_set "${DOLPHIN_INI}" Core GFXBackend Vulkan

### Per system / per game options from the launcher; unset = package default.
FPS=$(get_setting show_fps "${PLATFORM}" "${GAME}")
IRES=$(get_setting internal_resolution "${PLATFORM}" "${GAME}")
ASPECT=$(get_setting aspect_ratio "${PLATFORM}" "${GAME}")
CLOCK=$(get_setting clock_speed "${PLATFORM}" "${GAME}")
SHADERM=$(get_setting shader_mode "${PLATFORM}" "${GAME}")
VSYNC=$(get_setting vsync "${PLATFORM}" "${GAME}")

case "${FPS}" in
  1|true) ini_set "${GFX_INI}" Settings ShowFPS True ;;
  0|false) ini_set "${GFX_INI}" Settings ShowFPS False ;;
  *) ini_set "${GFX_INI}" Settings ShowFPS "$(ini_default GFX.ini Settings ShowFPS)" ;;
esac

case "${IRES}" in
  1|2|3|4) ini_set "${GFX_INI}" Settings InternalResolution "${IRES}" ;;
  *) ini_set "${GFX_INI}" Settings InternalResolution "$(ini_default GFX.ini Settings InternalResolution)" ;;
esac

# 0 auto, 1 16:9, 2 4:3, 3 stretch
case "${ASPECT}" in
  0|1|2|3) ini_set "${GFX_INI}" Settings AspectRatio "${ASPECT}" ;;
  *) ini_set "${GFX_INI}" Settings AspectRatio "$(ini_default GFX.ini Settings AspectRatio)" ;;
esac

# Emulated CPU clock: below 100 a slow game may keep its speed.
case "${CLOCK}" in
  050|075|125|150|200)
    ini_set "${DOLPHIN_INI}" Core OverclockEnable True
    ini_set "${DOLPHIN_INI}" Core Overclock "$(awk -v c="${CLOCK}" 'BEGIN{printf "%.2f", c/100}')"
    ;;
  *)
    ini_set "${DOLPHIN_INI}" Core OverclockEnable False
    ini_set "${DOLPHIN_INI}" Core Overclock 1.00
    ;;
esac

# 0 synchronous, 1 sync ubershaders, 2 async ubershaders, 3 async skip
case "${SHADERM}" in
  0|1|2|3) ini_set "${GFX_INI}" Settings ShaderCompilationMode "${SHADERM}" ;;
  *) ini_set "${GFX_INI}" Settings ShaderCompilationMode "$(ini_default GFX.ini Settings ShaderCompilationMode)" ;;
esac

case "${VSYNC}" in
  1|true) ini_set "${GFX_INI}" Hardware VSync True ;;
  *) ini_set "${GFX_INI}" Hardware VSync False ;;
esac

echo "Dolphin: ${MODE} ${ROM}"
echo "Dolphin: pad '${PAD}', user dir ${USER_DIR}"
echo "Dolphin: fps=${FPS} ires=${IRES} aspect=${ASPECT} clock=${CLOCK} shaders=${SHADERM} vsync=${VSYNC}"

exec "${BIN}" -p wayland -u "${USER_DIR}" -e "${ROM}"
