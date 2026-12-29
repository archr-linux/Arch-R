#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2025-present ArchR (https://github.com/archr-linux/Arch-R)
#
# Host test for the RetroArch settings path: setsettings.sh writes a key to
# the append config only when system.cfg sets it, never touches the user's
# own values in retroarch.cfg, and passes --set-shader only for a chosen
# shader; archr-retroarch-hotkeys writes once (or forced);
# archr-retroarch-unappend takes back after the game what the append config
# lent; and archr-retroarch-defaults drops only the old factory values, once.
#   bash projects/ArchR/packages/archr/tests/setsettings_test.sh

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
PKG=$(dirname "${HERE}")
SCRIPTS="${PKG}/sources/scripts"
TMP=$(mktemp -d)
trap 'rm -rf "${TMP}"' EXIT
FAILED=0
# On the device /usr/bin/paste was pastebinit, which uploads its input to a
# public pastebin. The scripts never get a paste; any call is recorded.
mkdir -p "${TMP}/nopaste"
printf '#!/bin/sh\necho "$*" >>"%s/paste-calls"\nexit 1\n' "${TMP}" >"${TMP}/nopaste/paste"
chmod +x "${TMP}/nopaste/paste"

export SETSETTINGS_PROFILE="${TMP}/profile" SETSETTINGS_RETROARCH="${TMP}/ra" \
  SETSETTINGS_ROMS="${TMP}/roms" SETSETTINGS_APPEND="${TMP}/append.cfg" SETSETTINGS_REMAPS="${TMP}/remaps" \
  SETSETTINGS_RUN_REMAPS="${TMP}/run-remaps" \
  ARCHR_JOYPADS="${TMP}/joypads" ARCHR_INPUT_DEVICES="${TMP}/devices"
cat >"${SETSETTINGS_PROFILE}" <<PROFILE
. "${PKG}/profile.d/001-functions"
J_CONF="${TMP}/system.cfg"
J_CONF_LOCK="${TMP}/system.cfg.lock"
PATH="${TMP}/nopaste:${SCRIPTS}:\${PATH}"
PROFILE
mkdir -p "${TMP}/ra" "${TMP}/roms/savestates" "${TMP}/joypads"
# A USB pad took js0; the built-in one sits on the host bus.
printf '%s\n' 'I: Bus=0003 Vendor=045e' 'N: Name="Xbox Wireless Controller"' 'H: Handlers=event5 js0' '' \
  'I: Bus=0019 Vendor=1234' 'N: Name="odroidgo3-joypad"' 'H: Handlers=event2 js1' >"${TMP}/devices"
cat >"${TMP}/joypads/odroidgo3-joypad.cfg" <<'PAD'
input_device = "odroidgo3-joypad"
input_select_btn = "12"
input_start_btn = "13"
input_x_btn = "2"
input_y_btn = "3"
input_l_btn = "4"
input_r_btn = "5"
input_l2_btn = "6"
input_r2_btn = "7"
PAD
USER_RA='video_scale_integer = "true"
video_scale_integer_overscale = "true"
aspect_ratio_index = "23"
custom_viewport_y = "12"
video_shader_enable = "true"
input_overlay_enable = "true"
input_overlay_opacity = "0.5"
input_player1_a_btn = "1"
config_save_on_exit = "true"'

check() {
  if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; FAILED=1; fi
}
# shellcheck disable=SC2317 # called through eval in check
has() { grep -qxF "$1" "$2"; }
run() {
  printf '%s\n' "${USER_RA}" >"${TMP}/ra/retroarch.cfg"
  printf '%s\n' "$@" >"${TMP}/system.cfg"
  bash "${SCRIPTS}/setsettings.sh" gba "/roms/gba/Game (USA).gba" mgba \
    --controllers="" --autosave="" --snapshot="" >"${TMP}/stdout"
}

