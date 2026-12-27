#!/bin/bash

# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2021-present 351ELEC (https://github.com/351ELEC)
# Copyright (C) 2022-present JELOS (https://github.com/JustEnoughLinuxOS)

. /etc/profile

set_kill set "-9 mupen64plus"

# The cartridge id (4 letters at 0x3B, e.g. NFUE), in any of the three
# byte orders a dump comes in: .z64 as is, .v64 16-bit swapped, .n64
# 32-bit reversed. Nothing for a file that is not a cartridge.
n64_cart_id() {
    local head
    head=$(od -An -tx1 -N64 -v "$1" 2>/dev/null | tr -d ' \n')
    [ ${#head} -eq 128 ] || return 0
    case "${head:0:8}" in
        80371240) ;;
        37804012) head=$(echo "${head}" | sed -E 's/(..)(..)/\2\1/g') ;;
        40123780) head=$(echo "${head}" | sed -E 's/(..)(..)(..)(..)/\4\3\2\1/g') ;;
        *) return 0 ;;
    esac
    printf "$(echo "${head:118:8}" | sed 's/../\\x&/g')"
}

# The video plugin for this game: the player's choice for the game wins;
# with the system default (gliden64), Conker's Bad Fur Day opens with
# glide64mk2, as GLideN64 aborts it ("pure virtual method called") seconds
# in on every console that sent a report.
n64_pick_video() {
    local plugin="$1" chosen="$2" rom="$3"
    if [ -z "${chosen}" ] && [ "${plugin}" = "gliden64" ]; then
        case "$(n64_cart_id "${rom}")" in
            NFU?) plugin="gl64mk2" ;;
        esac
    fi
    echo "${plugin}"
}

# Emulation Station features
GAME=$(echo "${1}"| sed "s#^/.*/##")
PLATFORM=$(echo "${2}"| sed "s#^/.*/##")
SCREENWIDTH=$(fbwidth)
SCREENHEIGHT=$(fbheight)
ASPECT=$(get_setting game_aspect_ratio "${PLATFORM}" "${GAME}")
IRES=$(get_setting internal_resolution "${PLATFORM}" "${GAME}")
RSP=$(get_setting rsp_plugin "${PLATFORM}" "${GAME}")
SIMPLECORE=$(get_setting core_plugin "${PLATFORM}" "${GAME}")
FPS=$(get_setting show_fps "${PLATFORM}" "${GAME}")
PAK=$(get_setting controller_pak "${PLATFORM}" "${GAME}")
CON=$(get_setting input_configuration "${PLATFORM}" "${GAME}")
VPLUGIN=$(get_setting video_plugin "${PLATFORM}" "${GAME}")
CORES=$(get_setting "cores" "${PLATFORM}" "${GAME}")
GLIDEN64CONF=$(get_setting gliden64_profiles "${PLATFORM}" "${GAME}")

# File locations
SHARE="/usr/local/share/mupen64plus"
GAMEDATA="/storage/.config/mupen64plus"
M64PCONF="${GAMEDATA}/mupen64plus.cfg"
CUSTOMINP="${GAMEDATA}/custominput.ini"
TMP="/tmp/mupen64plus"

# Clean and create directories
rm -rf ${TMP}
mkdir -p ${TMP}
mkdir -p ${GAMEDATA}

# Copy files to GAMEDATA
if [[ ! -f "${M64PCONF}" ]]; then
    cp ${SHARE}/mupen64plus.cfg* ${GAMEDATA}
fi
if [[ ! -f "${CUSTOMINP}" ]]; then
    cp ${SHARE}/default.ini ${CUSTOMINP}
fi

# Copy files to TMP
cp ${M64PCONF} ${TMP}
if [ "${CON}" = "custom" ]; then
    cp ${CUSTOMINP} ${TMP}/InputAutoCfg.ini
elif [ "${CON}" = "standard" ]; then
    cp ${SHARE}/default.ini ${TMP}/InputAutoCfg.ini
else
    cp ${SHARE}/default.ini ${TMP}/InputAutoCfg.ini
fi
case "${1,,}" in
*.zip | *.7z)
    # mupen64plus opens only the cartridge itself: extract it from the
    # archive (a .7z handed over as is is "not a valid ROM image").
    if [[ "${1,,}" == *.zip ]]; then
        unzip -q -o "$1" -d ${TMP}
    else
        7z x -y -bd -o"${TMP}" "$1" >/dev/null
    fi
    # Find the cartridge by extension, at the top or in one folder: the
    # image ships BusyBox unzip, which has no zipinfo mode (-Z) to list
    # the archive's member names.
    ROM=$(find ${TMP} -maxdepth 2 -type f \( -iname '*.z64' -o -iname '*.n64' -o -iname '*.v64' \) | head -n 1)
    ROM="${ROM#"${TMP}"/}"
    ;;
