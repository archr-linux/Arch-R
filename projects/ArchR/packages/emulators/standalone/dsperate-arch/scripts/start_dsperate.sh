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
CHEATS=/storage/roms/cheats/nds
mkdir -p "${CONF}" /storage/roms/savestates/nds /storage/roms/screenshots "${CHEATS}"
[ -f "${CONF}/dsperate.ini" ] || cp /usr/config/dsperate/dsperate.ini "${CONF}/"

# Keys Arch R wants in the user's config. One from before that lacks a key
# (or has it empty) gains it; a value the user put there is kept.
# ini_key_default SECTION KEY VALUE
ini_key_default() {
  local real
  real=$(realpath -e "${CONF}/dsperate.ini" 2>/dev/null) || return
  # Exit 1: an active line with a value is there, nothing to do.
  awk -v sect="$1" -v key="$2" -v want="$2 = $3" '
    { line[NR] = $0 }
    /^[ \t]*\[[^]]*\]/ {
      s = $0; sub(/^[ \t]*\[[ \t]*/, "", s); sub(/[ \t]*\].*/, "", s)
      if (inp) pend = NR
      inp = (s == sect); if (inp) { at = NR; pend = 0 }
      next
    }
    inp && $0 ~ "^[ \t]*" key "[ \t]*=" {
      v = $0; sub(/^[^=]*=[ \t]*/, "", v); sub(/[ \t]*$/, "", v)
      if (v != "") have = 1; else blank = NR
    }
    END {
      if (have) exit 1
      if (blank) line[blank] = want
      last = 0
      if (!blank && at) {
        last = pend ? pend - 1 : NR
        while (last > at && line[last] ~ /^[ \t]*$/) last--
      }
      for (i = 1; i <= NR; i++) { print line[i]; if (i == last) print want }
      if (!blank && !at) { if (NR && line[NR] != "") print ""; print "[" sect "]"; print want }
    }
  ' "${real}" >"${real}.tmp" && mv -f "${real}.tmp" "${real}" || rm -f "${real}.tmp"
}
# The Action Replay database is looked for in ${CHEATS} (issue #94).
ini_key_default paths cheats "${CHEATS}/usrcheat.dat"
# Loading a save state keeps the layout set here instead of bringing back
# the one the state was made in (DSperate issue #53, patch 002; the key
# goes away with the patch once upstream has its own option).
ini_key_default video state_layout false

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

# DSperate's pad hotkeys all hold the pad's "guide" button (FUNC BTN; the
# pause menu is FN + Start). On the R36S family that button is FN
# (BTN_MODE), but the SDL mapping leaves it out, so no hotkey ever fired
# (issue #85). For DSperate only, the pad's mapping gains guide on FN.
# FN alone keeps the launcher's switcher (input_sense: a tap with no other
# button).
pad_guide_mapping() {
  local db="${SDL_GAMECONTROLLERCONFIG_FILE:-/storage/.config/SDL-GameControllerDB/gamecontrollerdb.txt}"
  [ -r "${db}" ] || db=/usr/config/SDL-GameControllerDB/gamecontrollerdb.txt
  python3 -I - "${db}" <<'EOF' 2>/dev/null
import glob, sys
db = sys.argv[1]
for ev in sorted(glob.glob("/sys/class/input/event*/device")):
    if not glob.glob(ev + "/js*"):
        continue
    name = open(ev + "/name").read().strip()
    words = open(ev + "/capabilities/key").read().split()
    bits = int("".join(w.rjust(16, "0") for w in words), 16)
    has = lambda code: bits >> code & 1
    BTN_JOYSTICK, KEY_MAX, BTN_MODE = 0x120, 0x2FF, 0x13C
    if not has(BTN_MODE):
        break
    # SDL numbers the buttons from BTN_JOYSTICK up, then the rest.
    order = [c for c in range(BTN_JOYSTICK, KEY_MAX + 1) if has(c)]
    order += [c for c in range(0, BTN_JOYSTICK) if has(c)]
    index = order.index(BTN_MODE)
    for line in open(db, errors="replace"):
        fields = line.strip().split(",")
        if len(fields) > 2 and fields[1] == name and "platform:Linux" in fields:
            if any(f.startswith("guide:") for f in fields):
                continue
            if any(f.endswith(":b%d" % index) for f in fields[2:]):
                continue
            print(line.strip().rstrip(",") + ",guide:b%d," % index)
    break
EOF
}
# Worked out once per pad and mapping file (~0.4 s), then read back.
guide_cached() {
  local db="${SDL_GAMECONTROLLERCONFIG_FILE:-/storage/.config/SDL-GameControllerDB/gamecontrollerdb.txt}"
  local cache=/storage/.cache/dsperate/guide-mapping key
  [ -r "${db}" ] || db=/usr/config/SDL-GameControllerDB/gamecontrollerdb.txt
  local pad="" first="" mapping
  read -r pad 2>/dev/null </sys/class/input/js0/device/name
  key="v1 ${pad} $(stat -c %Y:%s "${db}" 2>/dev/null)"
  if [ -f "${cache}" ]; then
    { read -r first; mapping=$(cat); } <"${cache}"
    if [ "${first}" = "${key}" ]; then
      printf '%s\n' "${mapping}"
      return
    fi
  fi
  mapping=$(pad_guide_mapping)
  mkdir -p "${cache%/*}"
  printf '%s\n%s\n' "${key}" "${mapping}" >"${cache}.tmp" && mv -f "${cache}.tmp" "${cache}"
  printf '%s\n' "${mapping}"
}
MAPPING=$(guide_cached | sed '/^$/d')
if [ -n "${MAPPING}" ]; then
  export SDL_GAMECONTROLLERCONFIG="${MAPPING}${SDL_GAMECONTROLLERCONFIG:+
