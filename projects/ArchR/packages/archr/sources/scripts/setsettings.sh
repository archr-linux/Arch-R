#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2023 JELOS (https://github.com/JustEnoughLinuxOS)

# The overrides exist for the host test (tests/setsettings_test.sh).
# shellcheck source=/dev/null
. "${SETSETTINGS_PROFILE:-/etc/profile}"

###
### System configuration variables
###

RETROARCH_PATH="${SETSETTINGS_RETROARCH:-/storage/.config/retroarch}"
RETROARCH_CONFIG="${RETROARCH_PATH}/retroarch.cfg"

ROMS_DIR="${SETSETTINGS_ROMS:-/storage/roms}"
REMAPS_DIR="${SETSETTINGS_REMAPS:-/storage/remappings}"
RUN_REMAPS_DIR="${SETSETTINGS_RUN_REMAPS:-/tmp/.archr-remaps}"
SNAPSHOTS="${ROMS_DIR}/savestates"
BEZEL_DIR="${ROMS_DIR}/bezels"

TMP_CONFIG="${SETSETTINGS_APPEND:-/tmp/.retroarch.cfg}"
LOG_DIR="/var/log"
LOG_FILE="exec.log"
LOCK_FILE="/tmp/.retroarch.lock"

###
### Variables parsed from the command line
###

PLATFORM=${1,,}
ROM="${2##*/}"
CORE=${3,,}


#Autosave
AUTOSAVE="$@"
AUTOSAVE="${AUTOSAVE#*-autosave=*}"
AUTOSAVE="${AUTOSAVE% --*}"

#Snapshot
SNAPSHOT="$@"
SNAPSHOT="${SNAPSHOT#*--snapshot=*}"

#Controllers
CONTROLLERS="$@"
CONTROLLERS="${CONTROLLERS#*--controllers=*}"

###
### Arrays containing various supported/non-supported attributes.
###

declare -a HAS_CHEEVOS=(    arcade
                            arduboy
                            atari2600
                            atari7800
                            atarilynx
                            cdi
                            colecovision
                            cps1
                            cps2
                            cps3
                            dreamcast
                            famicom
                            fbn
                            fds
                            gamegear
                            gb
                            gbh
                            gba
                            gbah
                            gbav
                            gbc
                            gbch
                            gbh
                            genesis
                            genh
                            ggh
                            intellivision
                            mastersystem
                            megacd
                            megadrive
                            megadrive-japan
                            msx
                            msx2
                            n64
                            nds
                            neogeo
                            neogeocd
                            nes
                            nesh
                            ngp
                            ngpc
                            odyssey2
                            3do
                            pcengine
                            pcenginecd
                            pcfx
                            pokemini
                            psp
                            psx
                            ps2
                            saturn
                            sega32x
                            segacd
                            sfc
                            sg-1000
                            snes
                            snesh
                            snesmsu1
                            supergrafx
                            supervision
                            tg16
                            tg16cd
                            vectrex
                            virtualboy
                            wonderswan
                            wonderswancolor
)

declare -a NO_REWIND=(  atomiswave
                        dreamcast
                        mame
                        n64
                        naomi
                        neogeocd
                        odyssey2
                        psp
                        pspminis
                        saturn
                        sega32x
                        zxspectrum
)

declare -a NO_RUNAHEAD=(    atomiswave
                            dreamcast
                            n64
                            naomi
                            neogeocd
                            psp
                            saturn
                            sega32x
)

declare -a NO_ANALOG=(  dreamcast
                        gc
                        n64
                        nds
                        ps2
                        psp
                        pspminis
                        psx
                        wii
                        wonderswan
                        wonderswancolor
)

# The cores runemu.sh runs in the 32-bit RetroArch (retroarch32): the
# same test, so filters and the video driver follow the binary that runs.
function ra32_core() {
    [[ "${CORE}" =~ pcsx_rearmed32 ]] || [[ "${CORE}" =~ gpsp ]] || [[ "${CORE}" =~ desmume ]]
}

declare -a CORE_RATIOS=(    4/3
                            16/9
                            16/10
                            16/15
                            21/9
                            1/1
                            2/1
                            3/2
                            3/4
                            4/1
                            9/16
                            5/4
                            6/5
                            7/9
                            8/3
                            8/7
                            19/12
                            19/14
                            30/17
                            32/9
                            config
                            squarepixel
                            core
                            custom
                            full
)

declare -a LANG_CODES=( ["false"]="0"
                        ["En"]="1"
                        ["Fr"]="3"
                        ["Pt"]="49"
                        ["De"]="5"
                        ["El"]="30"
                        ["Es"]="2"
                        ["Cs"]="8"
                        ["Da"]="9"
                        ["Hr"]="11"
                        ["Hu"]="35"
                        ["It"]="4"
                        ["Ja"]="6"
                        ["Ko"]="12"
                        ["Nl"]="7"
                        ["Nn"]="46"
                        ["Po"]="48"
                        ["Ro"]="50"
                        ["Ru"]="51"
                        ["Sv"]="10"
                        ["Tr"]="59"
                        ["Zh"]="13"
)

###
### Fetch common settings
###

LOGGING=$(get_setting system.loglevel)
if [ -z "${LOGGING}" ]
then
  LOGGING="none"
fi

###
### Set up
###

### Create log directory if it doesn't exist
if [ ! -d "${LOG_DIR}" ]
then
    mkdir -p ${LOG_DIR}
fi

if [ -e "${LOCK_FILE}" ]
then
  rm -f "${LOCK_FILE}"
fi

### Clean up temp files
for FILE in "${TMP_CONFIG}" "${TMP_CONFIG}".sed*
do
  if [ -f "${FILE}" ]
  then
    rm -f "${FILE}"
  fi
done
# RetroArch gets an append config even when nothing is set.
(umask 077; : >"${TMP_CONFIG}")

###
### Core functions
###

function log() {
    if [ ${LOGGING} = "verbose" ]
    then
        echo "$(printf '%(%c)T\n' -1): setsettings: $*" >> ${LOG_DIR}/${LOG_FILE} 2>&1
    fi
}

function cleanup() {
    log "Work complete"
    sync
    exit
}

# Passwords and tokens never reach the log.
function shown() {
    case "${1}" in
        *password*|*token*) echo "(hidden)" ;;
        *) echo "${2}" ;;
    esac
}

function game_setting() {
    if [ -n "${1}" ]
    then
        SETTING=$(get_setting "${1}" "${PLATFORM}" "${ROM}")
        log "Fetch \"${1}\" \"${PLATFORM}\" \"${ROM}\"] ($(shown "${1}" "${SETTING}"))"
        echo ${SETTING}
    fi
}

# A key to remove from retroarch.cfg: the whole key, never every key that
# starts with it. One file per call, since the functions below run in
# parallel; flush_settings applies them all with one sed.
function clear_setting() {
    log "Remove setting [${1}]"
    echo "/^${1}[[:space:]]*=/d" >"$(mktemp "${TMP_CONFIG}.sed.XXXXXX")"
}

function flush_settings() {
    local scripts=("${TMP_CONFIG}".sed.*)
    [ -e "${scripts[0]}" ] || return 0
    cat "${scripts[@]}" >"${TMP_CONFIG}.sed"
    rm -f "${scripts[@]}"
    sed -i -f "${TMP_CONFIG}.sed" "${RETROARCH_CONFIG}" >/dev/null 2>&1 ||:
    rm -f "${TMP_CONFIG}.sed"
}