# The shipped defaults: nothing the launcher exposes reaches RetroArch.
mapfile -t DEFAULTS <"${PKG}/config/system/configs/system.cfg"
run "${DEFAULTS[@]}"
A="${TMP}/append.cfg"
for key in video_scale_integer video_scale_integer_overscale aspect_ratio_index \
           video_smooth video_shader_enable video_shader input_overlay_enable \
           input_overlay fps_show audio_latency video_rotation video_ctx_scaling \
           rewind_enable run_ahead_enabled savestate_auto_index video_filter \
           config_save_on_exit; do
  check "defaults leave ${key} to RetroArch" "! grep -q '^${key} = ' '${A}'"
done
check "no empty value in the append config" "! grep -q '= \"\"' '${A}'"
check "no bogus 'false' key" "! grep -q '^false = ' '${A}'"
check "no --set-shader" "! grep -q -- --set-shader '${TMP}/stdout'"
check "autosave default still applies" "has 'savestate_auto_load = \"true\"' '${A}'"
check "RetroArch warnings reach exec.log (for error reports)" \
  "has 'log_verbosity = \"true\"' '${A}' && has 'frontend_log_level = \"2\"' '${A}' && has 'libretro_log_level = \"2\"' '${A}' && has 'gamemode_enable = \"false\"' '${A}'"
check "awaiting a decision: analog d-pad, savestate folder stay" \
  "has 'input_player1_analog_dpad_mode = \"1\"' '${A}' && grep -q '^savestate_directory = ' '${A}'"
check "the menu driver is retroarch.cfg's, as in Tools" "! grep -q '^menu_driver = ' '${A}'"
check "retroarch.cfg kept as the game finds it" "cmp -s '${TMP}/ra/retroarch.cfg' '${A}.base'"
check "achievements off stays explicit" "has 'cheevos_enable = \"false\"' '${A}'"
while IFS= read -r line; do
  check "retroarch.cfg keeps: ${line}" "has '${line}' '${TMP}/ra/retroarch.cfg'"
done <<<"${USER_RA}"

# What the user chose in the launcher (or system.cfg) is passed on.
run "global.autosave=1" "gba.ratio=3/2" "gba.integerscale=1" "gba.smooth=0" \
    "gba.shaderset=crt/zfast.glslp" "global.audiolatency=64" "gba.rewind=1" \
    "global.retroachievements=0"
check "chosen ratio" "has 'aspect_ratio_index = \"7\"' '${A}'"
check "chosen integer scale" "has 'video_scale_integer = \"1\"' '${A}'"
check "chosen smoothing" "has 'video_smooth = \"0\"' '${A}'"
check "chosen shader" "has 'video_shader = \"crt/zfast.glslp\"' '${A}'"
check "chosen shader on the command line" "grep -q -- '--set-shader /tmp/shaders/crt/zfast.glslp' '${TMP}/stdout'"
check "chosen latency" "has 'audio_latency = \"64\"' '${A}'"
check "chosen rewind" "has 'rewind_enable = \"true\"' '${A}'"
check "overscale still RetroArch's" "! grep -q '^video_scale_integer_overscale' '${A}'"
run "gba.shaderset=none" "gba.overlayset=none"
check "shader none" "has 'video_shader_enable = \"false\"' '${A}' && ! grep -q -- --set-shader '${TMP}/stdout'"
check "overlay none blanks it" "has 'input_overlay = \"\"' '${A}' && has 'input_overlay_enable = \"false\"' '${A}'"
check "only the whole key leaves retroarch.cfg" "has 'input_overlay_opacity = \"0.5\"' '${TMP}/ra/retroarch.cfg'"
check "no sed scripts left behind" "! ls '${TMP}'/append.cfg.sed* >/dev/null 2>&1"

# PlayStation: the cores start as a digital pad and RetroArch reads the
# device type only from a remap, so a core remap plugs in a DualShock (the
# id differs per core), once; the stick stays a stick, not a d-pad.
RM="${SETSETTINGS_REMAPS}"
psx() {
  printf '%s\n' "${USER_RA}" >"${TMP}/ra/retroarch.cfg"
  : >"${TMP}/system.cfg"
  bash "${SCRIPTS}/setsettings.sh" psx "/roms/psx/Ape Escape (USA).chd" "$1" \
    --controllers=" -p1index 0 -p1guid abc " --autosave="" --snapshot="" >"${TMP}/stdout"
}
P="${RM}/PCSX-ReARMed/PCSX-ReARMed.rmp"
for core in pcsx_rearmed32 pcsx_rearmed; do
  rm -rf "${RM}"
  psx "${core}"
  check "${core}: DualShock on port 1 to 5" \
    "[ \$(grep -c '^input_libretro_device_p[1-5] = \"517\"$' '${P}') = 5 ]"
  check "${core}: stick is not a d-pad" "has 'input_player1_analog_dpad_mode = \"0\"' '${A}'"
  check "${core}: nothing dead in the append config" "! grep -q '^input_libretro_device_p' '${A}'"
