#!/bin/sh
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2023 JELOS (https://github.com/JustEnoughLinuxOS)

. /etc/profile
set_kill set "-9 ppsspp"

SOURCE_DIR="/usr/config/ppsspp"
CONF_DIR="/storage/.config/ppsspp"
PPSSPP_INI="PSP/SYSTEM/ppsspp.ini"

# Check if conf dir exists
if [ ! -d "${CONF_DIR}" ]
then
  cp -rf ${SOURCE_DIR} ${CONF_DIR}
fi

# PPSSPP reads its assets from ${CONF_DIR}/assets (/usr/bin/assets points
# there), copied above on the first start only. A newer PPSSPP with older
# assets can be far slower: since v1.20.4 a missing ui_images/buttons.svg
# rebuilt the UI atlas on every frame (God of War on the R36S at 17-22%
# speed instead of 100%). The copy follows the package: refreshed whenever
# its .archr-assets-version changes; files the player added stay.
ASSETS_STAMP=".archr-assets-version"
if [ -f "${SOURCE_DIR}/assets/${ASSETS_STAMP}" ] &&
   ! cmp -s "${SOURCE_DIR}/assets/${ASSETS_STAMP}" "${CONF_DIR}/assets/${ASSETS_STAMP}"; then
  mkdir -p "${CONF_DIR}/assets"
  rsync -a --checksum --exclude "${ASSETS_STAMP}" "${SOURCE_DIR}/assets/" "${CONF_DIR}/assets/" &&
    cp -f "${SOURCE_DIR}/assets/${ASSETS_STAMP}" "${CONF_DIR}/assets/${ASSETS_STAMP}"
fi

# Check if savestate dir exists
if [ ! -d "/storage/roms/savestates/psp/ppsspp-sa" ]; then
  mkdir -p "/storage/roms/savestates/psp/ppsspp-sa"
fi

#Launcher settings, per game or per system in system.cfg (psp.frame_skip=2,
#psp["Game.iso"].skip_buffer_effects=1). Each is written to ppsspp.ini only
#when it is set: what the player changes in PPSSPP itself (Tools) stays for
#everything left unset. Before, every start wrote a default over it.
ARG=${1//[\\]/}
GAME=$(echo "${1}"| sed "s#^/.*/##")
PLATFORM=$(echo "${2}"| sed "s#^/.*/##")
INI="${CONF_DIR}/${PPSSPP_INI}"
# ini_set KEY VALUE: one key of ppsspp.ini
ini_set() {
  sed -i "/^${1} =/c\\${1} = ${2}" "${INI}"
}
# Once per config: four keys back to PPSSPP's own defaults, which run
# faster on the RK3326 (GTA VCS 70% -> 78% on a Soy Sauce, 2026-11-18)
# than the values we shipped before. Only a key still at the value we
# shipped changes: one the player set in PPSSPP stays. New installs get
# them from the ini already.
DEFAULTS_MARK="${CONF_DIR}/.defaults-20261119"
# ini_back KEY DEFAULT OLD...: KEY to DEFAULT while it is one of OLD
ini_back() {
  key=$1 default=$2 now=$(sed -n "s/^${1} = //p" "${INI}")
  shift 2
  for old in "$@"; do
    [ "${now}" = "${old}" ] && ini_set "${key}" "${default}" && return
  done
}
if [ -f "${INI}" ] && [ ! -e "${DEFAULTS_MARK}" ]; then
  ini_back HighQualityDepth True 0 False
  ini_back TextureBackoffCache False True 1
  ini_back RenderDuplicateFrames False True 1
  ini_back SkipGPUReadbackMode 0 1
  touch "${DEFAULTS_MARK}"
fi
# PPSSPP draws its menus for larger screens: at its own scale (-1) half the
# text is cut at 640x480. Once, on the RK3326, a config still on it gets ours.
SCALE_MARK="${CONF_DIR}/.ui-scale-20261231"
if [ -f "${INI}" ] && [ ! -e "${SCALE_MARK}" ] &&
   grep -q '^UIScaleFactor = -4' "${SOURCE_DIR}/${PPSSPP_INI}"; then
  if grep -q '^UIScaleFactor =' "${INI}"; then
    ini_back UIScaleFactor -4 -1
  else
    sed -i '0,/\[General\]/s//&\nUIScaleFactor = -4/' "${INI}"
  fi
  touch "${SCALE_MARK}"
fi
# Select+Start quits the game, but 300 seconds after the last save PPSSPP asks
# first, and pressing the pair again does not answer: people thought the game
# was stuck and reset the console. Once, a config still on that default stops
# asking, the per-game ones too; a time the player chose stays.
EXIT_MARK="${CONF_DIR}/.exit-ask-20270101"
if [ -f "${INI}" ] && [ ! -e "${EXIT_MARK}" ]; then
  if ! grep -q '^AskForExitConfirmationAfterSeconds =' "${INI}"; then
    sed -i '0,/\[General\]/s//&\nAskForExitConfirmationAfterSeconds = 0/' "${INI}"
  fi
  for ini in "${INI}" "${INI%/*}"/*_ppsspp.ini; do
    [ -f "${ini}" ] || continue
    sed -i 's/^AskForExitConfirmationAfterSeconds = 300\r\{0,1\}$/AskForExitConfirmationAfterSeconds = 0/' "${ini}"
  done
  touch "${EXIT_MARK}"
fi
ASKIP=$(get_setting auto_frame_skip "${PLATFORM}" "${GAME}")
FSKIP=$(get_setting frame_skip "${PLATFORM}" "${GAME}")
FSKIP_USER=${FSKIP}
FPS=$(get_setting show_fps "${PLATFORM}" "${GAME}")
IRES=$(get_setting internal_resolution "${PLATFORM}" "${GAME}")
GRENDERER=$(get_setting graphics_backend "${PLATFORM}" "${GAME}")
SKIPB=$(get_setting skip_buffer_effects "${PLATFORM}" "${GAME}")
# Chains of Olympus and Ghost of Sparta, including demos. Share the same
# IDs between the launch profile and PPSSPP's per-disc compatibility flag.
GOW_IDS="UCUS98737 UCAS40323 NPHG00092 NPEG00044 NPEG00045 NPJG00120 NPUG80508 UCJS10114 UCES01401 UCES01473
NPEG90035 NPUG70125 NPJG90095 UCAS40198 UCUS98653 UCES00842 ULJM05438 ULJM05348 UCKS45084 NPUG80325
NPEG00023 NPHG00027 NPHG00028 NPJH50170 UCET00844 UCUS98705 UCED00971 UCUS98713"

# Only manage our tagged defaults. PPSSPP reads the first matching section,
# so merge into it and keep explicit values (even a player's "false").
gow_compat() {
  local compat="${CONF_DIR}/PSP/SYSTEM/compat.ini" source=/dev/null tmp
  [ ! -f "$compat" ] || source=$compat
  [ "$1" = 1 ] || [ "$source" != /dev/null ] || return 0
  [ "$1" = 1 ] || grep -qF '# ArchR GoW 30' "$source" || return 0
  tmp=$(mktemp "${compat}.XXXXXX") || return 1
  if ! awk -v enable="$1" -v ids="$GOW_IDS" '
    BEGIN { count = split(ids, games, /[[:space:]]+/); tag = " # ArchR GoW 30" }
    {
      line = $0
      sub(/^\357\273\277/, "", line)
      if (line ~ /^\[/) {
        active = !section && tolower(line) ~ /^\[frameratehack30\]/
        if (active) section = n + 1
      } else if (active) {
        if (line ~ /^[A-Z0-9]+ = true # ArchR GoW 30\r?$/) next
        key = line
        sub(/=.*/, "", key)
        gsub(/[[:space:]]/, "", key)
        seen[toupper(key)] = 1
        if (line ~ /[^[:space:]]/) own = 1
      }
      lines[++n] = $0
    }
    END {
      if (!section && enable == 1) {
        lines[++n] = "[FramerateHack30]" tag
        section = n
      }
      for (i = 1; i <= n; ++i) {
        if (i == section && enable != 1 && !own && lines[i] == "[FramerateHack30]" tag) continue
        print lines[i]
        if (i == section && enable == 1)
          for (j = 1; j <= count; ++j)
            if (!(games[j] in seen)) print games[j] " = true" tag
      }
    }' "$source" >"$tmp"; then
    rm -f "$tmp"
    return 1
  fi
  if [ ! -s "$tmp" ]; then
    rm -f "$tmp" "$compat"
  elif cmp -s "$tmp" "$compat"; then
    rm -f "$tmp"
  else
    mv -f "$tmp" "$compat"
  fi
}

