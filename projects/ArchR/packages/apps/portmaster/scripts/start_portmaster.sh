#!/bin/bash

# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2022-present JELOS (https://github.com/JustEnoughLinuxOS)

. /etc/profile
. /etc/os-release
# The process name, for killall: with "PortMaster" no button closed it until
# its own menu answered, and people reset the console (2027-01-01).
set_kill set "PortMaster.sh"

# Unpack and refresh PortMaster (shared with archr-port-install).
. /usr/bin/portmaster_prepare

#Start PortMaster
cd /storage/roms/ports/PortMaster
./PortMaster.sh 2>/dev/null