# add_setting SYSTEM_KEY RETROARCH_KEY [VALUE]: the system.cfg value of
# SYSTEM_KEY ("none" for no key), else VALUE, goes to the append config.
# Without either nothing is written, so RetroArch keeps what the user saved
# (retroarch.cfg, core and game overrides). retroarch.cfg is never touched.
function add_setting() {
    local RETROARCH_KEY="${2}"
    local RETROARCH_VALUE=""
    if [ ! "${1}" = "none" ]
    then
        RETROARCH_VALUE="$(game_setting "${1}")"
    fi
    RETROARCH_VALUE="${RETROARCH_VALUE:-${3}}"
    if [ -z "${RETROARCH_VALUE}" ]
    then
        log "Left to RetroArch: ${RETROARCH_KEY}"
        return
    fi
    echo "${RETROARCH_KEY} = \"${RETROARCH_VALUE}\"" >>"${TMP_CONFIG}"
    log "Added setting: ${RETROARCH_KEY} = \"$(shown "${RETROARCH_KEY}" "${RETROARCH_VALUE}")\""
}

# An empty value on purpose (no filter, no overlay, a stale credential),
# also removed from retroarch.cfg.
function blank_setting() {
    clear_setting "${1}"
    echo "${1} = \"\"" >>"${TMP_CONFIG}"
    log "Blanked setting: ${1}"
}

function match() {
    local seek="${1}"
    shift
    local myarray=(${@})
    if [[ "${myarray[*]}" =~ ${seek} ]]
    then
        local MATCH="1"
    else
        local MATCH="0"
    fi
    log "Match: [${seek}] [${MATCH}] (${myarray[*]})"
    echo ${MATCH}
}

###
### Game data functions
###

### Configure retroarch paths
function set_retroarch_paths() {
  for RPATH in assets_directory cache_directory            \
               cheat_database_path content_database_path   \
               content_database_path joypad_autoconfig_dir \
               libretro_directory libretro_info_path       \
               overlay_directory video_shader_dir
  do
    clear_setting "${RPATH}"
  done
  flush_settings
  cat <<EOF >>${RETROARCH_CONFIG}
assets_directory = "/tmp/assets"
cache_directory = "/tmp/cache"
cheat_database_path = "/tmp/database/cht"
content_database_path = "/tmp/database/rdb"
joypad_autoconfig_dir = "/tmp/joypads"
libretro_directory = "/tmp/cores"
libretro_info_path = "/tmp/cores"
overlay_directory = "/tmp/overlays"
video_shader_dir = "/tmp/shaders"
EOF
}

function set_ra_menudriver() {
    add_setting "retroarch.menu_driver" "menu_driver"
    local MENU_DRIVER=$(game_setting retroarch.menu_driver)
    case ${MENU_DRIVER} in
        rgui)
            add_setting "none" "menu_linear_filter" "true"
        ;;
    esac
}

# graphics_backend (per system or game: "opengl" or "vulkan") picks the
# RetroArch video driver. Vulkan exists only while panfrost drives the GPU;
# asked for on libmali it is ignored, so the game opens in GL instead of on
# a black screen. The 32-bit RetroArch is built without Vulkan: its cores
# stay on gl too. Nothing set: RetroArch keeps its own video_driver.
# RetroArch d270a68e5d moved audio to a threaded pipeline by default: with
# it on, the OSD lost 37-40 frames on the RG43V PRO against 4 before; the
# measured and approved update runs with it off.
function set_ra_audio_pipeline() {
    add_setting "none" "audio_threaded_pipeline" "false"
}

# Azahar is Vulkan-only. runemu checks the GPU before starting a session.
# Ignore old system, ROM and global GL overrides without changing them.
function set_ra_videodriver() {
    if [ "${CORE}" = azahar ]; then
        add_setting "none" "video_driver" "vulkan"
        return
    fi
    # Archer Ultra 64 draws with Vulkan alone (runemu.sh opens the game in
    # the standalone where there is none). A battery save reaches the card
    # while the game runs, so a crash or a flat battery does not take it.
    if [ "${CORE}" = archer_ultra64 ]; then
        add_setting "none" "video_driver" "vulkan"
        add_setting "none" "autosave_interval" "10"
        return
    fi
    case "$(game_setting graphics_backend)" in
        vulkan)
            if ra32_core; then
                log "graphics_backend vulkan: ${CORE} runs in the 32-bit RetroArch, which has no Vulkan; staying on gl"
                add_setting "none" "video_driver" "gl"
            elif [ -d /sys/module/panfrost ]; then
                add_setting "none" "video_driver" "vulkan"
            else
                log "graphics_backend vulkan needs the panfrost driver; staying on gl"
                add_setting "none" "video_driver" "gl"
            fi
        ;;
        opengl)
            add_setting "none" "video_driver" "gl"
        ;;
        *)
            # Nothing set: a 32-bit core stays on gl all the same. RetroArch
            # saves the appended video_driver on exit, so after a Vulkan game
            # (Azahar, Archer Ultra 64, a vulkan backend) retroarch.cfg reads
            # vulkan, which the 32-bit RetroArch cannot open (the game quit
            # at once).
            ra32_core && add_setting "none" "video_driver" "gl"
        ;;
    esac
}

function set_fps() {
    add_setting "showFPS" "fps_show"
}