*)
    cp "$1" ${TMP}
    ROM="${GAME}"
    ;;
esac

VPLUGIN=$(n64_pick_video "${VPLUGIN}" "$(config_value "${PLATFORM}[\"${GAME}\"].video_plugin")" "${TMP}/${ROM}")

# ParaLLEl-RDP needs Vulkan: the LibMali Next ICD with its WSI layer while
# mali_kbase drives the GPU (measured on the RK3326 only). With panfrost
# (PanVK untested) or without the plugin, play on the system default.
n64_vulkan_ok() {
    [ -s /usr/local/lib/mupen64plus/mupen64plus-video-parallel.so ] && \
    [ -d /sys/module/mali_kbase ] && \
    [ -s /usr/share/vulkan/icd.d/mali.json ] && \
    [ -s /usr/share/vulkan/implicit_layer.d/VkLayer_window_system_integration.json ]
}
if [ "${VPLUGIN}" = "rmg_parallel" ] && ! n64_vulkan_ok; then
    VPLUGIN="gliden64"
fi

# CPU core settings
if [ "${CORES}" = "little" ]; then
    EMUPERF="${SLOW_CORES}"
elif [ "${CORES}" = "big" ]; then
    EMUPERF="${FAST_CORES}"
else
    unset EMUPERF
fi

# Configure Mupen64Plus-SA parameters
SET_PARAMS=""

# Emulator core settings
SET_PARAMS+=" --set Core[SharedDataPath]=${TMP}"
if [ "${SIMPLECORE}" = "simple" ]; then
    SIMPLESUFFIX="-simple"
    SET_PARAMS+=" --set Core[R4300Emulator]=1"
else
    SIMPLESUFFIX=""
    SET_PARAMS+=" --set Core[R4300Emulator]=2"
fi

# Input settings
SET_PARAMS+=" --set Input-SDL-Control1[plugin]=${PAK}"
SET_PARAMS+=" --set Input-SDL-Control2[plugin]=${PAK}"
SET_PARAMS+=" --set Input-SDL-Control3[plugin]=${PAK}"
SET_PARAMS+=" --set Input-SDL-Control4[plugin]=${PAK}"

# Video settings
SET_PARAMS+=" --set Video-General[ScreenHeight]=${SCREENHEIGHT}"
SET_PARAMS+=" --set Video-Parallel[ScreenWidth]=${SCREENWIDTH}"
SET_PARAMS+=" --set Video-Parallel[ScreenHeight]=${SCREENHEIGHT}"
SET_PARAMS+=" --set Video-Parallel[Upscaling]=${IRES}"
SET_PARAMS+=" --set Video-GLideN64[UseNativeResolutionFactor]=${IRES}"
SET_PARAMS+=" --set Video-Rice[ResolutionWidth]=${SCREENWIDTH}"
if [ "${ASPECT}" = "fullscreen" ]; then
    SET_PARAMS+=" --set Video-General[ScreenWidth]=${SCREENWIDTH}"
    SET_PARAMS+=" --set Video-Parallel[WidescreenStretch]=False"
    SET_PARAMS+=" --set Video-GLideN64[AspectRatio]=3"
    SET_PARAMS+=" --set Video-Glide64mk2[aspect]=2"
else
    if [ "${VPLUGIN}" = "rice" ]; then
        GAMEWIDTH=$(((SCREENHEIGHT * 4) / 3))
        SET_PARAMS+=" --set Video-General[ScreenWidth]=${GAMEWIDTH}"
    else
        SET_PARAMS+=" --set Video-General[ScreenWidth]=${SCREENWIDTH}"
    fi
    SET_PARAMS+=" --set Video-Parallel[WidescreenStretch]=False"
    SET_PARAMS+=" --set Video-GLideN64[AspectRatio]=1"
    SET_PARAMS+=" --set Video-Glide64mk2[aspect]=0"
fi
if [ "${FPS}" = "true" ]; then
    export LIBGL_SHOW_FPS="1"
    export GALLIUM_HUD="cpu+GPU-load+fps"
    SET_PARAMS+=" --set Video-GLideN64[ShowFPS]=True"
    SET_PARAMS+=" --set Video-Glide64mk2[show_fps]=1"
    SET_PARAMS+=" --set Video-Rice[ShowFPS]=True"
else
    export LIBGL_SHOW_FPS="0"
    export GALLIUM_HUD="off"
    SET_PARAMS+=" --set Video-GLideN64[ShowFPS]=False"
    SET_PARAMS+=" --set Video-Glide64mk2[show_fps]=0"
    SET_PARAMS+=" --set Video-Rice[ShowFPS]=False"
fi

# GLideN64 Profiles
if [ "${GLIDEN64CONF}" = "performance" ]; then
	SET_PARAMS+=" --set Video-GLideN64[EnableLOD]=False"
	SET_PARAMS+=" --set Video-GLideN64[EnableLegacyBlending]=True"
	SET_PARAMS+=" --set Video-GLideN64[EnableHybridFilter]=False"
	SET_PARAMS+=" --set Video-GLideN64[EnableInaccurateTextureCoordinates]=True"
	SET_PARAMS+=" --set Video-GLideN64[EnableCopyColorToRDRAM]=0"
	SET_PARAMS+=" --set Video-GLideN64[EnableCopyDepthToRDRAM]=0"
	SET_PARAMS+=" --set Video-GLideN64[BackgroundsMode]=0"
	SET_PARAMS+=" --set Video-GLideN64[RDRAMImageDitheringMode]=0"
	SET_PARAMS+=" --set Video-GLideN64[CorrectTexrectCoords]=0"
else
	SET_PARAMS+=" --set Video-GLideN64[EnableLOD]=True"
	SET_PARAMS+=" --set Video-GLideN64[EnableLegacyBlending]=False"
	SET_PARAMS+=" --set Video-GLideN64[EnableHybridFilter]=False"
	SET_PARAMS+=" --set Video-GLideN64[EnableInaccurateTextureCoordinates]=False"
	SET_PARAMS+=" --set Video-GLideN64[EnableCopyColorToRDRAM]=2"
fi

# Set the video plugin
case ${VPLUGIN} in
    "rmg_parallel")
        SET_PARAMS+=" --gfx mupen64plus-video-parallel${SIMPLESUFFIX}.so"
        # ParaLLEl-RDP draws only what a low-level RSP sends it: ParaLLEl-RSP
        # (JIT), or cxd4 when the player picked the accurate RSP
        case "${RSP}" in
            cxd4|mle) RSP="cxd4" ;;
            *) RSP="parallel" ;;
        esac
    ;;
    "gliden64")
        SET_PARAMS+=" --gfx mupen64plus-video-GLideN64${SIMPLESUFFIX}.so"
    ;;
    "gl64mk2")
        SET_PARAMS+=" --gfx mupen64plus-video-glide64mk2${SIMPLESUFFIX}.so"
    ;;
    "rice")
        SET_PARAMS+=" --gfx mupen64plus-video-rice${SIMPLESUFFIX}.so"
    ;;
    *)
        # GLideN64 on its performance profile: Super Mario 64 at 114% speed
        # unthrottled on an R36S (glide64mk2 did 110%), and it draws what
        # glide64mk2 drops, e.g. Mario Kart 64's title screen and item icons.
        SET_PARAMS+=" --gfx mupen64plus-video-GLideN64${SIMPLESUFFIX}.so"
    ;;
