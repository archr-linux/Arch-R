#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)
#
# ARMSX2 (PlayStation 2) on the SDL frontend, drawing through Vulkan on
# malisx2 inside our sway session. The behaviour follows the ARMSX2 launcher
# of arkos4clone (lcdyk0517): data root pointed at by HOME/XDG, BIOS found by
# size, the INI keys ARMSX2 rewrites on a bad exit put back on every start,
# and a single-track .cue started from its .bin.

. /etc/profile

ROM="${1}"
PLATFORM="${2:-ps2}"
set_kill set "armsx2-sdl"

# ARMSX2's data root is $XDG_CONFIG_HOME/ARMSX2. Memory cards sit with the
# games (as DuckStation's do), save states with every other system's.
export HOME=/storage
export XDG_CONFIG_HOME=/storage/.config
export XDG_DATA_HOME=/storage/.local/share
DATA="${XDG_CONFIG_HOME}/ARMSX2"
INI="${DATA}/inis/PCSX2.ini"
MEMCARDS=/storage/roms/ps2/armsx2/memcards
STATES=/storage/roms/savestates/ps2
SNAPS=/storage/roms/screenshots
mkdir -p "${DATA}/inis" "${MEMCARDS}" "${STATES}" "${SNAPS}"

# Our controller database (the pads of every console), where SDLInputSource
# looks first.
ln -sf /usr/config/SDL-GameControllerDB/gamecontrollerdb.txt "${DATA}/game_controller_db.txt"

# A PS2 BIOS is 4 MB or more; a PS1 BIOS (512 KB) in the same folder is
# skipped. ARMSX2 picks the image inside the folder itself.
BIOS_DIR=""
for d in /storage/roms/bios /storage/roms/bios/ps2 /storage/roms/ps2/bios "${DATA}/bios"; do
  [ -d "${d}" ] || continue
  if [ -n "$(find "${d}" -maxdepth 1 -type f -iname '*.bin' -size +3M 2>/dev/null | head -n1)" ]; then
    BIOS_DIR="${d}"
    break
  fi
done
# No PS2 BIOS: ARMSX2 left in a second with code 1 and nothing on screen
# (error reports from an RG43V PRO). Say what is missing and where it goes.
if [ -z "${BIOS_DIR}" ]; then
  case "$(get_setting system.language)" in
    pt*) message="Falta a BIOS: coloque o .bin em roms/bios" ;;
    es*) message="Falta la BIOS: copia el .bin en roms/bios" ;;
    de*) message="BIOS fehlt: die .bin nach roms/bios" ;;
    ru*) message="Нет BIOS: положите .bin в roms/bios" ;;
    zh*) message="缺少 BIOS：请将 .bin 放入 roms/bios" ;;
    *) message="BIOS missing: put the .bin in roms/bios" ;;
  esac
  archr-toast error errors "PlayStation 2" "${message}" || :
  echo "start_armsx2: no PS2 BIOS (a .bin of 4 MB or more) in /storage/roms/bios" >&2
  exit 1
fi