function set_cheevos() {
    local USE_CHEEVOS=$(game_setting "retroachievements")
    local CHECK_CHEEVOS="$(match "${PLATFORM}" "${HAS_CHEEVOS[@]}")"
    if [ "${USE_CHEEVOS}" = 1 ] && \
       [ "${CHECK_CHEEVOS}" = 1 ]
    then
        local CHEEVOS_TOKEN username session msg offline=0
        CHEEVOS_TOKEN=$(game_setting "retroachievements.token")
        username=$(game_setting "retroachievements.username")
        # The session helper reads the credential itself. Never pass it in
        # argv, nor to a possibly occupied local port.
        if [[ $(game_setting retroachievements.offline) == 1 &&
              $(get_setting global.retroachievements.offline) == 1 &&
              $(game_setting retroachievements.hardcore) == 0 &&
              $(get_setting global.retroachievements.hardcore) == 0 ]]; then
            if [[ -n $CHEEVOS_TOKEN && $CHEEVOS_TOKEN == "$(get_setting global.retroachievements.token)" ]] &&
               session=$(archr-ra-offline prepare "$username") &&
               [[ $session =~ ^[0-9a-f]{32}$ ]]; then
                offline=1
                CHEEVOS_TOKEN=$session
                if [[ $(get_setting game.wifi) == off && $(get_setting wifi.enabled) == 1 ]]; then
                    case "$(get_setting system.language)" in
                        pt*) msg="Mantenha o Wi-Fi ligado na primeira partida" ;;
                        es*) msg="Mantén el Wi-Fi activo la primera vez" ;;
                        de*) msg="Beim ersten Spiel Wi-Fi eingeschaltet lassen" ;;
                        ru*) msg="При первом запуске оставьте Wi-Fi включённым" ;;
                        zh*) msg="首次游玩请保持 Wi-Fi 开启" ;;
                        *) msg="Keep Wi-Fi on the first time you play" ;;
                    esac
                    archr-toast info network RetroAchievements "$msg" >/dev/null 2>&1 || :
                fi
            else
                add_setting none cheevos_enable false
                case "$(get_setting system.language)" in
                    pt*) msg="Conquistas offline indisponíveis" ;;
                    es*) msg="Logros sin conexión no disponibles" ;;
                    de*) msg="Offline-Erfolge nicht verfügbar" ;;
                    ru*) msg="Офлайн-достижения недоступны" ;;
                    zh*) msg="离线成就不可用" ;;
                    *) msg="Offline achievements unavailable" ;;
                esac
                archr-toast error errors RetroAchievements "$msg" >/dev/null 2>&1 || :
                return
            fi
        fi
        add_setting none cheevos_enable true
        add_setting none cheevos_username "$username"
        if [ -n "${CHEEVOS_TOKEN}" ]
        then
            add_setting "none" "cheevos_token" "${CHEEVOS_TOKEN}"
            blank_setting "cheevos_password"
        else
            add_setting "retroachievements.password" "cheevos_password"
            blank_setting "cheevos_token"
        fi
        add_setting "none" "cheevos_cmd" "/usr/share/libretro/call_achievements_hooks.sh"
        if [ "$offline" = 1 ]; then
            add_setting none cheevos_custom_host http://127.0.0.1:47861
            add_setting none cheevos_hardcore_mode_enable false
            add_setting none cheevos_leaderboards_enable disabled
            add_setting none cheevos_test_unofficial false
            add_setting none cheevos_start_active false
        else
            add_setting none cheevos_custom_host https://retroachievements.org
            add_setting "retroachievements.hardcore" "cheevos_hardcore_mode_enable"
            add_setting "retroachievements.leaderboards" "cheevos_leaderboards_enable"
            add_setting "retroachievements.testunofficial" "cheevos_test_unofficial"
            add_setting "retroachievements.encore" "cheevos_start_active"
            add_setting "retroachievements.hardcore" "cheevos_hardcore_mode_enable" "false"
        fi
        add_setting "retroachievements.verbose" "cheevos_verbose_enable"
        add_setting "retroachievements.screenshot" "cheevos_auto_screenshot"
        add_setting "retroachievements.richpresence" "cheevos_richpresence_enable"
        add_setting "retroachievements.challengeindicators" "cheevos_challenge_indicators"
        add_setting "retroachievements.badges" "cheevos_badges_enable"
        local CHEEVOS_SOUND_ENABLE=$(game_setting "retroachievements.sound")
        if [ -n "${CHEEVOS_SOUND_ENABLE}" ] && [ "${CHEEVOS_SOUND_ENABLE}" != "none" ]; then
            add_setting "none" "cheevos_unlock_sound_enable" "true"
            add_setting "retroachievements.sound" "cheevos_unlock_sound"
        else
            add_setting "none" "cheevos_unlock_sound_enable" "false"
        fi
    else
        add_setting "none" "cheevos_enable" "false"
    fi
}

# runemu.sh exports NETPLAY_SESSION_* for a session started with explicit
# flags (--connect IP, --port N, --nick NAME, --spectate, --mitm-session ID;
# the relay session only goes on the RetroArch command line). Session values
# win; the saved global.netplay.* keys are the fallback for callers that
# pass no address. A session mode enables netplay for this run even when
# the saved netplay switch is off.
function set_netplay() {
    USE_NETPLAY=$(game_setting "netplay")
    if [ "${USE_NETPLAY}" = 1 ] || [ -n "${NETPLAY_SESSION_MODE}" ]
    then
        add_setting "none" "savestate_auto_load" "false"
        add_setting "none" "savestate_auto_save" "false"
        if [ -n "${NETPLAY_SESSION_NICK}" ]
        then
            add_setting "none" "netplay_nickname" "${NETPLAY_SESSION_NICK}"
        else
            add_setting "global.netplay.nickname" "netplay_nickname"
        fi
        add_setting "global.netplay.password" "netplay_password"
        add_setting "netplay_public_announce" "netplay_public_announce"
        local NETPLAY_MODE=$(game_setting "netplay.mode")
        local NETPLAY_PORT="${NETPLAY_SESSION_PORT:-$(game_setting "global.netplay.port")}"
        case ${NETPLAY_MODE} in
            host)
                add_setting "none" "netplay_mode" "false"
                add_setting "none" "netplay_client_swap_input" "false"
                # "none": add_setting ignores an explicit value when given a key.
                add_setting "none" "netplay_ip_port" "${NETPLAY_PORT}"
                case ${CORE} in
                    gambatte)
                        log "Configuring gameboy link server."
                        if [ ! -d "${RETROARCH_PATH}/config/Gambatte" ]
                        then
                            mkdir -p "${RETROARCH_PATH}/config/Gambatte"
                        fi
                        local GAMBATTE_CONF="${RETROARCH_PATH}/config/Gambatte/Gambatte.opt"
                        ### Rework this to use add_setting and be configurable in ES.
                        sed -i '/gambatte_gb_link_mode/d; \
                                /gambatte_gb_link_network_port/d' ${GAMBATTE_CONF}
                        cat <<EOF >>${GAMBATTE_CONF}
gambatte_gb_link_mode = "Network Server"
gambatte_gb_link_network_port = "$(( ${NETPLAY_PORT} + 1 ))"
EOF
                    ;;
                    tgbdual)
                        log "Configuring tgbdual for network play"
                        if [ ! -d "${RETROARCH_PATH}/config/TGB Dual" ]
                        then
                            mkdir -p "${RETROARCH_PATH}/config/TGB Dual"
                        fi
                        local TGBDUAL_CONF="${RETROARCH_PATH}/config/TGB Dual/TGB Dual.opt"
                        sed -i '/tgbdual_gblink_enable/d; \
                                /tgbdual_single_screen_mp/d; \
                                /tgbdual_switch_screens/d; \
                                /tgbdual_audio_output/d' "${TGBDUAL_CONF}"
                        cat <<EOF >>"${TGBDUAL_CONF}"
tgbdual_gblink_enable = "enabled"
tgbdual_single_screen_mp = "player 1 only"
tgbdual_switch_screens = "normal"
tgbdual_audio_output = "Game Boy #1"
EOF
                        echo -n " --host"
                    ;;
                    genesis_plus_gx)
                        log "Configure genesis_plus_gx 4 way play."
                        # Genesis Plus GX: SUBCLASS(JOYPAD, 3) 3-button 4-Way Play
                        run_remap_devices "Genesis Plus GX" 2=1025
                        echo -n " --host"
                    ;;

                    snes9x)
                        log "Configure snes9x multitap."
                        # Snes9x: RETRO_DEVICE_JOYPAD_MULTITAP
                        run_remap_devices "Snes9x" 2=257
                        echo -n " --host"
                    ;;
                    *)
                        echo -n " --host"
                    ;;
                esac
            ;;
            client)
                local NETPLAY_HOST_IP="${NETPLAY_SESSION_HOST:-$(get_setting global.netplay.host)}"
                add_setting "none" "netplay_ip_port" "${NETPLAY_PORT}"
                if [ "${NETPLAY_SESSION_SPECTATE}" = 1 ]
                then
                    add_setting "none" "netplay_start_as_spectator" "true"
                else
                    add_setting "none" "netplay_start_as_spectator" "false"
                fi
                if [ ! -z "${NETPLAY_HOST_IP}" ]
                then
                    add_setting "none" "netplay_ip_address" "${NETPLAY_HOST_IP}"
                    case ${CORE} in
                        gambatte)
                            log "Configuring gameboy link client."
                            if [ ! -d "${RETROARCH_PATH}/config/Gambatte" ]
                            then
                                mkdir -p "${RETROARCH_PATH}/config/Gambatte"
                            fi
                            add_setting "none" "netplay_mode" "false"
                            add_setting "none" "netplay_client_swap_input" "false"
                            local GAMBATTE_CONF="${RETROARCH_PATH}/config/Gambatte/Gambatte.opt"
                            sed -i '/gambatte_gb_link_mode/d; \
                                    /gambatte_gb_link_network_port/d' ${GAMBATTE_CONF}
                            cat <<EOF >>${GAMBATTE_CONF}