done
check "no temporary file left" "[ ! -e '${P}.tmp' ]"
rm -rf "${RM}"; mkdir -p "${P%/*}"; echo 'input_libretro_device_p1 = "5' >"${P}.tmp"
psx pcsx_rearmed32
check "a stale partial write is replaced" \
  "[ \$(grep -c '^input_libretro_device_p[1-5] = \"517\"$' '${P}') = 5 ] && [ ! -e '${P}.tmp' ]"
printf '%s\n' 'input_libretro_device_p1 = "1"' 'input_player1_btn_b = "8"' >"${P}"
psx pcsx_rearmed32
check "a remap the user saved stays" "has 'input_player1_btn_b = \"8\"' '${P}' && has 'input_libretro_device_p1 = \"1\"' '${P}'"
psx swanstation
check "swanstation: its own DualShock id" \
  "[ \$(grep -c '^input_libretro_device_p[1-5] = \"261\"$' '${RM}/SwanStation/SwanStation.rmp') = 5 ]"
rm -rf "${RM}"
run
check "other systems get no remap" "[ ! -e '${RM}' ]"

# The same remap path for the other devices the append config used to set.
game() { # PLATFORM CORE [system.cfg lines...]
  local platform="$1" core="$2"
  shift 2
  printf '%s\n' "${USER_RA}" >"${TMP}/ra/retroarch.cfg"
  printf '%s\n' "$@" >"${TMP}/system.cfg"
  bash "${SCRIPTS}/setsettings.sh" "${platform}" "/roms/${platform}/Game.bin" "${core}" \
    --controllers=" -p1index 0 -p1guid abc " --autosave="" --snapshot="" >"${TMP}/stdout" 2>/dev/null # atari800 options live under /storage
}
# Atari800 also runs 800/XL games: a 5200 game must not leave a core remap
# behind (the core picks the 5200 joystick itself).
for core in atari800 a5200; do
  rm -rf "${RM}"
  game atari5200 "${core}"
  check "atari5200 on ${core}: no core remap" "[ ! -e '${RM}/Atari800/Atari800.rmp' ] && [ ! -e '${RM}' ]"
  check "atari5200 on ${core}: nothing dead in the append config" "! grep -q '^input_libretro_device_p' '${A}'"
done

# Netplay host only: a multitap for this run, from a copy of the user's
# remaps in a run folder; the user's folder is left as it was.
RR="${SETSETTINGS_RUN_REMAPS}"
rm -rf "${RM}" "${RR}"
mkdir -p "${RM}/Snes9x"
echo 'input_player1_btn_b = "8"' >"${RM}/Snes9x/Game.rmp"
game snes snes9x
check "snes9x without netplay: no run remaps" "[ ! -e '${RR}' ] && ! grep -q '^input_remapping_directory' '${A}'"
game snes snes9x global.netplay=1 global.netplay.mode=host
check "snes9x host: multitap on port 2 for this run" \
  "has 'input_libretro_device_p2 = \"257\"' '${RR}/Snes9x/Snes9x.rmp'"
check "snes9x host: RetroArch reads the run folder" "has 'input_remapping_directory = \"${RR}\"' '${A}'"
check "snes9x host: the user's game remap is in the run folder" "has 'input_player1_btn_b = \"8\"' '${RR}/Snes9x/Game.rmp'"
check "snes9x host: nothing written to the user's remaps" "[ ! -e '${RM}/Snes9x/Snes9x.rmp' ]"
game megadrive genesis_plus_gx global.netplay=1 global.netplay.mode=host
check "genesis_plus_gx host: 4-Way Play on port 2" \
  "has 'input_libretro_device_p2 = \"1025\"' '${RR}/Genesis Plus GX/Genesis Plus GX.rmp'"