# ini_set SECTION KEY VALUE: replace the key inside its section, add it (and
# the section) when missing.
ini_set() {
  awk -v s="[${1}]" -v k="${2}" -v v="${3}" '
    function emit() { print k " = " v; done = 1 }
    /^\[/ { if (insec && !done) emit(); insec = ($0 == s); seen = seen || insec }
    insec && $0 ~ "^" k "[ \t]*=" { if (!done) emit(); next }
    { print }
    END { if (!seen) { print ""; print s } if (!done) emit() }' "${INI}" > "${INI}.tmp" && mv "${INI}.tmp" "${INI}"
}

# No INI, or one ARMSX2 would throw away (no SettingsVersion): start from ours.
if ! grep -q '^SettingsVersion' "${INI}" 2>/dev/null; then
  cp /usr/config/armsx2/PCSX2.ini "${INI}"
fi

# Vulkan: Auto makes ARMSX2 quit before the GS starts.
ini_set "EmuCore/GS" Renderer 14
ini_set Folders Bios "${BIOS_DIR}"
ini_set Folders MemoryCards "${MEMCARDS}"
ini_set Folders Savestates "${STATES}"
ini_set Folders Snapshots "${SNAPS}"
ini_set InputSources SDL true
# ARMSX2 brings back its keyboard defaults after a bad exit.
ini_set Hotkeys OpenPauseMenu "SDL-0/Back & SDL-0/FaceWest"
ini_set Hotkeys QuitApplication "SDL-0/Start & SDL-0/Back"
# A pad left on the keyboard (ARMSX2's own default) gets ours back; a pad
# the player remapped to the controller is kept.
if ! sed -n '/^\[Pad1\]/,/^\[/p' "${INI}" | grep -q 'SDL-'; then
  sed -n '/^\[Pad1\]/,/^\[/p' /usr/config/armsx2/PCSX2.ini | grep ' = ' | \
    while IFS= read -r line; do ini_set Pad1 "${line%% = *}" "${line#* = }"; done
fi

# Launcher options for this game.
GAME=$(echo "${ROM}" | sed "s#^/.*/##")
FPS=$(get_setting show_fps "${PLATFORM}" "${GAME}")
IRES=$(get_setting internal_resolution "${PLATFORM}" "${GAME}")
ASPECT=$(get_setting aspect_ratio "${PLATFORM}" "${GAME}")
if [ "${FPS}" = "true" ]; then
  ini_set "EmuCore/GS" OsdShowFPS true
  ini_set "EmuCore/GS" OsdShowSpeed true
else
  ini_set "EmuCore/GS" OsdShowFPS false
  ini_set "EmuCore/GS" OsdShowSpeed false
fi
case "${IRES}" in
  2|3) ini_set "EmuCore/GS" upscale_multiplier "${IRES}" ;;
  *)   ini_set "EmuCore/GS" upscale_multiplier 1 ;;
esac
case "${ASPECT}" in
  1) ini_set "EmuCore/GS" AspectRatio "16:9" ;;
  2) ini_set "EmuCore/GS" AspectRatio "Stretch" ;;
  *) ini_set "EmuCore/GS" AspectRatio "Auto 4:3/3:2" ;;
esac

# A single-track .cue defeats ARMSX2's CDVD open; use the .bin it names.
case "${ROM##*.}" in
  cue|CUE)
    BIN=$(sed -n 's/^FILE "\(.*\)" BINARY.*/\1/p' "${ROM}" 2>/dev/null | head -n1)
    if [ -n "${BIN}" ] && [ "$(grep -c '^[[:space:]]*TRACK' "${ROM}" 2>/dev/null)" = "1" ] &&
       [ -f "$(dirname "${ROM}")/${BIN}" ]; then
      ROM="$(dirname "${ROM}")/${BIN}"
    fi
    ;;
esac

# malisx2 drives the GPU through mali_kbase (/dev/mali0); its Wayland
# swapchain comes from the WSI layer libmali already uses. Under panfrost
# (no /dev/mali0) the system's Vulkan driver is left to the loader.
if [ -c /dev/mali0 ] && [ -f /usr/lib/malisx2/malisx2_icd.json ]; then
  export VK_ICD_FILENAMES=/usr/lib/malisx2/malisx2_icd.json
  export VK_DRIVER_FILES=/usr/lib/malisx2/malisx2_icd.json
fi
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/var/run/0-runtime-dir}"
export WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-1}"

# The Wayland window starts at 1280x720 unless told the screen's size, and
# its swapchain keeps that size: sway would then scale every frame.
ARGS=()
W=$(fbwidth 2>/dev/null); H=$(fbheight 2>/dev/null)
if [ "${W:-0}" -gt 0 ] 2>/dev/null && [ "${H:-0}" -gt 0 ] 2>/dev/null; then
  ARGS+=(--fullscreen-mode "${W}x${H}")
fi

${EMUPERF} /usr/bin/armsx2-sdl "${ARGS[@]}" ${ROM:+"${ROM}"}
