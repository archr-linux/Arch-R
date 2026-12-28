#!/bin/bash

# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2022-present JELOS (https://github.com/JustEnoughLinuxOS)

. /etc/profile
set_kill set "-9 archerfly"

#load gptokeyb support files
control-gen_init.sh
source /storage/.config/gptokeyb/control.ini
get_controls

# Conf files vars
SOURCE_DIR="/usr/config/archerfly"
CONF_DIR="/storage/.config/archerfly"
FLYCAST_INI="emu.cfg"

#Check if flycast exists in .config
if [ ! -d "${CONF_DIR}" ]; then
  cp -r "${SOURCE_DIR}" "${CONF_DIR}"
fi

# Flycast keeps its BIOS and data (VMU saves) in /storage/roms/bios/dc (see
# patches/000-conf-dir.patch). This was dreamcast/data, a symbolic link to
# bios/dc: exFAT (the ROMs partition) has no links. Older data folders are
# moved in, never overwriting.
mkdir -p "/storage/roms/bios/dc"
for OLD in "${CONF_DIR}/data" "/storage/roms/dreamcast/data"; do
  if [ -L "${OLD}" ]; then
    rm -f "${OLD}"
  elif [ -d "${OLD}" ]; then
    (cd "${OLD}" && find . -type f -exec sh -c \
      'for f; do mkdir -p "$0/${f%/*}" && mv -n "$f" "$0/$f"; done' /storage/roms/bios/dc {} +)
    # What is left had a namesake in bios/dc: it stays where it was.
    find "${OLD}" -depth -type d -empty -delete
  fi
done


#Make sure flycast gptk config exists
if [ ! -f "${CONF_DIR}/archerfly.gptk" ]; then
  cp -r "/usr/config/archerfly/archerfly.gptk" "${CONF_DIR}/archerfly.gptk"
fi

#Make sure flycast gptk SDL_Keyboard.cfg exists
if [ ! -f "${CONF_DIR}/mappings/SDL_Keyboard.cfg" ]; then
  cp -r "/usr/config/archerfly/mappings/SDL_Keyboard.cfg" "${CONF_DIR}/mappings/SDL_Keyboard.cfg"
fi

#Emulation Station Features
GAME=$(echo "${1}"| sed "s#^/.*/##")
PLATFORM=$(echo "${2}"| sed "s#^/.*/##")
ASPECT=$(get_setting aspect_ratio "${PLATFORM}" "${GAME}")
ASKIP=$(get_setting auto_frame_skip "${PLATFORM}" "${GAME}")
FPS=$(get_setting show_fps "${PLATFORM}" "${GAME}")
IRES=$(get_setting internal_resolution "${PLATFORM}" "${GAME}")
GRENDERER=$(get_setting graphics_backend "${PLATFORM}" "${GAME}")
# Vulkan needs a Vulkan driver for the GPU in use: PanVK while panfrost
# drives it, or the LibMali Next ICD (with its WSI layer) while mali_kbase
# does. An older libmali has none: stay on GL there. (On the RG43V PRO,
# Crazy Taxi and Soulcalibur run at 60 fps both ways, Vulkan with ~5% less
# CPU and the GPU clocked higher; GL stays the default.)
gpu_vulkan() {
  [ -d /sys/module/panfrost ] && return 0
  [ -d /sys/module/mali_kbase ] && [ -s /usr/share/vulkan/icd.d/mali.json ] && \
    [ -s /usr/share/vulkan/implicit_layer.d/VkLayer_window_system_integration.json ]
}
# Vulkan unless the system or game picks a renderer.
[ -z "${GRENDERER}" ] && GRENDERER="vulkan"
[ "${GRENDERER}" = "vulkan" ] && ! gpu_vulkan && GRENDERER="opengl"
VSYNC=$(get_setting vsync "${PLATFORM}" "${GAME}")

#Set the cores to use
CORES=$(get_setting "cores" "${PLATFORM}" "${GAME}")
if [ "${CORES}" = "little" ]
then
  EMUPERF="${SLOW_CORES}"
elif [ "${CORES}" = "big" ]
then
  EMUPERF="${FAST_CORES}"
else
  ### All..
  unset EMUPERF