RK3326=0
if grep -qs 'rockchip,rk3326' /proc/device-tree/compatible; then
  RK3326=1
  hack=$(get_setting framerate_hack30 "${PLATFORM}" "${GAME}")
  gow_compat "${hack:-1}" || echo "Could not update PPSSPP compat.ini" >&2
fi

# Apply the measured defaults only to verified discs. A recognizable name
# with no readable ID retains the old fallback on every platform.
disc_id=
if [ "$RK3326" = 1 ] && [ -f "$ARG" ]; then
  case "$GAME" in
    *.[iI][sS][oO]|*.[cC][sS][oO]|*.[cC][hH][dD]) disc_id=$(psp-disc-id "$ARG") || disc_id= ;;
  esac
fi
GOW=0
if [ -n "$disc_id" ]; then
  for id in $GOW_IDS; do
    if [ "$id" = "$disc_id" ]; then GOW=1; break; fi
  done
elif [ -z "$SKIPB" ]; then
  case "$GAME" in *"God of War"*) SKIPB=1 ;; esac
fi

# PPSSPP writes the running settings back to the shared ini on exit.
# Restore only profile values, leaving edits made in its menu alone.
restore_profile() {
  local key before during
  while IFS='|' read -r key before during; do
    [ -n "$key" ] || continue
    [ "$(sed -n "s/^$key = //p" "$INI")" = "$during" ] || continue
    ini_set "$key" "$before"
  done <<PROFILE
$profile
PROFILE
}
profile_default() {
  local before
  before=$(sed -n "s/^$1 = //p" "$INI")
  case "$before" in
    True|False|[0-9]|"0 (OPENGL)"|"3 (VULKAN)") profile="$profile
$1|$before|$2" ;;
  esac
}
if [ "$GOW" = 1 ]; then
  profile=
  trap restore_profile EXIT
  if [ -z "$SKIPB" ]; then
    SKIPB=0
    profile_default SkipBufferEffects False
  fi
  if [ "$SKIPB" = 0 ]; then
    if [ -z "$ASKIP" ]; then
      ASKIP=1
      [ "$FSKIP" != 0 ] || ASKIP=0
      if [ "$ASKIP" = 1 ]; then
        profile_default AutoFrameSkip True
      else
        profile_default AutoFrameSkip False
      fi
    fi
    if [ "$ASKIP" = 1 ] && [ -z "$FSKIP" ]; then
      FSKIP=2
      profile_default FrameSkip 2
    fi
  fi
