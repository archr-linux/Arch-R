#!/usr/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Based on start_ppsspp.sh, Copyright (C) 2023 JELOS

. /etc/profile
set_kill set "-9 archer-3000"

CONF_DIR=/storage/.config/archer-3000
SYSTEM="$CONF_DIR/PSP/SYSTEM"
INI="$SYSTEM/ppsspp.ini"
mkdir -p "$SYSTEM" || exit 1
for file in ppsspp.ini controls.ini; do
  if [ ! -s "$SYSTEM/$file" ]; then
    cp "/usr/config/archer-3000/PSP/SYSTEM/$file" "$SYSTEM/$file" || exit 1
  fi
done

# Saves, installed content and states are the ones stock PPSSPP uses here
# (/storage/roms/psp/PSP, savestates/psp/ppsspp-sa), so a player finds them
# in either emulator. The first betas kept their own under CONF_DIR: they
# move over once, and with the same save on both sides the newer one is
# used and the other kept in SAVEDATA.antes. (States: SaveState.cpp.)
CARD=/storage/roms/psp/PSP
mkdir -p "$CARD/SAVEDATA" "$CARD/GAME" /storage/roms/savestates/psp/ppsspp-sa
# the time of the newest file in a save
newest() { find "$1" -type f -printf '%T@\n' 2>/dev/null | sort -n | tail -n 1 | cut -d. -f1; }
for kind in SAVEDATA GAME; do
  [ -d "$CONF_DIR/PSP/$kind" ] || continue
  for old in "$CONF_DIR/PSP/$kind"/*/; do
    [ -d "$old" ] || continue
    name=$(basename "$old")
    new="$CARD/$kind/$name"
    if [ -e "$new" ]; then
      kept="$CARD/$kind.antes/$name"
      [ ! -e "$kept" ] || continue
      mkdir -p "$CARD/$kind.antes"
      if [ "$(newest "$old")" -gt "$(newest "$new")" ] 2>/dev/null; then
        mv "$new" "$kept" || continue
      else
        mv "$old" "$kept"
        continue
      fi
    fi
    # Across partitions mv copies: under another name until it is whole.
    rm -rf "${new:?}.part"
    cp -r "$old" "$new.part" && mv "$new.part" "$new" && rm -rf "${old:?}"
  done
  rmdir "$CONF_DIR/PSP/$kind" 2>/dev/null
done
# Cheats, textures and plugins the player added to stock PPSSPP: the same
# folders, while this emulator has none of its own.
STOCK=/storage/.config/ppsspp/PSP
for kind in Cheats TEXTURES PLUGINS; do
  [ -d "$STOCK/$kind" ] && [ ! -L "$CONF_DIR/PSP/$kind" ] || continue
  rmdir "$CONF_DIR/PSP/$kind" 2>/dev/null
  [ -e "$CONF_DIR/PSP/$kind" ] || ln -s "$STOCK/$kind" "$CONF_DIR/PSP/$kind"
done
# Select+R2 held is fast-forward; an older controls.ini gets it once (see
# start_ppsspp.sh; migrate-ff.py keeps the user's own mapping).
if [ ! -e "$SYSTEM/.archr-ff-v1" ] &&
   grep -Fxq 'Fast-forward = 1-61,10-196:10-4010' /usr/config/archer-3000/PSP/SYSTEM/controls.ini 2>/dev/null; then
  python3 /usr/libexec/archer-3000/migrate-ff.py "$SYSTEM/controls.ini" || echo 'fast-forward migration failed' >&2
fi

# PPSSPP draws its menus for larger screens: at its own scale (-1) half the
# text is cut at 640x480. Once, a config still on it gets ours.
if [ ! -e "$SYSTEM/.archr-ui-scale-v1" ]; then
  if ! grep -q '^UIScaleFactor =' "$INI"; then
    sed -i '0,/\[General\]/s//&\nUIScaleFactor = -4/' "$INI"
  else
    sed -i 's/^UIScaleFactor = -1\r\{0,1\}$/UIScaleFactor = -4/' "$INI"
  fi && touch "$SYSTEM/.archr-ui-scale-v1"
fi

# Select+Start quits the game, but 300 seconds after the last save PPSSPP asks
# first, and pressing the pair again does not answer: people thought the game
# was stuck and reset the console. Once, a config still on that default stops
# asking, the per-game ones too; a time the player chose stays.
if [ ! -e "$SYSTEM/.archr-exit-ask-v1" ]; then
  if ! grep -q '^AskForExitConfirmationAfterSeconds =' "$INI"; then
    sed -i '0,/\[General\]/s//&\nAskForExitConfirmationAfterSeconds = 0/' "$INI"
  fi
  for ini in "$INI" "$SYSTEM"/*_ppsspp.ini; do
    [ -f "$ini" ] || continue
    sed -i 's/^AskForExitConfirmationAfterSeconds = 300\r\{0,1\}$/AskForExitConfirmationAfterSeconds = 0/' "$ini"
  done
  touch "$SYSTEM/.archr-exit-ask-v1"
fi

GAME=${1##*/}
PLATFORM=${2##*/}
setting() { get_setting "$1" "$PLATFORM" "$GAME"; }

# PPSSPP keeps command-line overrides out of the player's ppsspp.ini.
opts=(--memstick="$CONF_DIR" --pause-menu-exit)
bool_option() {
  case "$2" in
    1) opts+=("--enable-config-bool=$1") ;;
    0) opts+=("--disable-config-bool=$1") ;;
  esac
}