gambatte_gb_link_mode = "Network Client"
gambatte_gb_link_network_port = "$(( ${NETPLAY_PORT} + 1 ))"
EOF

                            sed -i '/gambatte_gb_link_network_server_ip_/d'  ${GAMBATTE_CONF}

                            local IPARRAY=(${NETPLAY_HOST_IP//./ })
                            for ELEM in ${IPARRAY[*]}
                            do
                                ADDR="${ADDR}$(printf "%03d" "${ELEM}")"
                            done

                            local COUNT=1
                            for (( i=0; i<${#ADDR}; i++ ));
                            do
                                cat <<EOF >>${GAMBATTE_CONF}
gambatte_gb_link_network_server_ip_${COUNT} = "${ADDR:$i:1}"
EOF
                                COUNT=$(( ${COUNT} + 1 ))
                            done
                        ;;
                        tgbdual)
                            log "Configuring tgbdual for network play"
                            if [ ! -d "${RETROARCH_PATH}/config/TGB Dual" ]
                            then
                                mkdir -p "${RETROARCH_PATH}/config/TGB Dual"
                            fi
                            local TGBDUAL_CONF="${RETROARCH_PATH}/config/TGB Dual/TGB Dual.opt"
                            local PLAYER=$(get_setting wifi.adhoc.id)
                            if [ -z "${PLAYER}" ]
                            then
                                PLAYER=2
                            fi
                            sed -i '/tgbdual_gblink_enable/d; \
                                    /tgbdual_single_screen_mp/d; \
                                    /tgbdual_switch_screens/d; \
                                    /tgbdual_audio_output/d' "${TGBDUAL_CONF}"
                            cat <<EOF >"${TGBDUAL_CONF}"
tgbdual_gblink_enable = "enabled"
tgbdual_single_screen_mp = "player ${PLAYER} only"
tgbdual_switch_screens = "normal"
tgbdual_audio_output = "Game Boy #${PLAYER}"
EOF
                            add_setting "none" "netplay_mode" "true"
                            add_setting "none" "netplay_client_swap_input" "true"
                            echo -n " --connect ${NETPLAY_HOST_IP}${NETPLAY_PORT:+ --port ${NETPLAY_PORT}}${NETPLAY_SESSION_MITM:+ --mitm-session=${NETPLAY_SESSION_MITM}}"
                        ;;
                        *)
                            add_setting "none" "netplay_mode" "true"
                            add_setting "none" "netplay_client_swap_input" "true"
                            echo -n " --connect ${NETPLAY_HOST_IP}${NETPLAY_PORT:+ --port ${NETPLAY_PORT}}${NETPLAY_SESSION_MITM:+ --mitm-session=${NETPLAY_SESSION_MITM}}"
                        ;;
                    esac
                fi
            ;;
        esac
        local NETPLAY_RELAY=$(game_setting global.netplay.relay)
        if [ -n "${NETPLAY_RELAY}" ]
        then
          case ${NETPLAY_RELAY} in
              none|false|0)
                  add_setting "none" "netplay_use_mitm_server" "false"
              ;;
              custom)
                  add_setting "none" "netplay_use_mitm_server" "true"
                  add_setting "none" "netplay_mitm_server" "${NETPLAY_RELAY}"
                  add_setting "global.netplay.customserver" "netplay_custom_mitm_server"
              ;;
              *)
                  add_setting "none" "netplay_use_mitm_server" "true"
                  add_setting "none" "netplay_mitm_server" "${NETPLAY_RELAY}"
              ;;
          esac
        else
            add_setting "none" "netplay_use_mitm_server" "false"
        fi
    else
        add_setting "none" "netplay" "false"
    fi
}

function set_translation() {
    local USE_AI_SERVICE="$(game_setting ai_service_enabled)"
    case ${USE_AI_SERVICE} in
        "")
        ;;
        0|false|none)
            add_setting "none" "ai_service_enable" "false"
        ;;
        *)
            add_setting "none" "ai_service_enable" "true"
            local AI_LANG="$(game_setting ai_target_lang)"
            local AI_URL="$(game_setting ai_service_url)"
            case ${AI_URL} in
              0|false|none)
                add_setting "none" "ai_service_url" "http://ztranslate.net/service?api_key=BATOCERA&mode=Fast&output=png&target_lang=${AI_LANG}"
              ;;
              *)
                add_setting "none" "ai_service_url" "${AI_URL}&mode=Fast&output=png&target_lang=${AI_LANG}"
              ;;
            esac
        ;;
    esac
}

function set_aspectratio() {
    local ASPECT_RATIO="$(game_setting ratio)"
    case ${ASPECT_RATIO} in
      0|false|none)
        add_setting "none" "aspect_ratio_index" "22"
      ;;
      *)
        for AR in ${!CORE_RATIOS[@]}
        do
            if [ "${CORE_RATIOS[${AR}]}" = "${ASPECT_RATIO}" ]
            then
                add_setting "none" "aspect_ratio_index" "${AR}"
                break
            fi
        done
      ;;
    esac
#    add_setting "positionx" "custom_viewport_x"
#    add_setting "positiony" "custom_viewport_y"
#    add_setting "width" "custom_viewport_width"
#    add_setting "height" "custom_viewport_height"
    add_setting "rotation" "video_rotation"
}

function set_filtering() {
    add_setting "smooth" "video_smooth"
}

function set_integerscale() {
    add_setting "integerscale" "video_scale_integer"
    add_setting "integerscaleoverscale" "video_scale_integer_overscale"
}

function set_rgascale() {
    add_setting "rgascale" "video_ctx_scaling"
}

function set_shader() {
    # Only a shader chosen in system.cfg is passed on: --set-shader would
    # beat the presets saved as core or game overrides.
    local SHADER="$(game_setting shaderset)"
    case ${SHADER} in
        "")
        ;;
        0|false|none)
            add_setting "none" "video_shader_enable" "false"
        ;;
        *)
            add_setting "none" "video_shader_enable" "true"
            add_setting "none" "video_shader" "${SHADER}"
            echo -n " --set-shader /tmp/shaders/${SHADER}"
        ;;
    esac
}

