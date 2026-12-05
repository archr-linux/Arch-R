#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)
#
# DSperate (Nintendo DS/DSi). Battery saves stay beside the ROM, where
# DraStic keeps them: DSperate reads a DraStic .dsv there, so a game started
# in DraStic carries on. The exit shortcut closes it with SIGTERM, on which
# it writes the battery save.

. /etc/profile

ROM="${1}"
set_kill set "dsperate"

CONF=/storage/.config/dsperate
mkdir -p "${CONF}" /storage/roms/savestates/nds /storage/roms/screenshots
[ -f "${CONF}/dsperate.ini" ] || cp /usr/config/dsperate/dsperate.ini "${CONF}/"

# BIOS and firmware dumps, under melonDS's names or DraStic's.
ARGS=()
BIOS=/storage/roms/bios
for spec in "bios9 bios9.bin nds_bios_arm9.bin" "bios7 bios7.bin nds_bios_arm7.bin" \
            "firmware firmware.bin nds_firmware.bin"; do
  read -r opt name alt <<<"${spec}"
  for f in "${BIOS}/${name}" "${BIOS}/${alt}" "${BIOS}/nds/${name}"; do
    if [ -s "${f}" ]; then
      ARGS+=("--${opt}" "${f}")
      break
    fi
  done
done

export HOME=/storage
cd "${CONF}" || exit 1
${EMUPERF} dsperate "${ARGS[@]}" "${ROM}"