# A Vulkan ICD without SDL Wayland surface support fails before the menu.
gpu_vulkan() {
  [ -d /sys/module/panfrost ] && return 0
  [ -d /sys/module/mali_kbase ] && [ -s /usr/share/vulkan/icd.d/mali.json ] &&
    [ -s /usr/share/vulkan/implicit_layer.d/VkLayer_window_system_integration.json ]
}
if ! gpu_vulkan || ! grep -q VK_KHR_wayland_surface /usr/lib/libSDL3.so.0 2>/dev/null; then
  export VK_DRIVER_FILES=/dev/null VK_ICD_FILENAMES=/dev/null
  opts+=(--graphics=opengl)
else
  renderer=$(setting graphics_backend)
  case "$renderer" in opengl|vulkan) opts+=("--graphics=$renderer") ;; esac
fi

resolution=$(setting internal_resolution)
case "$resolution" in [1-4]) opts+=("--resolution-scale=$resolution") ;; esac
clock=$(setting clock_speed)
case "$clock" in 0|222|333) opts+=("--cpu-mhz=$clock") ;; esac
fps=$(setting show_fps)
case "$fps" in 0|1) opts+=("--show-fps=$fps") ;; esac
bool_option VerticalSync "$(setting vsync)"

auto=$(setting auto_frame_skip)
skip=$(setting frame_skip)
effects=$(setting skip_buffer_effects)
# PPSSPP cannot use automatic skipping with buffer effects disabled.
if [ "$auto" = 1 ]; then
  effects=0
  case "$skip" in 1|2) ;; *) skip=2 ;; esac
elif [ "$effects" = 1 ]; then
  auto=0
fi
if [ "$auto" = 0 ] && [ -z "$skip" ]; then skip=0; fi
case "$skip" in
  [0-2]) opts+=("--frame-skip=$skip") ;;
  [3-9]) opts+=(--frame-skip=2) ;;
esac
bool_option AutoFrameSkip "$auto"
bool_option SkipBufferEffects "$effects"

# Keep the frontend's login in this emulator's own memory stick.
account="$SYSTEM/ppsspp_retroachievements.dat"
if [ "$(get_setting global.retroachievements)" = 1 ]; then
  username=$(get_setting global.retroachievements.username)
  token=$(get_setting global.retroachievements.token)
  if [[ "$username" =~ ^[a-zA-Z0-9_]+$ ]] && [ -n "$token" ]; then
    (umask 077; printf '%s' "$token" > "$account") || exit 1
    chmod 600 "$account" || exit 1
    sed -i "s/^AchievementsUserName =.*/AchievementsUserName = $username/" "$INI" || exit 1
    bool_option AchievementsEnable 1
    bool_option AchievementsChallengeMode "$(get_setting global.retroachievements.hardcore)"
  else
    bool_option AchievementsEnable 0
  fi
else
  bool_option AchievementsEnable 0
fi

# RK3326 runtime options shared by every title. JIT warmup stays local.
unset PPSSPP_ARM64_PGO
export PPSSPP_ARM64_COLD_STUBS=1 PPSSPP_ARM64_EXTRA_GPRS=1 PPSSPP_ARM64_COND_LINKS=1
export PPSSPP_ARM64_SKIN_PAIRS=1 PPSSPP_LINUX_THP=1 PPSSPP_EMU_CPU=1
export PPSSPP_GE_GROUP_REPEATS=1 PPSSPP_VULKAN_STRIP_CACHE=1
export PPSSPP_VULKAN_STRIP_RUNS=1 PPSSPP_VULKAN_DRIVER_CACHE=1
# Use the system Mesa patch for direct indexed draws on PanVK.
if [ -d /sys/module/panfrost ]; then
  export PANVK_CPU_INDEX_MINMAX=1 PAN_MESA_DEBUG=forcepack MESA_GLTHREAD=true
fi

prefix=()
case "$(setting cores)" in
  little) read -ra prefix <<< "$SLOW_CORES" ;;
  big) read -ra prefix <<< "$FAST_CORES" ;;
esac
exec "${prefix[@]}" /usr/bin/archer-3000 "${opts[@]}" "$1"