check "genesis_plus_gx host: an older run folder is not reused" "[ ! -e '${RR}/Snes9x/Snes9x.rmp' ]"

# Hotkeys: once, then RetroArch's own changes stay; --force rewrites.
HK="${SCRIPTS}/archr-retroarch-hotkeys"
R="${TMP}/ra/retroarch.cfg"
rm -f "${TMP}/ra/.archr-hotkeys" "${TMP}/ra/.archr-hotkeys-menu-combo"
run "system.autohotkeys=1"
check "first game writes the hotkeys" "has 'input_menu_toggle_btn = \"2\"' '${R}' && has 'input_toggle_fast_forward_btn = \"7\"' '${R}'"
check "no combo by default, SELECT+X still opens the menu" "has 'input_menu_toggle_gamepad_combo = \"0\"' '${R}' && has 'input_enable_hotkey_btn = \"12\"' '${R}'"
check "stamp written" "[ -e '${TMP}/ra/.archr-hotkeys' ]"
sed -i 's/^input_menu_toggle_btn = .*/input_menu_toggle_btn = "9"/' "${R}"
cp "${R}" "${TMP}/saved.cfg"
printf '%s\n' "system.autohotkeys=1" >"${TMP}/system.cfg"
bash "${SCRIPTS}/setsettings.sh" gba x.gba mgba >/dev/null
check "a hotkey changed in RetroArch stays" "has 'input_menu_toggle_btn = \"9\"' '${R}'"
check "player binds are no longer deleted" "has 'input_player1_a_btn = \"1\"' '${R}'"
bash "${HK}" --force "${R}"
check "--force restores the hotkeys" "has 'input_menu_toggle_btn = \"2\"' '${R}'"
check "--force keeps one line per key" "[ \$(grep -c '^input_menu_toggle_btn' '${R}') = 1 ]"
printf '%s\n' "system.autohotkeys=0" >"${TMP}/system.cfg"
sed -i 's/^input_menu_toggle_btn = .*/input_menu_toggle_btn = "9"/' "${R}"
bash "${HK}" --force "${R}"
check "autohotkeys=0 writes nothing" "has 'input_menu_toggle_btn = \"9\"' '${R}'"
printf '%s\n' "system.autohotkeys=1" >"${TMP}/system.cfg"
check "stamp names the built-in pad" "[ \"\$(cat '${TMP}/ra/.archr-hotkeys')\" = odroidgo3-joypad ]"
bash "${HK}" "${R}"
check "same pad: hotkeys stay" "has 'input_menu_toggle_btn = \"9\"' '${R}'"
echo "old-joypad" >"${TMP}/ra/.archr-hotkeys"
bash "${HK}" "${R}"
check "another built-in pad: written again" "has 'input_menu_toggle_btn = \"2\"' '${R}'"

# L3+R3 belongs to the player. Upgrades already have the pad stamp, so
# migrating that combo must not reinstall all the other hotkeys.
COMBO=input_menu_toggle_gamepad_combo
for device in RK3326 RK3562 RK3399 RK3588 S922X SM8250; do
  factory="${PKG}/../emulators/libretro/retroarch/sources/${device}/retroarch.cfg"
  check "${device} reserves L3+R3 for the player" "has '${COMBO} = \"0\"' '${factory}' && has 'input_menu_toggle_btn = \"2\"' '${factory}'"
done
# Use a separate path for each existing installation.
mkdir -p "${TMP}/upgrade"
echo odroidgo3-joypad >"${TMP}/upgrade/.archr-hotkeys"
OLD="${TMP}/upgrade/retroarch.cfg"
printf '%s\n' 'input_enable_hotkey_btn = "8"' 'input_menu_toggle_btn = "9"' \
  'network_cmd_enable = "false"' 'input_menu_toggle_gamepad_combo = "2"' >"${OLD}"