function set_filter() {
    local FILTER="$(game_setting videofilter)"
    case ${FILTER} in
        "")
        ;;
        0|false|none)
            blank_setting "video_filter"
        ;;
        *)
            local FILTER_PATH="/usr/share/retroarch/filters"
            add_setting "none" "video_ctx_scaling" "false"
            if ra32_core
            then
                BITS="32"
            else
                BITS="64"
            fi
                add_setting "none" "video_filter" "${FILTER_PATH}/${BITS}bit/video/${FILTER}"
                add_setting "none" "video_filter_dir" "${FILTER_PATH}/${BITS}bit/video/"
                add_setting "none" "audio_filter_dir" "${FILTER_PATH}/${BITS}bit/audio"
        ;;
    esac
}

function set_overlay() {
    local BEZEL="$(game_setting bezel)"
    case ${BEZEL} in
        ""|0|false|none)
        ;;
        *)
            write_bezel_config
            exit 0
        ;;
    esac

    local OVERLAY="$(game_setting overlayset)"
    case ${OVERLAY} in
        "")
        ;;
        0|false|none)
            add_setting "none" "input_overlay_enable" "false"
            blank_setting "input_overlay"
        ;;
        *)
            local OVERLAY_PATH="/storage/overlays"
            add_setting "none" "input_overlay_enable" "true"
            add_setting "none" "input_overlay" "${OVERLAY_PATH}/${OVERLAY}"
        ;;
    esac
}

function set_rewind() {
    if [ "$(match "${PLATFORM}" "${NO_REWIND[@]}")" = 1 ]
    then
        add_setting "none" "rewind_enable" "false"
        return
    fi
    case "$(game_setting rewind)" in
        "")
        ;;
        1)
            add_setting "none" "rewind_enable" "true"
        ;;
        *)
            add_setting "none" "rewind_enable" "false"
        ;;
    esac
}

function set_savestates() {
    local SAVESTATES="$(game_setting incrementalsavestates)"
    local MAXINCREMENTALSAVES="$(game_setting maxincrementalsaves)"
    case ${SAVESTATES} in
        "")
        ;;
        0|false|none)
            add_setting "none" "savestate_auto_index" "false"
        ;;
        *)
            add_setting "none" "savestate_auto_index" "true"
        ;;
    esac
    add_setting "none" "savestate_max_keep" "${MAXINCREMENTALSAVES}"
}

function set_autosave() {
    local SETAUTOSAVE=false

    # argument overrides user setting
    case ${AUTOSAVE} in
        0)
            SETAUTOSAVE=false
        ;;
        1)
            SETAUTOSAVE=true
        ;;
        *)
            local AUTOSAVE_SETTING="$(game_setting autosave)"
            case ${AUTOSAVE_SETTING} in
                [1-3])
                   SETAUTOSAVE=true
                ;;
            esac
        ;;
    esac
    
    add_setting "none" "savestate_directory" "${SNAPSHOTS}/${PLATFORM}"
    if [ ! -d "${SNAPSHOTS}/${PLATFORM}" ]
    then
        mkdir "${SNAPSHOTS}/${PLATFORM}"
    fi

    if [ ! -z "${SNAPSHOT}" ]
    then
        add_setting "none" "state_slot" "${SNAPSHOT}"
    fi

    add_setting "none" "savestate_auto_load" "${SETAUTOSAVE}"
    # "Save and exit" (archr-game-save-exit) closes RetroArch with SIGTERM:
    # with runemu.sh's ARCHR_SAVE_ON_EXIT the automatic state is written on
    # every exit, and loaded only as the autosave setting says. Netplay
    # turns states off (set_netplay).
    if [ "${ARCHR_SAVE_ON_EXIT}" = 1 ] && [ "$(game_setting netplay)" != 1 ] && [ -z "${NETPLAY_SESSION_MODE}" ]
    then
        SETAUTOSAVE=true
    fi
    add_setting "none" "savestate_auto_save" "${SETAUTOSAVE}"
}

function set_runahead() {
    local RUNAHEAD="$(game_setting runahead)"
    local HAS_RUNAHEAD="$(match ${PLATFORM} ${NO_RUNAHEAD[@]})"
    case ${HAS_RUNAHEAD} in
        1)
            add_setting "none" "run_ahead_enabled" "false"
            add_setting "none" "run_ahead_frames" "0"
        ;;
        *)
            if [ -z "${RUNAHEAD}" ]
            then
                log "Left to RetroArch: run_ahead_*"
            elif [ "${RUNAHEAD}" -gt 0 ] 2>/dev/null
            then
                add_setting "none" "run_ahead_enabled" "true"
                add_setting "none" "run_ahead_frames" "${RUNAHEAD}"
                add_setting "secondinstance" "run_ahead_secondary_instance"
            else
                add_setting "none" "run_ahead_enabled" "false"
                add_setting "none" "run_ahead_frames" "0"
            fi
        ;;
    esac
}

function set_frame_delay() {
    # AUTO FRAME DELAY menu (configName.video_frame_delay_auto): "" = AUTO
    # (leave retroarch.cfg default), "1" = ON, "0" = OFF. RetroArch expects a
    # bool, so map ON/OFF to true/false and leave AUTO untouched.
    case "$(game_setting video_frame_delay_auto)" in
        1) add_setting "none" "video_frame_delay_auto" "true" ;;
        0) add_setting "none" "video_frame_delay_auto" "false" ;;
    esac
}

# RetroArch's warnings and errors in the run output (exec.log), so an error
# report says why a game closed ("Failed to load content", the core's own
# error). Warnings and errors only, info lines too with system.loglevel
# verbose. exec.log is in /var/log, in RAM: nothing goes to the card.
function set_errorlog() {
    local level=2
    [ "${LOGGING}" = verbose ] && level=1
    add_setting "none" "log_verbosity" "true"
    add_setting "none" "log_to_file" "false"
    add_setting "none" "frontend_log_level" "${level}"
    add_setting "none" "libretro_log_level" "${level}"
    # No GameMode on the console: its "dlopen failed" warning would be the
    # first failure line of every game report.
    add_setting "none" "gamemode_enable" "false"
}

# A key set for this system or this game only (not the global one).
function own_setting() {
    KEY="${PLATFORM}[\"${ROM}\"].${1}=" SYS="${PLATFORM}.${1}=" awk '
        index($0, ENVIRON["KEY"]) == 1 && game == "" { game = substr($0, length(ENVIRON["KEY"]) + 1) }
        index($0, ENVIRON["SYS"]) == 1 && sys == "" { sys = substr($0, length(ENVIRON["SYS"]) + 1) }
        END { print (game != "" ? game : sys) }' "${J_CONF}"
}

function set_audiolatency() {
    # Azahar (3DS): andr36oid's 128 ms, fewer underruns, unless the 3ds
    # system or the game sets its own; the global latency is for the
    # lighter cores.
    if [ "${CORE}" = "azahar" ] && [ -z "$(own_setting audiolatency)" ]; then
        add_setting "none" "audio_latency" "128"
        return
    fi
    add_setting "audiolatency" "audio_latency"
}

function set_analogsupport() {
    local HAS_ANALOG="$(match ${PLATFORM} ${NO_ANALOG[@]})"
    case ${HAS_ANALOG} in
        1)
            add_setting "none" "input_player1_analog_dpad_mode" "0"
        ;;
        *)
            add_setting "analogue" "input_player1_analog_dpad_mode" "1"
        ;;
    esac
}