${SDL_GAMECONTROLLERCONFIG}}"
fi

# DSperate opens .nds and .zip, but not .7z: given one it read the archive
# as a cartridge, stopped on a white screen and wrote a state named after a
# gamecode of garbage ("__(_.auto.dss", issue #97). The .nds inside is
# extracted once to NDS_CACHE, named after the archive, and that copy runs;
# only the last game stays there. Its battery save stays beside the archive
# (--saves), under the same name an extracted .nds would have.
NDS_CACHE=/storage/.cache/archr-nds
nds_from_7z() {
  local list inner name source need free
  case "${ROM,,}" in *.7z) ;; *) return 0 ;; esac
  list=$(7z l -slt -- "${ROM}" 2>/dev/null) || return 0
  list=$(sed -n '/^----------$/,$p' <<<"${list}")
  inner=$(sed -n 's/^Path = //p' <<<"${list}" | grep -iE '\.(nds|dsi|srl)$' | head -n 1)
  [ -n "${inner}" ] || return 0
  name=${ROM##*/}
  name=${name%.*}
  case "${name,,}" in *.nds|*.dsi|*.srl) ;; *) name="${name}.${inner##*.}" ;; esac
  source="${ROM}|$(stat -c '%s %Y' "${ROM}")"
  if [ -f "${NDS_CACHE}/${name}" ] && [ "$(cat "${NDS_CACHE}/source" 2>/dev/null)" = "${source}" ]; then
    ARGS+=(--saves "${ROM%/*}")
    ROM="${NDS_CACHE}/${name}"
    return 0
  fi
  rm -rf "${NDS_CACHE}"
  mkdir -p "${NDS_CACHE}/x" || return 0
  need=$(sed -n 's/^Size = //p' <<<"${list}" | awk '{s += $1} END {printf "%d", s / 1024 + 65536}')
  free=$(df -Pk "${NDS_CACHE}" | awk 'NR == 2 {print $4}')
  if [ "${free:-0}" -lt "${need}" ] ||
     ! 7z x -y -o"${NDS_CACHE}/x" -- "${ROM}" >/dev/null 2>&1 ||
     ! mv -f "${NDS_CACHE}/x/${inner}" "${NDS_CACHE}/${name}"; then
    echo "start_dsperate: could not extract ${inner} from ${ROM}" >&2
    rm -rf "${NDS_CACHE}"
    return 0
  fi
  rm -rf "${NDS_CACHE}/x"
  printf '%s\n' "${source}" >"${NDS_CACHE}/source"
  ARGS+=(--saves "${ROM%/*}")
  ROM="${NDS_CACHE}/${name}"
}
nds_from_7z

export HOME=/storage
cd "${CONF}" || exit 1
${EMUPERF} dsperate "${ARGS[@]}" "${ROM}"