fi
VSYNC=$(get_setting vsync "${PLATFORM}" "${GAME}")
CLOCK_SPEED=$(get_setting clock_speed "${PLATFORM}" "${GAME}")

#Set the cores to use
CORES=$(get_setting "cores" "${PLATFORM}" "${GAME}")
if [ "${CORES}" = "little" ]; then
  EMUPERF="${SLOW_CORES}"
elif [ "${CORES}" = "big" ]; then
  EMUPERF="${FAST_CORES}"
else
  ### All..
  unset EMUPERF
fi

  #Frame skipping. frame_skip=N is the most frames skipped in a row with
  #auto frame skip, the fixed skip without it; auto_frame_skip=0 alone
  #skips nothing. Auto frame skip skips nothing while FrameSkip is 0 (God
  #of War ran at 24% speed, 80% with a cap), so a cap of 0 becomes 2.
  #PPSSPP turns buffer effects back on while auto frame skip is on, so
  #skip_buffer_effects=1 implies a fixed skip, 2 unless frame_skip says
  #otherwise (1 is what dArkOSRE-R36 ships for the R36S,
  #southoz/dArkOSRE-R36@77ef6d941b,
  #files/ROOTFS/opt/ppsspp/backupforromsfolder/ppsspp/PSP/SYSTEM/ppsspp.ini):
  #God of War at 100% speed (30 fps shown), losing its glow.
	case "${ASKIP}" in 0|1) ;; *) ASKIP="" ;; esac
	case "${FSKIP}" in [0-8]) ;; *) FSKIP="" ;; esac
	#The RK3562 (Mali-G52 at 900 MHz) draws every frame: God of War at
	#60/60, 100% with buffer effects skipped and no frame skip.
	SKIP_FIXED=2
	grep -qs 'rockchip,rk3562' /proc/device-tree/compatible && SKIP_FIXED=0
	if [ "${SKIPB}" = "1" ]; then
		[ -z "${ASKIP}" ] && ASKIP=0
		[ "${ASKIP}" = "0" ] && [ -z "${FSKIP}" ] && FSKIP=${SKIP_FIXED}
	fi
	[ "${ASKIP}" = "0" ] && [ -z "${FSKIP}" ] && FSKIP=0
	[ "$GOW" = 0 ] && [ "${ASKIP}" = "1" ] && [ "${FSKIP}" = "0" ] && FSKIP=2
	case "${ASKIP}" in
		0) ini_set AutoFrameSkip False ;;
		1) ini_set AutoFrameSkip True ;;
	esac
	[ -n "${FSKIP}" ] && ini_set FrameSkip "${FSKIP}"

  #Graphics Backend. Vulkan needs a Vulkan driver for the GPU in use:
  #PanVK while panfrost drives it, or the libmali-next ICD (with the WSI
  #layer) while mali_kbase does; an older libmali has none, and a Vulkan
  #backend, set here or in PPSSPP, would not start. The SDL the system
  #loads must have Vulkan too: an SDL without it makes PPSSPP abort
  #("Vulkan support is either not configured in SDL") instead of opening
  #the game. PPSSPP 2.0 runs on SDL3.
	SDL_LIB=/usr/lib/libSDL3.so.0
	sdl_vulkan() { grep -q VK_KHR_wayland_surface "$(readlink -f "${SDL_LIB}")" 2>/dev/null; }
	gpu_vulkan() {
		[ -d /sys/module/panfrost ] && return 0
		[ -d /sys/module/mali_kbase ] && [ -s /usr/share/vulkan/icd.d/mali.json ] && \
			[ -s /usr/share/vulkan/implicit_layer.d/VkLayer_window_system_integration.json ]
	}
	if [ "$GOW" = 1 ] && [ -z "$GRENDERER" ] && [ -d /sys/module/mali_kbase ] &&
		[ ! -d /sys/module/panfrost ] && gpu_vulkan && sdl_vulkan; then
		GRENDERER=vulkan
		profile_default GraphicsBackend "3 (VULKAN)"
	fi
	case "${GRENDERER}" in
		opengl) ini_set GraphicsBackend "0 (OPENGL)" ;;
		vulkan) ini_set GraphicsBackend "3 (VULKAN)" ;;
	esac
	if grep -q '^GraphicsBackend = 3' "${INI}" && { ! gpu_vulkan || ! sdl_vulkan; }; then
		echo "Vulkan unavailable here (GPU driver $(gpu_vulkan && echo with || echo without) Vulkan, SDL $(sdl_vulkan && echo with || echo without) Vulkan): OpenGL"

		GRENDERER="opengl"
		ini_set GraphicsBackend "0 (OPENGL)"
	fi
	# Nor may PPSSPP's own menu switch to Vulkan there: it restarts itself
	# on the new backend and aborts the same way. With no Vulkan driver in
	# sight it finds no Vulkan device and offers none.
	if ! gpu_vulkan || ! sdl_vulkan; then
		export VK_DRIVER_FILES=/dev/null VK_ICD_FILENAMES=/dev/null
	fi
	# PPSSPP marks the backend it starts in FailedGraphicsBackends.txt and
	# clears the mark after 10 frames. A start that dies before that (a
	# crash, a kill) makes the next one fall back to OpenGL without a word
	# and save OpenGL to ppsspp.ini. Vulkan chosen in system.cfg and usable
	# here is what runs: the mark goes. Without a setting it stays.
	FAILED_MARK="${CONF_DIR}/PSP/SYSTEM/FailedGraphicsBackends.txt"
	if [ -s "${FAILED_MARK}" ]; then
		echo "PPSSPP failed to start last time on: $(cat "${FAILED_MARK}")"
		if [ "${GRENDERER}" = "vulkan" ] && grep -q '^GraphicsBackend = 3' "${INI}"; then
			rm -f "${FAILED_MARK}"
		fi
	fi
	# On Vulkan (PanVK) a skip of 1 runs as fast as 2 does on OpenGL, with
	# about 40% more frames (God of War, R36S: 73-84% speed, 22-24 fps
	# against 16): the skip that skip_buffer_effects implies is 1 there,
	# unless frame_skip says otherwise. On RK3326 with libmali Vulkan
	# the lower skip costs game speed, so keep the fixed skip of 2.
	if { [ "$RK3326" != 1 ] || [ -d /sys/module/panfrost ]; } &&
		[ "${SKIPB}" = "1" ] && [ -z "${FSKIP_USER}" ] && [ "${ASKIP}" = "0" ] &&
		grep -q '^GraphicsBackend = 3' "${INI}"; then
		FSKIP=1
		ini_set FrameSkip 1
	fi

  #Internal Resolution
	case "${IRES}" in
		[1-4]) ini_set InternalResolution "${IRES}" ;;
	esac

  #Upscaler: the game drawn at the PSP's own 480x272 and brought to the
  #screen by AMD FSR 1 (PPSSPP's FSR-EASU upscale and FSR-RCAS sharpen
  #post shaders) in place of a bilinear stretch. psp.upscaler=fsr, easu
  #(the upscale alone) or off, per game or platform, rewrites PPSSPP's
  #post shader chain; other shaders in it stay, after FSR. Unset, the
  #chain is the player's. Off by default everywhere: on the RG43V PRO
  #(Mali-G52, 1024x768) FSR keeps the GPU 96% busy and Tekken 6 drops
  #from 55 to 40-43 fps (EASU alone 45-54); the Mali-G31 is weaker still.
  #PPSSPP runs no post shader while it skips buffer effects (God of War).
	UPSCALER=$(get_setting upscaler "${PLATFORM}" "${GAME}")
	case "${UPSCALER}" in
		fsr|easu|off)
			# The chain without FSR, then FSR first: the upscaler must
			# be the first shader.
			CHAIN=$(sed -n '/^\[PostShaderList\]/,/^\[/{s/^PostShader[0-9][0-9]* = //p}' "${INI}" |
				grep -v '^FSR-\(EASU\|RCAS\)$')
			case "${UPSCALER}" in
				fsr) CHAIN=$(printf 'FSR-EASU\nFSR-RCAS\n%s' "${CHAIN}") ;;
				easu) CHAIN=$(printf 'FSR-EASU\n%s' "${CHAIN}") ;;
			esac
			grep -q '^\[PostShaderList\]' "${INI}" || echo '[PostShaderList]' >>"${INI}"
			awk -v chain="$(echo ${CHAIN})" '
				/^\[/ { list = ($0 == "[PostShaderList]") }
				list && /^PostShader[0-9]+ = / { next }
				{ print }
				$0 == "[PostShaderList]" {
					n = split(chain, s, " ")
					for (i = 1; i <= n; i++) print "PostShader" i " = " s[i]
				}' "${INI}" >"${INI}.new" && mv "${INI}.new" "${INI}"
			;;
	esac

  #Show FPS
	case "${FPS}" in
		1) ini_set iShowStatusFlags 2 ;;
		0) ini_set iShowStatusFlags 0 ;;
	esac

  #Skip Buffer Effects
	case "${SKIPB}" in
		1) ini_set SkipBufferEffects True ;;
		0) ini_set SkipBufferEffects False ;;
	esac

  #VSYNC: PPSSPP's key is VerticalSync (VSyncInterval is not read, the
  #setting did nothing). Configs from older packages only have
  #VSyncInterval: add the key.
	if [ "${VSYNC}" = "1" ] || [ "${VSYNC}" = "0" ]; then
		[ "${VSYNC}" = "1" ] && VSYNC_VALUE=True || VSYNC_VALUE=False
		if grep -q '^VerticalSync =' "${INI}"; then
			ini_set VerticalSync "${VSYNC_VALUE}"
		else
			sed -i "/^\[Graphics\]/a VerticalSync = ${VSYNC_VALUE}" "${INI}"
		fi
	fi

  #Clock Speed (0 is PPSSPP's default, the PSP's own)
	case "${CLOCK_SPEED}" in
		0|222|333) ini_set CPUSpeed "${CLOCK_SPEED}" ;;
	esac

