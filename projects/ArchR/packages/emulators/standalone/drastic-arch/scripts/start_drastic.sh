#!/bin/bash

# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2022-present JELOS (https://github.com/JustEnoughLinuxOS)

. /etc/profile
. /etc/os-release

set_kill set "-9 drastic"

#Get game/platform info
GAME=$(echo "${1}"| sed "s#^/.*/##")
PLATFORM="nds"

#Get ES feature settings
HIRES3D=$(get_setting hires_3d "${PLATFORM}" "${GAME}")
THREADED3D=$(get_setting threaded_3d "${PLATFORM}" "${GAME}")
FOLLOW3D=$(get_setting follow_3d_renderer "${PLATFORM}" "${GAME}")
MICTHRESH=$(get_setting microphone_sensitivity "${PLATFORM}" "${GAME}")
SHADER=$(get_setting shader "${PLATFORM}" "${GAME}")

#load gptokeyb support files
control-gen_init.sh
source /storage/.config/gptokeyb/control.ini
get_controls

#Copy drastic files to .config
if [ ! -d "/storage/.config/drastic" ]; then
  mkdir -p /storage/.config/drastic/
  cp -r /usr/config/drastic/* /storage/.config/drastic/
fi

if [ ! -d "/storage/.config/drastic/system" ]; then
  mkdir -p /storage/.config/drastic/system
fi

for bios in nds_bios_arm9.bin nds_bios_arm7.bin
do
  if [ ! -e "/storage/.config/drastic/system/${bios}" ]; then
     if [ -e "/storage/roms/bios/${bios}" ]; then
       ln -sf /storage/roms/bios/${bios} /storage/.config/drastic/system
     fi
  fi
done

#Copy drastic files to .config
if [ ! -f "/storage/.config/drastic/drastic.gptk" ]; then
  cp -r /usr/config/drastic/drastic.gptk /storage/.config/drastic/
fi

#Make drastic savestate folder
if [ ! -d "/storage/roms/savestates/nds" ]; then
  mkdir -p /storage/roms/savestates/nds
fi

#Link savestates to roms/savestates/nds
rm -rf /storage/.config/drastic/savestates
ln -sf /storage/roms/savestates/nds /storage/.config/drastic/savestates

#Link saves to roms/nds/saves
rm -rf /storage/.config/drastic/backup
ln -sf /storage/roms/nds /storage/.config/drastic/backup

#Apply the launcher's options to the config. One left alone in the launcher
#stays as the player saved it in DraStic (#137); only the first start puts
#it off, as every start did before.
DRASTIC_CFG="/storage/.config/drastic/config/drastic.cfg"
OPTIONS_MARK="/storage/.config/drastic/.archr-options-v1"
drastic_option() {
  value=${2}
  [ -n "${value}" ] || [ -e "${OPTIONS_MARK}" ] || value=0
  case "${value}" in
    "") return ;;
    1) ;;
    *) value=0 ;;
  esac
  sed -i "s/^${1} = .*/${1} = ${value}/" "${DRASTIC_CFG}"
}
drastic_option hires_3d "${HIRES3D}"
drastic_option threaded_3d "${THREADED3D}"
drastic_option fix_main_2d_screen "${FOLLOW3D}"
touch "${OPTIONS_MARK}"

cd /storage/.config/drastic/
@HOTKEY@

$GPTOKEYB "drastic" -c "drastic.gptk" &
# Fix actual touch inputs by replacing touch->mouse translation and add hw mic support
export LD_PRELOAD="/usr/lib/libdrastouch.so"
export SDL_TOUCH_MOUSE_EVENTS="0"
export DSHOOK_MIC_THRESH="${MICTHRESH}"
export DSHOOK_SHADER="${SHADER:-none}"
./drastic "$1"
kill -9 $(pidof gptokeyb)