printf '%s\n' "system.autohotkeys=0" >"${TMP}/system.cfg"
bash "${HK}" --force "${OLD}"
check "opt-out keeps even the old combo" "has '${COMBO} = \"2\"' '${OLD}'"
printf '%s\n' "system.autohotkeys=1" >"${TMP}/system.cfg"
SETSETTINGS_RETROARCH="${TMP}/upgrade" bash "${SCRIPTS}/setsettings.sh" gba x.gba mgba >/dev/null
check "migrate the old combo even on the same pad" "has '${COMBO} = \"0\"' '${OLD}' && [ \$(grep -c '^${COMBO}' '${OLD}') = 1 ]"
check "keep the user's menu button, hotkey and network setting" "has 'input_menu_toggle_btn = \"9\"' '${OLD}' && has 'input_enable_hotkey_btn = \"8\"' '${OLD}' && has 'network_cmd_enable = \"false\"' '${OLD}'"
sed -i "s/^${COMBO} = .*/${COMBO} = \"2\"/" "${OLD}"
bash "${HK}" "${OLD}"
check "a later explicit L3+R3 choice stays" "has '${COMBO} = \"2\"' '${OLD}'"
mkdir -p "${TMP}/custom"
CUSTOM="${TMP}/custom/retroarch.cfg"
printf '%s\n' 'video_smooth = "true"' 'input_menu_toggle_gamepad_combo = "9"' >"${CUSTOM}"
bash "${HK}" --force "${CUSTOM}"
check "a different combo survives --force" "has '${COMBO} = \"9\"' '${CUSTOM}' && [ \$(grep -c '^${COMBO}' '${CUSTOM}') = 1 ]"

# After the game: what RetroArch saved from the append config goes back to
# the user's value; what the user changed in the game stays.
UA="${SCRIPTS}/archr-retroarch-unappend"
printf '%s\n' "${USER_RA}" 'menu_driver = "rgui"' 'input_menu_toggle_btn = "2"' >"${TMP}/ra/retroarch.cfg"
printf '%s\n' "global.retroarch.menu_driver=ozone" "gba.integerscale=1" "system.autohotkeys=0" >"${TMP}/system.cfg"
bash "${SCRIPTS}/setsettings.sh" gba "/roms/gba/Game (USA).gba" mgba --controllers="" --autosave="" --snapshot="" >/dev/null
# RetroArch saved on exit: the lent values (~/ for the home folder, true
# for 1), a hotkey and the menu changed by the user, and keys of its own.
sed -e 's/^video_scale_integer = .*/video_scale_integer = "true"/' \
    -e 's/^input_menu_toggle_btn = .*/input_menu_toggle_btn = "9"/' \
    -e 's/^menu_driver = .*/menu_driver = "xmb"/' "${A}.base" >"${TMP}/ra/retroarch.cfg"
grep -E '^(savestate_directory|savestate_auto_load|input_player1_analog_dpad_mode) = ' "${A}" |
  sed "s|\"${TMP}/|\"~/|" >>"${TMP}/ra/retroarch.cfg"
echo 'netplay_fade_chat = "true"' >>"${TMP}/ra/retroarch.cfg"
check "unappend fixture: the lent folder is saved as ~/" "grep -q '^savestate_directory = \"~/' '${TMP}/ra/retroarch.cfg'"
HOME="${TMP}" bash "${UA}" "${TMP}/ra/retroarch.cfg" "${A}"
R="${TMP}/ra/retroarch.cfg"
check "unappend: lent keys the user had come back" "has 'video_scale_integer = \"true\"' '${R}' && [ \$(grep -c '^video_scale_integer = ' '${R}') = 1 ]"
check "unappend: lent keys the user never had go away" \
  "! grep -Eq '^(savestate_directory|savestate_auto_load|input_player1_analog_dpad_mode) = ' '${R}'"
