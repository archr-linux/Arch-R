#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2019-present Shanti Gilbert (https://github.com/shantigilbert)
# Copyright (C) 2021-present 351ELEC (https://github.com/351ELEC)
# Copyright (C) 2023 JELOS (https://github.com/JustEnoughLinuxOS)

# OpenBOR only works with Pak files, if you have an extracted game you will need to create a pak first.

pakname=$(basename "$1")
pakname="${pakname%.*}"

# OpenBOR loads the pak it finds in Paks/ through a symlink. The roms
# partition is exFAT on current images, which takes no symlinks: with the
# folder there the link failed, Paks/ stayed empty and OpenBOR opened its
# own menu instead of the game. Its folder lives on /storage (ext4) now;
# the master.cfg and saves of the old folder (the roms one) come along once.
CONFIGDIR="/storage/.config/openbor"
OLDDIR="/storage/roms/openbor"
PAKS="${CONFIGDIR}/Paks"
SAVES="${CONFIGDIR}/Saves"

# Make sure the folders exists
  mkdir -p "${CONFIGDIR}"
  mkdir -p "${PAKS}"
  mkdir -p "${SAVES}"

# Bring the old folder's settings and saves over, once
  if [ ! -e "${CONFIGDIR}/.migrated" ]; then
    [ -f "${OLDDIR}/master.cfg" ] && [ ! -f "${CONFIGDIR}/master.cfg" ] &&
      cp -f "${OLDDIR}/master.cfg" "${CONFIGDIR}/"
    [ -d "${OLDDIR}/Saves" ] && cp -rn "${OLDDIR}/Saves/." "${SAVES}/" 2>/dev/null
    : > "${CONFIGDIR}/.migrated"
  fi

# Check if master.cfg exists
  if [ ! -f "${CONFIGDIR}/master.cfg" ]; then
    cp -f "/usr/config/openbor/master.cfg" "${CONFIGDIR}/"
  fi

# Clear PAKS folder to avoid getting the launcher on next run
  rm -rf "${PAKS:?}"/*

# make a symlink to the pak
  ln -sf "$1" "${PAKS}"

# only create symlink to master.cfg if its the first time running the pak
  if [ ! -f "${SAVES}/${pakname}.cfg" ]; then
    ln -sf "${CONFIGDIR}/master.cfg" "${SAVES}/${pakname}.cfg"
  fi

# We start the fake keyboard
  gptokeyb openbor &

# Run OpenBOR in the config folder
  cd "${CONFIGDIR}"
  OpenBOR

# We stop the fake keyboard
  killall gptokeyb &