esac

# Set the RSP plugin
case "${RSP}" in
    "parallel")
        SET_PARAMS+=" --rsp mupen64plus-rsp-parallel${SIMPLESUFFIX}.so"
    ;;
    "cxd4")
        SET_PARAMS+=" --rsp mupen64plus-rsp-cxd4${SIMPLESUFFIX}.so"
    ;;
    *)
        # HLE unless cxd4 is asked for: the low-level RSP costs speed the
        # RK3326 does not have, and system.cfg already defaults to hle
        SET_PARAMS+=" --rsp mupen64plus-rsp-hle${SIMPLESUFFIX}.so"
    ;;
esac

# Set the remaining plugins
SET_PARAMS+=" --input mupen64plus-input-sdl${SIMPLESUFFIX}.so"
SET_PARAMS+=" --audio mupen64plus-audio-sdl${SIMPLESUFFIX}.so"

# Echo the command line options to the log for debugging
echo ${SET_PARAMS}

export MESA_NO_ERROR=1

# A state picked on the launcher's Saves screen (runemu.sh --entrystate).
ENTRY=()
if [ -f "${ARCHR_ENTRY_STATE}" ]; then
    ENTRY=(--savestate "${ARCHR_ENTRY_STATE}")
fi

${EMUPERF} /usr/local/bin/mupen64plus${SIMPLESUFFIX} --configdir ${TMP} ${SET_PARAMS} "${ENTRY[@]}" "${TMP}/${ROM}"