check "unappend: a hotkey changed in the game stays" "has 'input_menu_toggle_btn = \"9\"' '${R}'"
check "unappend: a menu changed in the game stays" "has 'menu_driver = \"xmb\"' '${R}'"
check "unappend: RetroArch's own new keys stay" "has 'netplay_fade_chat = \"true\"' '${R}'"
check "unappend: the user's other keys stay" "has 'input_overlay_opacity = \"0.5\"' '${R}'"
check "unappend: done once" "[ ! -e '${A}.base' ] && [ ! -e '${R}.unappend' ]"
cp "${R}" "${TMP}/saved.cfg"
HOME="${TMP}" bash "${UA}" "${R}" "${A}"
check "unappend: nothing without a game" "cmp -s '${R}' '${TMP}/saved.cfg'"
bash "${SCRIPTS}/setsettings.sh" gba "/roms/gba/Game (USA).gba" mgba --controllers="" --autosave="" --snapshot="" >/dev/null
cp "${R}" "${TMP}/saved.cfg"
HOME="${TMP}" bash "${UA}" "${R}" "${A}"
check "unappend: RetroArch saved nothing, nothing changes" "cmp -s '${R}' '${TMP}/saved.cfg' && [ ! -e '${A}.base' ]"

# Migration: old factory values go, user values and other keys stay, once.
# An older installation: today's defaults plus some of the old factory lines.
{ grep -v '^migration\.' "${PKG}/config/system/configs/system.cfg"
  printf '%s\n' gba.ratio=3/2 global.bezel=thebezelproject snes.integerscale=0 \
    snes.ratio=16/9 global.ratio=core global.rewind=0; } >"${TMP}/system.cfg"
echo "nes.integerscale=1" >>"${TMP}/system.cfg"
bash "${SCRIPTS}/archr-retroarch-defaults"
C="${TMP}/system.cfg"
check "factory gba ratio removed" "! grep -q '^gba.ratio=' '${C}'"
check "factory bezel removed" "! grep -q '^global.bezel=' '${C}'"
check "factory integerscale removed" "! grep -q '^snes.integerscale=' '${C}'"
check "factory global ratio and rewind removed" "! grep -Eq '^global.(ratio|rewind)=' '${C}'"
check "user ratio kept" "has 'snes.ratio=16/9' '${C}'"
check "user integerscale kept" "has 'nes.integerscale=1' '${C}'"
check "unrelated keys kept" "has 'global.autosave=1' '${C}' && has 'system.hostname=archr' '${C}'"
check "migration marked done" "has 'migration.retroarch_defaults=1' '${C}'"
echo "gba.ratio=3/2" >>"${C}"
bash "${SCRIPTS}/archr-retroarch-defaults"
check "migration runs once" "has 'gba.ratio=3/2' '${C}'"

# Second step: the factory menu driver goes and RetroArch saves on exit,
# only where they hold the factory value; once.
{ grep -v '^migration\.retroarch_menu' "${PKG}/config/system/configs/system.cfg"
  echo global.retroarch.menu_driver=ozone; } >"${C}"
printf '%s\n' 'menu_driver = "rgui"' 'config_save_on_exit = "false"' >"${TMP}/ra/retroarch.cfg"
bash "${SCRIPTS}/archr-retroarch-defaults"
check "factory menu driver removed" "! grep -q '^global.retroarch.menu_driver=' '${C}'"
check "RetroArch saves on exit" "has 'config_save_on_exit = \"true\"' '${TMP}/ra/retroarch.cfg'"
check "retroarch.cfg menu kept" "has 'menu_driver = \"rgui\"' '${TMP}/ra/retroarch.cfg'"
check "second step marked done" "has 'migration.retroarch_menu=1' '${C}'"
check "first step not run again" "has 'gba.ratio=3/2' '${C}' || ! grep -q '^gba.ratio=' '${C}'"
echo global.retroarch.menu_driver=xmb >>"${C}"
sed -i 's/^config_save_on_exit = .*/config_save_on_exit = "false"/' "${TMP}/ra/retroarch.cfg"
bash "${SCRIPTS}/archr-retroarch-defaults"
check "second step runs once" "has 'global.retroarch.menu_driver=xmb' '${C}' && has 'config_save_on_exit = \"false\"' '${TMP}/ra/retroarch.cfg'"
{ grep -v '^migration\.retroarch_menu' "${PKG}/config/system/configs/system.cfg"
  echo global.retroarch.menu_driver=xmb; } >"${C}"