# RetroArch takes a port's device type (input_libretro_device_pN) only from
# a remap file (input_remapping_load_file), never from retroarch.cfg or the
# append config, so a device is set through the core remap,
# <remap dir>/<library_name>/<library_name>.rmp. A remap that already exists
# (the user's own, or one written before) is never touched, and the file is
# written whole or not at all: RetroArch would keep a partial one for good.
# core_remap_devices LIBRARY_NAME DIR PORT=ID...
function core_remap_devices() {
    local NAME="${1}" DIR="${2}" PAIR
    shift 2
    local RMP="${DIR}/${NAME}/${NAME}.rmp"
    [ -e "${RMP}" ] && return
    mkdir -p "${RMP%/*}" || return
    for PAIR in "$@"
    do
        echo "input_libretro_device_p${PAIR%=*} = \"${PAIR#*=}\""
    done >"${RMP}.tmp" && mv -f "${RMP}.tmp" "${RMP}"
    log "Device remap written: ${RMP} ($*)"
}

# A device needed for one run only (netplay): RetroArch reads the remaps
# from a copy of the user's folder in /tmp for this run, so the user's own
# remaps still apply and nothing stays behind for the next game.
function run_remap_devices() {
    rm -rf "${RUN_REMAPS_DIR}"
    mkdir -p "${RUN_REMAPS_DIR}"
    [ -d "${REMAPS_DIR}" ] && cp -a "${REMAPS_DIR}/." "${RUN_REMAPS_DIR}/"
    add_setting "none" "input_remapping_directory" "${RUN_REMAPS_DIR}"
    core_remap_devices "${1}" "${RUN_REMAPS_DIR}" "${@:2}"
}

# Devices a system always needs, by core (library_name and ids checked in
# the core sources):
# - psx: the cores start every port as a digital pad, which never reads the
#   sticks (Ape Escape stops at "DUALSHOCK not plugged"). A DualShock on
#   ports 1 to 5; the d-pad works as before and the game turns analog mode
#   on, or L1+R1+Select on PCSX ReARMed.
# A core remap applies to every game of that core: a device only one of
# the core's systems needs does not belong here (Atari800 runs both 800/XL
# and 5200, and switches to the 5200 joystick itself for the 5200).
function set_core_devices() {
    case "${PLATFORM}:${CORE}" in
        psx:pcsx_rearmed*) # PCSX-ReARMed: SUBCLASS(ANALOG, 1) dualshock
            core_remap_devices "PCSX-ReARMed" "${REMAPS_DIR}" 1=517 2=517 3=517 4=517 5=517 ;;
        psx:swanstation)   # SwanStation: SUBCLASS(ANALOG, 0) dualshock
            core_remap_devices "SwanStation" "${REMAPS_DIR}" 1=261 2=261 3=261 4=261 5=261 ;;
    esac
}

function set_tatemode() {
    log "Setup tate mode..."
    if [ "${CORE}" = "mame2003_plus" ]
    then
        local TATEMODE="$(game_setting tatemode)"
        local MAME2003DIR="${RETROARCH_PATH}/config/MAME 2003-Plus"
        local MAME2003REMAPDIR="/storage/remappings/MAME 2003-Plus"
        if [ ! -d "${MAME2003DIR}" ]
        then
            mkdir -p "${MAME2003DIR}"
        fi
        if [ ! -d "${MAME2003REMAPDIR}" ]
        then
            mkdir -p "${MAME2003REMAPDIR}"
        fi
        case ${TATEMODE} in
            1|true)
                cp "/usr/config/retroarch/TATE-MAME 2003-Plus.rmp" "${MAME2003REMAPDIR}/MAME 2003-Plus.rmp"
                if [ "$(grep mame2003-plus_tate_mode "${MAME2003DIR}/MAME 2003-Plus.opt" > /dev/null 2>&1)" ]
                then
                    sed -i 's#mame2003-plus_tate_mode.*$#mame2003-plus_tate_mode = "enabled"#' "${MAME2003DIR}/MAME 2003-Plus.opt" 2>/dev/null
                else
                    echo 'mame2003-plus_tate_mode = "enabled"' > "${MAME2003DIR}/MAME 2003-Plus.opt"
                fi
            ;;
            *)
                if [ -e "${MAME2003DIR}/MAME 2003-Plus.opt" ]
                then
                    sed -i 's#mame2003-plus_tate_mode.*$#mame2003-plus_tate_mode = "disabled"#' "${MAME2003DIR}/MAME 2003-Plus.opt" 2>/dev/null
                fi
                if [ -e "${MAME2003REMAPDIR}/MAME 2003-Plus.rmp" ]
                then
                    rm -f "${MAME2003REMAPDIR}/MAME 2003-Plus.rmp"
                fi
            ;;
        esac
    fi
}

function set_n64opts() {
    log "Set up N64..."
    # Archer Ultra 64's own options file, put in place on its first start;
    # after that it is the user's (Quick Menu changes stay). The first
    # builds ran on the paraLLEl RDP and RSP, too slow for these chips: a
    # file from then is replaced once.
    if [ "${CORE}" = "archer_ultra64" ]
    then
        local ULTRA64DIR="${RETROARCH_PATH}/config/Archer Ultra 64"
        mkdir -p "${ULTRA64DIR}"
        if [ ! -f "${ULTRA64DIR}/.vulkan-hle" ] && [ -f "/usr/config/retroarch/Archer Ultra 64.opt" ]
        then
            cp "/usr/config/retroarch/Archer Ultra 64.opt" "${ULTRA64DIR}/Archer Ultra 64.opt" &&
                touch "${ULTRA64DIR}/.vulkan-hle"
        fi
    fi
    if [ "${CORE}" = "parallel_n64" ]
    then
        local PARALLELN64DIR="${RETROARCH_PATH}/config/ParaLLEl N64"
        if [ ! -d "${PARALLELN64DIR}" ]
        then
            mkdir -p "${PARALLELN64DIR}"
        fi

        if [ ! -f "${PARALLELN64DIR}/ParaLLEl N64.opt" ]
        then
            cp "/usr/config/retroarch/ParaLLEl N64.opt" "${PARALLELN64DIR}/ParaLLEl N64.opt"
        fi
        local VIDEO_CORE="$(game_setting parallel_n64_video_core)"
        sed -i '/parallel-n64-gfxplugin = /c\parallel-n64-gfxplugin = "'${VIDEO_CORE}'"' "${PARALLELN64DIR}/ParaLLEl N64.opt"
        local SCREENSIZE="$(game_setting parallel_n64_internal_resolution)"
        sed -i '/parallel-n64-screensize = /c\parallel-n64-screensize = "'${SCREENSIZE}'"' "${PARALLELN64DIR}/ParaLLEl N64.opt"
        local GAMESPEED="$(game_setting parallel_n64_gamespeed)"
        sed -i '/parallel-n64-framerate = /c\parallel-n64-framerate = "'${GAMESPEED}'"' "${PARALLELN64DIR}/ParaLLEl N64.opt"
        local ACCURACY="$(game_setting parallel_n64_gfx_accuracy)"
        sed -i '/parallel-n64-gfxplugin-accuracy = /c\parallel-n64-gfxplugin-accuracy = "'${ACCURACY}'"' "${PARALLELN64DIR}/ParaLLEl N64.opt"
        local CONTROLLERPAK="$(game_setting parallel_n64_controller_pak)"
        sed -i '/parallel-n64-pak1 = /c\parallel-n64-pak1 = "'${CONTROLLERPAK}'"' "${PARALLELN64DIR}/ParaLLEl N64.opt"
    fi
}