#Select+Start quits, as in RetroArch and mupen64plus. PPSSPP has no such
#default: without an "Exit App" mapping the pair did nothing. Built from the
#pad's own Select and Start (first gamepad entry, device 10 or above), so it
#follows each device's controls.ini; a mapping the user set is kept.
#Same mapping as dArkOSRE-R36 (southoz/dArkOSRE-R36@a17bddecc6,
#files/ROOTFS/opt/ppsspp/backupforromsfolder/ppsspp/PSP/SYSTEM/controls.ini).
CONTROLS_INI="${CONF_DIR}/PSP/SYSTEM/controls.ini"
pad_key() {
  sed -n "s/^${1} = //p" "${CONTROLS_INI}" | tr ',' '\n' | grep -m1 -E '^1[0-9]-[0-9]+$'
}
if [ -f "${CONTROLS_INI}" ] && ! grep -q '^Exit App = ' "${CONTROLS_INI}"; then
  EXIT_SELECT=$(pad_key Select)
  EXIT_START=$(pad_key Start)
  if [ -n "${EXIT_SELECT}" ] && [ -n "${EXIT_START}" ]; then
    sed -i "/\[ControlMapping\]/a Exit App = ${EXIT_SELECT}:${EXIT_START}" "${CONTROLS_INI}"
  fi