bash "${SCRIPTS}/archr-retroarch-defaults"
check "a menu driver the user chose stays" "has 'global.retroarch.menu_driver=xmb' '${C}'"
check "factory system.cfg has no menu driver" "! grep -q '^global.retroarch.menu_driver=' '${PKG}/config/system/configs/system.cfg'"
# Both steps done: the boot (001-setup) leaves without sourcing the
# profile, which cost more than the check (~0.15 s idle on an R36S).
cp "${SETSETTINGS_PROFILE}" "${TMP}/profile.real"
printf '%s\n' ": >'${TMP}/profile-sourced'" ". '${TMP}/profile.real'" >"${SETSETTINGS_PROFILE}"
export SETSETTINGS_CONF="${C}"
printf '%s\n' migration.retroarch_defaults=1 migration.retroarch_menu=1 gba.ratio=3/2 >"${C}"
rm -f "${TMP}/profile-sourced"
bash "${SCRIPTS}/archr-retroarch-defaults"
check "both steps done: profile not sourced" "[ ! -e '${TMP}/profile-sourced' ]"
check "both steps done: config untouched" "has 'gba.ratio=3/2' '${C}'"
printf '%s\n' migration.retroarch_defaults=1 global.retroarch.menu_driver=ozone >"${C}"
bash "${SCRIPTS}/archr-retroarch-defaults"
check "a step left: profile sourced" "[ -e '${TMP}/profile-sourced' ]"
check "a step left: it runs" "has 'migration.retroarch_menu=1' '${C}' && ! grep -q '^global.retroarch.menu_driver=ozone' '${C}'"
unset SETSETTINGS_CONF
cp "${TMP}/profile.real" "${SETSETTINGS_PROFILE}"
check "paste is never called" "[ ! -e '${TMP}/paste-calls' ]"

# Azahar must never fall back to GL, including stale game or system settings.
azahar() {
  printf '%s\n' "${USER_RA}" >"${TMP}/ra/retroarch.cfg"
  printf '%s\n' "$@" >"${TMP}/system.cfg"
  bash "${SCRIPTS}/setsettings.sh" 3ds "/roms/3ds/Game.3dsx" "${CORE_UNDER_TEST:-azahar}" \
    --controllers="" --autosave="" --snapshot="" >"${TMP}/stdout"
}
for override in '' 'global.graphics_backend=opengl' '3ds.graphics_backend=opengl' \
                '3ds["Game.3dsx"].graphics_backend=opengl' '3ds.graphics_backend=vulkan'; do
  azahar "$override"
  check "azahar: Vulkan only ($override)" \
    "has 'video_driver = \"vulkan\"' '${A}' && [ \$(grep -c '^video_driver = ' '${A}') = 1 ]"
done
CORE_UNDER_TEST=mgba azahar
check "other cores: driver left to RetroArch" "! grep -q '^video_driver = ' '${A}'"
USER_RA_KEEP=${USER_RA}
USER_RA='video_driver = "vulkan"'
CORE_UNDER_TEST=gpsp azahar
check "a 32-bit core over a saved vulkan driver: gl" \
  "has 'video_driver = \"gl\"' '${A}' && [ \$(grep -c '^video_driver = ' '${A}') = 1 ]"
CORE_UNDER_TEST=mgba azahar
check "a 64-bit core over a saved vulkan driver: left to RetroArch" "! grep -q '^video_driver = ' '${A}'"
USER_RA=${USER_RA_KEEP}
CORE_UNDER_TEST=mgba azahar "3ds.graphics_backend=vulkan"
check "other cores on libmali: Vulkan still needs panfrost" \
  "[ -d /sys/module/panfrost ] || has 'video_driver = \"gl\"' '${A}'"
azahar "global.audiolatency=32"
check "azahar: 128 ms over the global latency" \
  "has 'audio_latency = \"128\"' '${A}' && [ \$(grep -c '^audio_latency = ' '${A}') = 1 ]"