fi

  #AspectRatio
        if [ "$ASPECT" = "w" ]; then
                sed -i '/^rend.WideScreen =/c\rend.WideScreen = yes' "${CONF_DIR}/${FLYCAST_INI}"
                sed -i '/^rend.SuperWideScreen =/c\rend.SuperWideScreen = no' "${CONF_DIR}/${FLYCAST_INI}"
        elif [ "$ASPECT" = "sw" ]; then
                sed -i '/^rend.WideScreen =/c\rend.WideScreen = yes' "${CONF_DIR}/${FLYCAST_INI}"
                sed -i '/^rend.SuperWideScreen =/c\rend.SuperWideScreen = yes' "${CONF_DIR}/${FLYCAST_INI}"
	else
		sed -i '/^rend.WideScreen =/c\rend.WideScreen = no' "${CONF_DIR}/${FLYCAST_INI}"
		sed -i '/^rend.SuperWideScreen =/c\rend.SuperWideScreen = no' "${CONF_DIR}/${FLYCAST_INI}"
        fi

  #AutoFrameSkip
        if [ "$ASKIP" = "normal" ]; then
                sed -i '/^pvr.AutoSkipFrame =/c\pvr.AutoSkipFrame = 1' "${CONF_DIR}/${FLYCAST_INI}"
        elif [ "$ASKIP" = "max" ]; then
                sed -i '/^pvr.AutoSkipFrame =/c\pvr.AutoSkipFrame = 2' "${CONF_DIR}/${FLYCAST_INI}"
	elif [ -n "$ASKIP" ]; then
		sed -i '/^pvr.AutoSkipFrame =/c\pvr.AutoSkipFrame = 0' "${CONF_DIR}/${FLYCAST_INI}"
	else
		# Nothing chosen: the device default shipped in /usr/config (2 on the
		# RK3326: Soulcalibur at 1296 MHz keeps 52+ fps instead of 40).
		DEFSKIP=$(sed -n 's/^pvr.AutoSkipFrame = //p' "${SOURCE_DIR}/${FLYCAST_INI}")
		sed -i "/^pvr.AutoSkipFrame =/c\\pvr.AutoSkipFrame = ${DEFSKIP:-0}" "${CONF_DIR}/${FLYCAST_INI}"
        fi

  #Internal Resolution
        if [ "$IRES" = "0" ]; then
                sed -i '/rend.Resolution =/c\rend.Resolution = 240' "${CONF_DIR}/${FLYCAST_INI}"
        elif [ "$IRES" = "2" ]; then
                sed -i '/rend.Resolution =/c\rend.Resolution = 720' "${CONF_DIR}/${FLYCAST_INI}"
        elif [ "$IRES" = "3" ]; then
                sed -i '/rend.Resolution =/c\rend.Resolution = 960' "${CONF_DIR}/${FLYCAST_INI}"
        elif [ "$IRES" = "4" ]; then
                sed -i '/rend.Resolution =/c\rend.Resolution = 1200' "${CONF_DIR}/${FLYCAST_INI}"
        elif [ "$IRES" = "5" ]; then
                sed -i '/rend.Resolution =/c\rend.Resolution = 1440' "${CONF_DIR}/${FLYCAST_INI}"
        else
                sed -i '/rend.Resolution =/c\rend.Resolution = 480' "${CONF_DIR}/${FLYCAST_INI}"
        fi

  #Graphics Renderer
        if [ "$GRENDERER" = "opengl" ]; then
                sed -i '/^pvr.rend =/c\pvr.rend = 0' "${CONF_DIR}/${FLYCAST_INI}"
        elif [ "$GRENDERER" = "vulkan" ]; then
                sed -i '/^pvr.rend =/c\pvr.rend = 4' "${CONF_DIR}/${FLYCAST_INI}"
        else
		sed -i '/^pvr.rend =/c\pvr.rend = @GRENDERER@' "${CONF_DIR}/${FLYCAST_INI}"
	fi

  #ShowFPS
        if [ "$FPS" = "1" ]; then
                sed -i '/^rend.ShowFPS =/c\rend.ShowFPS = yes' "${CONF_DIR}/${FLYCAST_INI}"
	else
		sed -i '/^rend.ShowFPS =/c\rend.ShowFPS = no' "${CONF_DIR}/${FLYCAST_INI}"
        fi

  #Vsync
        if [ "$VSYNC" = "1" ];then
                sed -i '/^rend.vsync =/c\rend.vsync = yes' "${CONF_DIR}/${FLYCAST_INI}"
	else
		sed -i '/^rend.vsync =/c\rend.vsync = no' "${CONF_DIR}/${FLYCAST_INI}"
        fi

#Retroachievements
/usr/bin/cheevos_archerfly.sh

# Debugging info:
  echo "GAME set to: ${GAME}"
  echo "PLATFORM set to: ${PLATFORM}"
  echo "CONF DIR: ${CONF_DIR}/${FLYCAST_INI}"
  echo "CPU CORES set to: ${EMUPERF}"
  echo "ASPECT RATIO set to: ${ASPECT}"
  echo "AUTO FRAME SKIP set to: ${ASKIP}"
  echo "INTERNAL RESOLUTION set to: ${IRES}"
  echo "GRAPHICS RENDERER set to: ${GRENDERER}"
  echo "FPS set to: ${FPS}"
  echo "VSYNC set to: ${VSYNC}"
  echo "Launching /usr/bin/archerfly ${1}"

# Panfrost optimization for Mali-G31
export PAN_MESA_DEBUG=forcepack
export MESA_NO_ERROR=1
# Mesa GL command thread: Flycast already runs GL in a worker thread
# (rend.ThreadedRendering=1) and is GPU-bound on RK3326. Marshalling GL
# calls into Mesa's own thread amortises the per-call dispatch cost on a
# single-issue Cortex-A35. See docs/mesa-glthread-matrix.md.
export MESA_GLTHREAD=true

#Run flycast emulator
$GPTOKEYB "archerfly" -c "${CONF_DIR}/archerfly.gptk" &
${EMUPERF} /usr/bin/archerfly "${1}"
_gptokeyb_pid="$(pidof gptokeyb 2>/dev/null)"
[ -n "${_gptokeyb_pid}" ] && kill -9 ${_gptokeyb_pid}