fi

#Select+R2 held is fast-forward (the package's controls.ini). A controls.ini
#already in /storage gets it once: migrate-ff.py changes only the stock Tab
#value or adds the line to the known R36S/OGS/RGB20S profiles, and keeps the
#user's own mapping; .archr-ff-v1 marks the folder as done.
ff_model="${SOURCE_DIR}/PSP/SYSTEM/controls.ini"
ff_dir="${CONF_DIR}/PSP/SYSTEM"
if [ -f "${ff_dir}/controls.ini" ] && [ ! -e "${ff_dir}/.archr-ff-v1" ] &&
   grep -Fxq 'Fast-forward = 1-61,10-196:10-4010' "${ff_model}" 2>/dev/null; then
  python3 /usr/libexec/ppsspp/migrate-ff.py "${ff_dir}/controls.ini" || echo 'fast-forward migration failed' >&2
fi

#Retroachievements
/usr/bin/cheevos_ppsspp.sh

# Debugging info:
  echo "GAME set to: ${GAME}"
  echo "PLATFORM set to: ${PLATFORM}"
  echo "CONF DIR: ${CONF_DIR}/${PPSSPP_INI}"
  echo "CPU CORES set to: ${EMUPERF}"
  echo "AUTO FRAME SKIP set to: ${ASKIP}"
  echo "GRAPHICS RENDERER set to: ${GRENDERER}"
  echo "INTERNAL RESOLUTION set to: ${IRES}"
  echo "FPS set to: ${FPS}"
  echo "SKIP BUFFER EFFECTS set to: ${SKIPB}"
  echo "VSYNC set to: ${VSYNC}"
  echo "Launching /usr/bin/ppsspp ${ARG}"

