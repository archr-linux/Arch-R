#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)
#
# Host test for runemu.sh's rom_platform: a launcher that copies the
# systems' command line without filling it (-P%SYSTEM%) gets the system
# whose folder holds the ROM, by any name the ROM's card has.
#   bash projects/ArchR/packages/archr/tests/runemu_unfilled_system_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
PKG=$(dirname "${HERE}")
RUNEMU="${PKG}/sources/scripts/runemu.sh"
FAILED=0

check() {
  if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; FAILED=1; fi
}
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
SYSTEMS_CFG="${TMP}/systems.cfg"
cat >"${SYSTEMS_CFG}" <<'EOF'
<systemList>
	<system>
		<name>fbneo</name>
		<path>/storage/roms/fbn</path>
		<emulators>
			<emulator name="retroarch">
				<cores><core default="true">fbneo</core></cores>
			</emulator>
		</emulators>
	</system>
	<system>
		<name>cps3</name>
		<path>/storage/roms/cps3</path>
		<emulators>
			<emulator name="retroarch">
				<cores>
					<core>mame2003_plus</core>
					<core default="true">fbneo</core>
				</cores>
			</emulator>
		</emulators>
	</system>
	<system>
		<name>n64</name>
		<path>/storage/roms/n64</path>
		<emulators>
			<emulator name="mupen64plus">
				<cores>
					<core default="true">mupen64plus-arch</core>
				</cores>
			</emulator>
			<emulator name="retroarch">
				<cores>
					<core>mupen64plus_next</core>
					<core>parallel_n64</core>
				</cores>
			</emulator>
		</emulators>
	</system>
	<system>
		<name>nodefault</name>
		<path>/storage/roms/nodefault</path>
		<emulators>
			<emulator name="retroarch">
				<cores>
					<core>first</core>
					<core>second</core>
				</cores>
			</emulator>
		</emulators>
	</system>
</systemList>
EOF
eval "$(sed -n '/^function rom_platform() {/,/^}/p' "${RUNEMU}")"
check "rom_platform is defined" 'declare -F rom_platform >/dev/null'

for rom in /storage/roms/cps3/a.zip /roms/cps3/a.zip /roms2/cps3/a.zip \
  /run/archr/roms2/cps3/a.zip /run/archr/card2/cps3/a.zip \
  /storage/games-external/roms/cps3/a.zip /storage/games-external/cps3/a.zip \
  /roms/cps3/sub/a.zip; do
  check "${rom} is cps3" '[ "$(rom_platform "${rom}")" = cps3 ]'
done
check "the folder is not the name: fbn is fbneo" '[ "$(rom_platform /roms/fbn/a.zip)" = fbneo ]'
check "a folder systems.cfg lacks is its own name" '[ "$(rom_platform /roms/zzz/a.zip)" = zzz ]'
check "a ROM out of the cards: nothing" '[ -z "$(rom_platform /media/usb/cps3/a.zip)" ]'
check "a file on the card root: nothing" '[ -z "$(rom_platform /roms/a.zip)" ]'

eval "$(sed -n '/^function system_core() {/,/^}/p' "${RUNEMU}")"
check "system_core is defined" 'declare -F system_core >/dev/null'
check "the system's default, not its first core" '[ "$(system_core cps3)" = "retroarch fbneo" ]'
check "the default of the emulator named" '[ "$(system_core n64 mupen64plus)" = "mupen64plus mupen64plus-arch" ]'
check "that emulator's first when its cores have no default" '[ "$(system_core n64 retroarch)" = "retroarch mupen64plus_next" ]'
check "the system's default emulator when none is named" '[ "$(system_core n64)" = "mupen64plus mupen64plus-arch" ]'
check "the first core when none is marked" '[ "$(system_core nodefault)" = "retroarch first" ]'
check "an unknown emulator: nothing" '[ -z "$(system_core n64 nosuch)" ]'
check "an unknown system: nothing" '[ -z "$(system_core nosuch)" ]'
check "the next system's name is not this one's" '[ -z "$(system_core fbn)" ]'

# The whole head of runemu.sh, as a ROM store calls it.
head_of() {
  ROMNAME=$1 PLATFORM=$2 CORE=$3 EMULATOR=$4 CONTROLLERCONFIG=$5
  eval "$(sed -n '/^function rom_platform() {/,/^### Other launchers (game hubs, older scripts) pass only --core/p' "${RUNEMU}")"
  echo "${PLATFORM}|${EMULATOR}|${CORE}|${CONTROLLERCONFIG}"
}
check "the store's N64 line" '[ "$(head_of /roms/n64/a.z64 %SYSTEM% "" mupen64plus %CONTROLLERSCONFIG%)" = "n64|mupen64plus|mupen64plus-arch|" ]'
check "a core it chose stays" '[ "$(head_of /roms/cps3/a.zip %SYSTEM% mame2003_plus retroarch %CONTROLLERSCONFIG%)" = "cps3|retroarch|mame2003_plus|" ]'
check "%CORE% as is: the default" '[ "$(head_of /roms/cps3/a.zip %SYSTEM% %CORE% %EMULATOR% "")" = "cps3|retroarch|fbneo|" ]'
check "the launcher's own line is untouched" '[ "$(head_of /storage/roms/cps3/a.zip cps3 mame2003_plus retroarch "p1")" = "cps3|retroarch|mame2003_plus|p1" ]'

# Applied only when the system came unfilled or empty, before the core rules.
check "applied to %SYSTEM% and to none" 'grep -q "^if \[\[ \"\${PLATFORM}\" == \*%\* || -z \"\${PLATFORM}\" \]\]; then$" "${RUNEMU}" &&
  grep -q "^  PLATFORM=\$(rom_platform \"\${ROMNAME}\")$" "${RUNEMU}"'
check "an unfilled pad list is none" 'grep -q "^\[\[ \"\${CONTROLLERCONFIG}\" == \*%\* \]\] && CONTROLLERCONFIG=\"\"$" "${RUNEMU}"'

# A LÖVE port that runs the runtime itself needs its execute bit.
check "PortMaster's runtimes get their execute bits" 'grep -q "port_programs /storage/roms/ports/PortMaster/runtimes 2; } |" "${RUNEMU}"'

bash -n "${RUNEMU}" && echo "ok   runemu.sh parses" || { echo "FAIL runemu.sh syntax"; FAILED=1; }
exit ${FAILED}