function set_saturnopts() {
    log "Set up Saturn..."
    if [ "${CORE}" = "kronos" ]
    then
        log "Set up Kronos..."
        local KRONOSDIR="${RETROARCH_PATH}/Kronos/config/Kronos"
        if [ ! -d "${KRONOSDIR}" ]
        then
            mkdir -p "${KRONOSDIR}"
        fi

        if [ ! -f "${KRONOSDIR}/Kronos.opt" ]
        then
            cp "/usr/config/retroarch/Kronos.opt" "${KRONOSDIR}/Kronos.opt"
        fi
        local KRONOSOPT="${KRONOSDIR}/Kronos.opt"
        local HLE_BIOS="$(game_setting force_hle_bios)"
        sed -i '/kronos_force_hle_bios = /c\kronos_force_hle_bios = "'${HLE_BIOS}'"' "${KRONOSOPT}"
        local ADDON_CART="$(game_setting addon_cartridge)"
        sed -i '/kronos_addon_cartridge = /c\kronos_addon_cartridge = "'${ADDON_CART}'"' "${KRONOSOPT}"
        local TESSELATION="$(game_setting tesselation)"
        sed -i '/kronos_polygon_mode = /c\kronos_polygon_mode = "'${TESSELATION}'"' "${KRONOSOPT}"
        local RESOLUTION="$(game_setting resolution)"
        sed -i '/kronos_resolution_mode = /c\kronos_resolution_mode = "'${RESOLUTION}'"' "${KRONOSOPT}"
        local COMPUTE_SHADER="$(game_setting compute_shader)"
        sed -i '/kronos_use_cs = /c\kronos_use_cs = "'${COMPUTE_SHADER}'"' "${KRONOSOPT}"
        local TRANSPARENCY="$(game_setting transparency)"
        sed -i '/kronos_mesh_mode = /c\kronos_mesh_mode = "'${TRANSPARENCY}'"' "${KRONOSOPT}"
    fi
}

function set_snesopts() {
    log "Set up SNES..."
    if [ "${CORE}" = "beetle_supafaust" ]
    then
        log "Set up beetle_supafaust"
        local FAUSTDIR="${RETROARCH_PATH}/config/Supafaust"
        if [ ! -d "${FAUSTDIR}" ]
        then
            mkdir -p "${FAUSTDIR}"
        fi
        if [ ! -f "${FAUSTDIR}/Supafaust.opt" ]
        then
            cp "/usr/config/retroarch/Supafaust.opt" "${FAUSTDIR}/Supafaust.opt"
        fi
    fi
}

function set_dreamcastopts() {
    log "Set up Dreamcast..."
    if [ "${CORE}" = "flycast" ]
    then
        local FLYCASTDIR="${RETROARCH_PATH}/config/Flycast"
        if [ ! -d "${FLYCASTDIR}" ]
        then
            mkdir -p "${FLYCASTDIR}"
        fi

        if [ ! -f "${FLYCASTDIR}/Flycast.opt" ]
        then
            cp "/usr/config/retroarch/Flycast.opt" "${FLYCASTDIR}/Flycast.opt"
        fi
        local FRAME_SKIP="$(game_setting frame_skip)"
        sed -i '/flycast_auto_skip_frame = /c\flycast_auto_skip_frame = "'${FRAME_SKIP}'"' "${FLYCASTDIR}/Flycast.opt"
    fi
}

function set_melondsdsopts() {
    log "Set up melonDS DS..."
    if [ "${CORE}" = "melondsds" ]
    then
        local MELONDSDSDIR="${RETROARCH_PATH}/config/melonDS DS"
        if [ ! -d "${MELONDSDSDIR}" ]
        then
            mkdir -p "${MELONDSDSDIR}"
        fi
        
        if [ ! -f "${MELONDSDSDIR}/melonDS DS.opt" ]
        then
            cat <<EOF >"${MELONDSDSDIR}/melonDS DS.opt"
melonds_boot_mode = "direct"
melonds_console_mode = "ds"
melonds_show_cursor = "timeout"
melonds_touch_mode = "auto"
EOF
        fi

        if [ "${PLATFORM}" = "ndsiware" ]
        then
            sed -i '/melonds_console_mode = /c\melonds_console_mode = "dsi"' "${MELONDSDSDIR}/melonDS DS.opt"
        else
            sed -i '/melonds_console_mode = /c\melonds_console_mode = "ds"' "${MELONDSDSDIR}/melonDS DS.opt"
        fi

        if [ "${DEVICE_HAS_TOUCHSCREEN}" = "true" ]
        then
            sed -i '/melonds_show_cursor = /c\melonds_show_cursor = "disabled"' "${MELONDSDSDIR}/melonDS DS.opt"
            sed -i '/melonds_touch_mode = /c\melonds_touch_mode = "touch"' "${MELONDSDSDIR}/melonDS DS.opt"
        fi

        # The layouts R2 ("Next Layout", also the ArchR DS layout hotkey)
        # steps through, the same cycle as DraStic: side by side, one large
        # and one small, top only, bottom only, side by side swapped. Only
        # when unset, so a cycle chosen in RetroArch's menu stays.
        if ! grep -q '^melonds_number_of_screen_layouts = ' "${MELONDSDSDIR}/melonDS DS.opt"
        then
            cat <<EOF >>"${MELONDSDSDIR}/melonDS DS.opt"
melonds_number_of_screen_layouts = "5"
melonds_screen_layout1 = "left-right"
melonds_screen_layout2 = "hybrid-top"
melonds_screen_layout3 = "top"
melonds_screen_layout4 = "bottom"
melonds_screen_layout5 = "right-left"
EOF
        fi
    fi
}

function set_atari() {
    log "Set up Atari (FIXME)..."
    if [ "${CORE}" = "atari800" ]
    then
        ATARICONF="/storage/.config/system/configs/atari800.cfg"
        ATARI800CONF="${RETROARCH_PATH}/config/Atari800/Atari800.opt"
        if [ ! -f "$ATARI800CONF" ]
        then
            touch "$ATARI800CONF"
        fi
        sed -i "/RAM_SIZE=/d" ${ATARICONF}
        sed -i "/STEREO_POKEY=/d" ${ATARICONF}
        sed -i "/BUILTIN_BASIC=/d" ${ATARICONF}
        sed -i "/atari800_system =/d" ${ATARI800CONF}

        if [ "${PLATFORM}" == "atari5200" ]; then
            add_setting "none" "atari800_system" "5200"
            echo "atari800_system = \"5200\"" >> ${ATARI800CONF}
            echo "RAM_SIZE=16" >> ${ATARICONF}
            echo "STEREO_POKEY=0" >> ${ATARICONF}
            echo "BUILTIN_BASIC=0" >> ${ATARICONF}
        else
            add_setting "none" "atari800_system" "800XL (64K)"
            echo "atari800_system = \"800XL (64K)\"" >> ${ATARI800CONF}
            echo "RAM_SIZE=64" >> ${ATARICONF}
            echo "STEREO_POKEY=1" >> ${ATARICONF}
            echo "BUILTIN_BASIC=1" >> ${ATARICONF}
        fi
	flush_settings
    fi
}