# Panfrost optimization: forcepack reduces draw call overhead on Mali-G31
export PAN_MESA_DEBUG=forcepack
export MESA_NO_ERROR=1
# Mesa GL command thread: PPSSPP issues many small GL calls per frame
# (sprite/draw bursts) and the standalone build keeps render and CPU on
# separate threads internally. Letting Mesa marshal GL on its own
# thread cuts per-call dispatch latency on Cortex-A35. See
# docs/mesa-glthread-matrix.md.
export MESA_GLTHREAD=true
# PanVK: an indexed draw finds its index range on the CPU and is drawn
# directly, not as an indirect draw with a min/max search job on the GPU
# (mesa patch 001-panvk-cpu-index-minmax; from Zenith, a ROCKNIX fork).
# God of War on Vulkan ran 27-40% of full speed without, 40-58% with.
export PANVK_CPU_INDEX_MINMAX=1

#NPU upscale (npu-upscale, the RK3562's NPU; dArkOS's NPU UPSCALE): the
#PSP frame drawn at 1x, nearest, integer scale (960x544) and enlarged on the
#NPU. Setting npu_upscale (off, auto, x2, x3), per game or platform. auto
#upscales only a game PPSSPP already draws at 1x into a buffer: skipping
#buffer effects (God of War) draws straight at the screen's size and keeps
#its own path. x2 or x3 force the 1x buffered render for the run. Nothing
#happens where "npu-upscale supported" fails (every other device).
NPU_SPEC=""
if command -v npu-upscale >/dev/null 2>&1 && npu-upscale supported; then
	npu-upscale ppsspp-ini restore "${INI}"
	NPU=$(get_setting npu_upscale "${PLATFORM}" "${GAME}")
	NPU=${NPU:-auto}
	NPU_SPEC=$(npu-upscale spec psp "${NPU}")
	if [ -n "${NPU_SPEC}" ]; then
		if [ "${NPU}" = auto ]; then
			if npu-upscale ppsspp-auto "${INI}"; then
				npu-upscale ppsspp-ini set "${INI}"
			else
				NPU_SPEC=""
			fi
		else
			npu-upscale ppsspp-ini set "${INI}" force
		fi
	fi
	echo "NPU UPSCALE set to: ${NPU} (${NPU_SPEC:-off})"
fi

if [ -n "${NPU_SPEC}" ]; then
	#The NPU enlarges to the full screen: no half output resolution
	#(archr-output-scale, set by runemu.sh) under it.
	archr-output-scale restore 2>/dev/null
	${EMUPERF} npu-upscale exec "${NPU_SPEC}" -- ppsspp --pause-menu-exit "${ARG}"
	npu-upscale ppsspp-ini restore "${INI}"
	npu-upscale down
else
	${EMUPERF} ppsspp --pause-menu-exit "${ARG}"
fi
