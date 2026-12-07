#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)
# runemu.sh calls this name with ROM PLATFORM CORE; see start_dolphin.sh.
exec /usr/bin/start_dolphin.sh wii "${@}"