function set_gambatte() {
    log "Set up Gambatte..."
    if [ "${CORE}" = "gambatte" ]
    then
        GAMBATTECONF="${RETROARCH_PATH}/config/Gambatte/Gambatte.opt"
        if [ ! -f "GAMBATTECONF" ]
        then
            echo 'gambatte_gbc_color_correction = "disabled"' > ${GAMBATTECONF}
        else
            sed -i "/gambatte_gb_colorization =/d" ${GAMBATTECONF}
            sed -i "/gambatte_gb_internal_palette =/d" ${GAMBATTECONF}
        fi
        local COLORIZATION=$(game_setting renderer.colorization)
        local TWB1_COLORIZATION=$(game_setting renderer.twb1_colorization)
        local TWB2_COLORIZATION=$(game_setting renderer.twb2_colorization)
        local TWB3_COLORIZATION=$(game_setting renderer.twb3_colorization)
        local PIXELSHIFT1_COLORIZATION=$(game_setting renderer.pixelshift1_colorization)

	if [ -n "${COLORIZATION}" ]
        then
            case ${COLORIZATION} in
                0|false|none)
                    echo 'gambatte_gb_colorization = "disabled"' >> ${GAMBATTECONF}
                ;;
                "Best Guess")
                    echo 'gambatte_gb_colorization = "auto"' >> ${GAMBATTECONF}
                ;;
                GBC|SGB)
                    echo 'gambatte_gb_colorization = "'${COLORIZATION}'"' >> ${GAMBATTECONF}
                ;;
                *)
                    echo 'gambatte_gb_colorization = "internal"' >> ${GAMBATTECONF}
                    echo 'gambatte_gb_internal_palette = "'${COLORIZATION}'"' >> ${GAMBATTECONF}
                    echo 'gambatte_gb_palette_twb64_1 = "'${TWB1_COLORIZATION}'"' >> ${GAMBATTECONF}
                    echo 'gambatte_gb_palette_twb64_2 = "'${TWB2_COLORIZATION}'"' >> ${GAMBATTECONF}
                    echo 'gambatte_gb_palette_twb64_3 = "'${TWB3_COLORIZATION}'"' >> ${GAMBATTECONF}
		            echo 'gambatte_gb_palette_pixelshift_1 = "'${PIXELSHIFT1_COLORIZATION}'"' >> ${GAMBATTECONF}
                ;;
            esac
        fi
    fi
}

function setup_controllers() {
    for i in $(seq 1 1 5)
    do
        log "Controller setup (${i})"
        if [[ "$CONTROLLERS" == *p${i}* ]]
        then
            PINDEX="${CONTROLLERS#*-p${i}index }"
            PINDEX="${PINDEX%% -p${i}guid*}"
            log "Set up controller ($i) (${PINDEX})"
            add_setting "none" "input_player${i}_joypad_index" "${PINDEX}"
        fi
    done
    flush_settings
}

# Function to write bezel configuration
write_bezel_config() {
    RETROARCH_OVERLAY_CONFIG="/tmp/.overlay.cfg"

    local json_output
    json_output=$(get_bezel_infos "${ROM}" "${BEZEL}" "${PLATFORM}" "retroarch")

    if [ $? -eq 0 ] && [ -n "$json_output" ]; then
        local bezel_png
        bezel_png=$(echo "$json_output" | jq -r '.png')

        if [ -n "$bezel_png" ] && [ -f "$bezel_png" ]; then
            cat > "$RETROARCH_OVERLAY_CONFIG" << EOF
overlays = 1
overlay0_overlay = "$bezel_png"
overlay0_full_screen = true
overlay0_descs = 0
EOF

            add_setting "none" "input_overlay_enable" "true"
            add_setting "none" "input_overlay" "${RETROARCH_OVERLAY_CONFIG}"
            return 0
        fi
    fi

    return 1
}

# Function to check bezel file existence
check_bezel_file() {
    local base_path="$1"
    local file_name="$2"

    if [ -f "${base_path}/${file_name}.png" ]; then
        bezel_png="${base_path}/${file_name}.png"
        if [ -f "${base_path}/${file_name}.info" ]; then
            bezel_info="${base_path}/${file_name}.info"
        elif [ -f "${base_path}/default.info" ]; then
            bezel_info="${base_path}/default.info"
        else
            bezel_info="${bezel_png}"
        fi
        return 0
    fi
    return 1
}

# Function to check decorations in a directory
check_decorations() {
    local base_path="$1"
    local system_name="$2"
    local rom_name="$3"

    if [ -d "${base_path}/games/${system_name}" ]; then
        if check_bezel_file "${base_path}/games/${system_name}" "${rom_name}"; then
            specific_to_game="true"
            return 0
        fi
    fi

    if [ -d "${base_path}/systems" ]; then
        if check_bezel_file "${base_path}/systems" "${system_name}"; then
            return 0
        fi
    fi

    if check_bezel_file "${base_path}" "default"; then
        return 0
    fi

    return 1
}

# Function to get bezel information
get_bezel_infos() {
    local rom="$1"
    local bezel="$2"
    local system="$3"
    local target="$4"

    # Initialize variables
    local bezel_info=""
    local bezel_png=""
    local layout_file=""
    local mame_zip=""
    local specific_to_game="false"

    # Check parameters
    if [ -z "$rom" ] || [ -z "$system" ] || [ -z "$target" ]; then
        return 1
    fi

    # Get ROM name without extension
    local rom_name=$(basename "${rom}")
    rom_name="${rom_name%.*}"

    # Check if bezel parameter is provided
    if [ -n "$bezel" ]; then
        local bezel_base_path="${BEZEL_DIR}/${bezel}"

        if check_decorations "${bezel_base_path}" "${system}" "${rom_name}"; then
            cat << EOF
{
    "png": "$bezel_png",
    "info": "${bezel_info}",
    "layout": "${layout_file:-null}",
    "mamezip": "${mame_zip:-null}",
    "specific_to_game": $specific_to_game
}
EOF
            return 0
        fi
    fi

    return 1
}

###
### Execute functions
###

###
### Functions that must be run without parallelization.
###

set_retroarch_paths
setup_controllers
# Written once (first game) and when the in-game hotkeys change in the
# launcher; hotkeys changed inside RetroArch then last.
archr-retroarch-hotkeys "${RETROARCH_CONFIG}" >/dev/null 2>&1 ||:

###
### Game specific functions
###

set_atari &
set_gambatte &

wait
flush_settings

###
### Functions that can execute in parallel.
###

set_ra_menudriver &
set_ra_videodriver &
set_ra_audio_pipeline &
set_fps &
set_cheevos &
set_translation &
set_aspectratio &
set_filtering &
set_integerscale &
set_rgascale &
set_shader &
set_filter &
set_overlay &
set_rewind &
set_savestates &
set_autosave &
set_netplay &
set_runahead &
set_frame_delay &
set_audiolatency &
set_errorlog &
set_analogsupport &
set_core_devices &
set_tatemode &
set_n64opts &
set_saturnopts &
set_snesopts &
set_dreamcastopts &
set_melondsdsopts &

### Sed operations are expensive, so they are staged and executed as
### a single process when all forks complete.
wait
flush_settings

### retroarch.cfg as the game finds it: after the game,
### archr-retroarch-unappend takes back what the append config lent.
(umask 077; cp -f "${RETROARCH_CONFIG}" "${TMP_CONFIG}.base") ||:

cleanup