azahar "global.audiolatency=32" "3ds.audiolatency=64"
check "azahar: the 3ds system's own latency wins" "has 'audio_latency = \"64\"' '${A}'"
azahar "3ds.audiolatency=64" '3ds["Game.3dsx"].audiolatency=96'
check "azahar: the game's own latency wins" "has 'audio_latency = \"96\"' '${A}'"
CORE_UNDER_TEST=mgba azahar "global.audiolatency=32"
check "other cores keep the global latency" "has 'audio_latency = \"32\"' '${A}'"


# A private, temporary credential is the only token the offline client sees.
cat >"$TMP/nopaste/archr-ra-offline" <<'PROXY'
#!/bin/bash
echo "$*" >>"$TMP_RA_CALLS"
[[ $1 == prepare && $2 == Archer && ! -e "$TMP_RA_FAIL" ]] || exit 1
echo 1234567890abcdef1234567890abcdef
PROXY
cat >"$TMP/nopaste/archr-toast" <<'TOAST'
#!/bin/bash
echo "$*" >>"$TMP_RA_CALLS.toast"
TOAST
chmod +x "$TMP/nopaste/archr-ra-offline" "$TMP/nopaste/archr-toast"
export TMP_RA_CALLS="$TMP/ra-calls" TMP_RA_FAIL="$TMP/ra-fail"
ra=(global.retroachievements=1 global.retroachievements.username=Archer global.retroachievements.token=test-real-token global.retroachievements.hardcore=0)
run "${ra[@]}"
check 'offline opt-in defaults to off' "test ! -f '$TMP_RA_CALLS' && has 'cheevos_token = \"test-real-token\"' '$A'"
ra+=(global.retroachievements.offline=1 global.retroachievements.encore=1)
run "${ra[@]}"
check 'offline uses loopback only' "has 'cheevos_custom_host = \"http://127.0.0.1:47861\"' '$A'"
check 'offline hands RetroArch only a temporary token' "has 'cheevos_token = \"1234567890abcdef1234567890abcdef\"' '$A' && ! grep -q test-real-token '$A' '$TMP/stdout'"
check 'offline disables encore and leaderboards' "has 'cheevos_start_active = \"false\"' '$A' && has 'cheevos_leaderboards_enable = \"disabled\"' '$A'"
check 'private append' "test \$(stat -c %a '$A') = 600"
grep '^cheevos_' "$A" >>"$R"
HOME="$TMP" bash "$UA" "$R" "$A"
check 'unappend removes proxy and temporary token' "! grep -Eq '127.0.0.1|1234567890abcdef' '$R'"
run "${ra[@]}" game.wifi=off wifi.enabled=1 system.language=pt_BR
check 'warns before the Wi-Fi policy prevents first preparation' "grep -q Wi-Fi '$TMP_RA_CALLS.toast'"
run "${ra[@]}" gba.retroachievements.offline=0
check 'per-system opt out' "! grep -q 127.0.0.1 '$A'"
run "${ra[@]}" gba.retroachievements.token=other
check 'mismatched local token cannot reach the proxy' "has 'cheevos_enable = \"false\"' '$A'"
run "${ra[@]}" gba.retroachievements.hardcore=1
check 'per-system hardcore goes directly to RetroAchievements' "has 'cheevos_custom_host = \"https://retroachievements.org\"' '$A' && has 'cheevos_token = \"test-real-token\"' '$A'"
run "${ra[@]}" 'gba["Game (USA).gba"].retroachievements.hardcore=1'
check 'per-game hardcore also bypasses the proxy' "has 'cheevos_custom_host = \"https://retroachievements.org\"' '$A'"
run "${ra[@]/hardcore=0/hardcore=1}" gba.retroachievements.hardcore=0
check 'global hardcore suspends offline even with a local override' "! grep -q 127.0.0.1 '$A'"
touch "$TMP_RA_FAIL"
run "${ra[@]}"
check 'failed or occupied proxy never receives credentials' "has 'cheevos_enable = \"false\"' '$A' && ! grep -Eq 'test-real-token|127.0.0.1' '$A'"
check 'only eligible launches contact the service' "test -f '$TMP_RA_CALLS' && test \$(wc -l <'$TMP_RA_CALLS') = 3 && ! grep -q token '$TMP_RA_CALLS'"

exit "${FAILED}"
