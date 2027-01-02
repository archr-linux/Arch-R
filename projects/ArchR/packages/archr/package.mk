# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2023 JELOS (https://github.com/JustEnoughLinuxOS)
# Copyright (C) 2024-present Arch R

PKG_NAME="archr"
# archr is a local meta package with no upstream, so it carried an empty
# PKG_VERSION. That made the install_pkg dir "archr-" and gen-pacman-repo
# synthesize the constant version "archr.", so the package version never
# changed and pacman never saw an update for it (the main system config
# package). Stamp it with the build DAY so changes to system.cfg, runemu,
# wifictl, governors etc. ship as real `pacman -Syu` updates.
#
# Day resolution on purpose: the build system re-evaluates package.mk on
# every step and derives PKG_INSTALL from PKG_NAME-PKG_VERSION, so a
# seconds-resolution stamp gave the build and install steps different
# versions; the install silently skipped a PKG_INSTALL dir that did not
# exist and the image assembly then failed in post_install.
PKG_VERSION="$(date +%Y%m%d)"
PKG_REV="234"
PKG_LICENSE="GPLv2"
PKG_SITE=""
PKG_URL=""
# drm_tool: 055-hdmi-check and paneladj (it used to come with emulationstation).
# upterm: archr-remote-support (Settings › System › Remote support).
PKG_DEPENDS_TARGET="toolchain autostart mergerfs drm_tool upterm archr-splash"
PKG_PACMAN_DEPENDS="upterm archr-splash"
# Existing RK3326 cards acquire the Wi-Fi driver and player through archr.
if [ "${DEVICE:-}" = "RK3326" ]; then
  PKG_PACMAN_DEPENDS+=" ZT9101 arch-player"
fi
case "${DEVICE:-}" in
  RK3326|RK3562)
    PKG_DEPENDS_TARGET+=" raofflineproxy"
    PKG_PACMAN_DEPENDS+=" raofflineproxy"
    ;;
esac
PKG_LONGDESC="ArcherOS Meta Package"
PKG_TOOLCHAIN="make"

make_target() {
  :
}

makeinstall_target() {

  mkdir -p ${INSTALL}/usr/config/
  rsync -av ${PKG_DIR}/config/* ${INSTALL}/usr/config/

  ### es_input.cfg stays where ArchR scripts read it; emulator and core
  ### options are read-only data for the launcher.
  mkdir -p ${INSTALL}/usr/share/archr
  mv ${INSTALL}/usr/config/emulationstation/es_features.cfg ${INSTALL}/usr/share/archr/es_features.cfg
  ### Without Vulkan, drop the Vulkan options.
  if [ ! "${VULKAN_SUPPORT}" = "yes" ]
  then
    sed -i '/vulkan/d' ${INSTALL}/usr/share/archr/es_features.cfg
  fi
  ### Vertical arcade games, for vertical-check.
  install -Dm644 ${PKG_DIR}/sources/arcaderoms.xml ${INSTALL}/usr/share/archr/arcaderoms.xml
  ### Chip names for archr-usb-advisor; the image build adds usb-advisor.tsv.
  install -Dm644 ${PKG_DIR}/sources/usb-advisor-chips.tsv ${INSTALL}/usr/share/archr/usb-advisor-chips.tsv
  # The update each release matches: archr-update release reads it.
  install -Dm644 ${PKG_DIR}/sources/releases ${INSTALL}/usr/share/archr/releases
  # This device's release labels (sources/release-labels) become a third
  # field: "20261125 3.1.1 Beta 1".
  awk -v device="${DEVICE}" '
    FNR == NR { if ($1 == device) { r = $2; $1 = $2 = ""; sub(/^ +/, ""); label[r] = $0 } next }
    /^[^#]/ && ($2 in label) { print $1, $2, label[$2]; next }
    { print }
  ' ${PKG_DIR}/sources/release-labels ${PKG_DIR}/sources/releases >${INSTALL}/usr/share/archr/releases
  ln -sf /storage/.config/system ${INSTALL}/system
  ### /sbin is /usr/sbin here, but glibc puts ldconfig in /usr/bin.
  ### Python's ctypes.util.find_library runs /sbin/ldconfig -p; without
  ### it every lookup returns None (PySDL2 ports: "could not find any
  ### library for SDL2").
  mkdir -p ${INSTALL}/usr/sbin
  ln -sf ../bin/ldconfig ${INSTALL}/usr/sbin/ldconfig
  ### ArkOS keeps RetroArch in /usr/local/bin, and ports written for it
  ### call it there (Paprium: "/usr/local/bin/retroarch: No such file").
  mkdir -p ${INSTALL}/usr/local/bin
  ln -sf ../../bin/retroarch ${INSTALL}/usr/local/bin/retroarch
  ln -sf ../../bin/retroarch32 ${INSTALL}/usr/local/bin/retroarch32
  find ${INSTALL}/usr/config/system/ -type f -exec chmod o+x {} \;

  mkdir -p ${INSTALL}/usr/bin/

  ### Without emulation (virtual/emulators not built) the UI still needs a
  ### systems catalog: just the tools.
  if [ "${EMULATION_DEVICE}" = "no" ] || [ "${BASE_ONLY}" = "true" ]
  then
    mkdir -p ${INSTALL}/usr/share/archr
    cat <<EOF >${INSTALL}/usr/share/archr/systems.cfg
<?xml version="1.0" encoding="UTF-8"?>
<systemList>
        <system>
                <name>tools</name>
                <fullname>Tools</fullname>
                <manufacturer>ArcherOS</manufacturer>
                <release>2024</release>
                <hardware>system</hardware>
                <path>/storage/.config/modules</path>
                <extension>.sh</extension>
                <command>%ROM%</command>
                <platform>tools</platform>
                <theme>tools</theme>
        </system>
</systemList>
EOF
  fi

  ### Pre-generate the default locale (en_US.UTF-8): generating it on the
  ### device takes a minute or two on RK3326, for about 1 MB here.
  ### userconfig-setup copies it to /storage/.config/locale, where
  ### archr-apply-locale generates any other language.
  mkdir -p ${INSTALL}/usr/config/locale
  I18NPATH=$(get_install_dir glibc)/usr/share/i18n/locales/ \
    localedef --force --verbose --inputfile=en_US --charmap=UTF-8 \
    ${INSTALL}/usr/config/locale/en_US.UTF-8 || true

  ### archr-apply-locale writes the zone here.
  mkdir -p ${INSTALL}/etc
  ln -sf /storage/.cache/system_timezone ${INSTALL}/etc/timezone

  ### Compatibility links for ports
  ln -s /storage/roms ${INSTALL}/roms
  # The second card, as ArkOS and dArkOS name it: ports written for them
  # (GTA Chinatown Wars) cd there. automount points the link at its ROMs.
  ln -s /run/archr/card2 ${INSTALL}/roms2

  ### The dArkOS/dArkOSen layout their ports and tools use. What needs
  ### Debian itself runs in archr-compat-debian (runemu.sh decides).
  # The user there is ark, at /home/ark: here everything is root's, at /storage.
  mkdir -p ${INSTALL}/home
  ln -sfn /storage ${INSTALL}/home/ark
  # Tools live in /roms/tools, bound on /opt/system/Tools (dArkOS fstab).
  # The link goes to a view runemu.sh builds from /roms/tools, with
  # PortMaster always Arch R's: a PortMaster a dArkOS card left in
  # /roms/tools would otherwise be what every port's header picks.
  mkdir -p ${INSTALL}/opt/system
  ln -sfn /run/archr/tools ${INSTALL}/opt/system/Tools
  # Their menus' helpers: gptokeyb, its key map (as dArkOS's
  # /opt/inttools/keys.gptk, by Christian Haitian) and the pad database.
  mkdir -p ${INSTALL}/opt/inttools
  ln -sf /usr/bin/gptokeyb ${INSTALL}/opt/inttools/gptokeyb
  install -m644 ${PKG_DIR}/sources/darkos/* ${INSTALL}/opt/inttools/
  ln -sf /storage/.config/SDL-GameControllerDB/gamecontrollerdb.txt ${INSTALL}/opt/inttools/gamecontrollerdb.txt
  # EmulationStation's files where dArkOS keeps them.
  mkdir -p ${INSTALL}/etc/emulationstation
  ln -sf /storage/.config/emulationstation/es_input.cfg ${INSTALL}/etc/emulationstation/es_input.cfg
  ln -sf /usr/share/archr/systems.cfg ${INSTALL}/etc/emulationstation/es_systems.cfg
  # The compatibility runtime: the image it trusts and the ports it takes.
  install -Dm644 ${PKG_DIR}/sources/compat-debian/manifest ${INSTALL}/usr/share/archr/compat-debian/manifest
  install -Dm644 ${PKG_DIR}/sources/compat-debian/ports.list ${INSTALL}/usr/share/archr/compat-debian/ports.list
  # Remote support: the team's key and the relay's (archr-remote-support).
  install -Dm644 ${PKG_DIR}/sources/support/authorized_keys ${INSTALL}/usr/share/archr/support/authorized_keys
  install -Dm644 ${PKG_DIR}/sources/support/known_hosts ${INSTALL}/usr/share/archr/support/known_hosts

  ### Add some quality of life customizations for hardworking devs.
  if [ -n "${LOCAL_SSH_KEYS_FILE}" ]
  then
    mkdir -p ${INSTALL}/usr/config/ssh
    cp ${LOCAL_SSH_KEYS_FILE} ${INSTALL}/usr/config/ssh/authorized_keys
  fi

  if [ -n "${LOCAL_WIFI_SSID}" ]
  then
    sed -i "s#wifi.enabled=0#wifi.enabled=1#g" ${INSTALL}/usr/config/system/configs/system.cfg
    mkdir -p ${INSTALL}/usr/config/iwd
    cat <<EOF >> ${INSTALL}/usr/config/iwd/${LOCAL_WIFI_SSID}.psk
[Security]
Passphrase=${LOCAL_WIFI_KEY}
EOF
  fi
  # Always install the update script
  mkdir -p $INSTALL/usr/share/bootloader
  find_file_path bootloader/update.sh && cp -av ${FOUND_PATH} ${INSTALL}/usr/share/bootloader

  ### FHS bridge symlinks: make Arch-standard cache locations resolve into
  ### the /storage overlay. Apps and inspection tools see /var/cache/<x>;
  ### writes land in /storage/.cache/<x> (rw overlay).
  mkdir -p ${INSTALL}/var/cache/archr
  ln -sf /storage/.cache/mesa_shader_cache ${INSTALL}/var/cache/mesa
  ln -sf /storage/.cache/kernel-overlays   ${INSTALL}/var/cache/archr/kernel-overlays
  ln -sf /storage/.cache/locpath           ${INSTALL}/var/cache/archr/locpath
  # fstrim.run is a stamp file, not a directory; the symlink resolves
  # both `touch /var/cache/archr/fstrim.run` (writes through) and
  # readers checking the stamp.
  ln -sf /storage/.cache/fstrim.run        ${INSTALL}/var/cache/archr/fstrim.run
  # Image-based updates: backing path /storage/.update is what the
  # pre-boot bootloader scripts know about and cannot move; userland
  # tooling reads/writes through the FHS bridge.
  ln -sf /storage/.update                  ${INSTALL}/var/cache/archr/update

  # State directories for runtime data the system writes back to the
  # storage overlay. Same bridge pattern, just under /var/lib instead
  # of /var/cache.
  mkdir -p ${INSTALL}/var/lib/archr
  ln -sf /storage/.cache/services          ${INSTALL}/var/lib/archr/services
  # samba passdb at the Arch-standard /var/lib/samba/private path.
  mkdir -p ${INSTALL}/var/lib/samba
  ln -sf /storage/.cache/samba             ${INSTALL}/var/lib/samba/private
  # tailscale daemon state (Arch convention).
  ln -sf /storage/.cache/tailscale         ${INSTALL}/var/lib/tailscale
  # cron spool (Arch convention; busybox crond walks the subtree).
  mkdir -p ${INSTALL}/var/spool
  ln -sf /storage/.cache/cron              ${INSTALL}/var/spool/cron

  # Class B umbrella bridges. Emulator and app configs continue to live
  # in /storage/.config/<emu> and /storage/.local/share/<emu> on disk;
  # these bridges give them Arch-friendly surface paths so inspection
  # tools, the ARCHR_CONFIG / ARCHR_DATA variables and migrated scripts
  # all resolve into the same overlay storage. Per-emulator scripts can
  # be flipped to /var/lib/archr/config/<emu> incrementally without
  # this bridge having to change.
  ln -sf /storage/.config                  ${INSTALL}/var/lib/archr/config
  mkdir -p ${INSTALL}/var/lib/archr
  ln -sf /storage/.local/share             ${INSTALL}/var/lib/archr/data

  # Class E umbrella bridge. Games library has the largest surface in
  # the codebase (117 files in projects/ArchR reference /storage/roms),
  # same pattern as Class B: the rw overlay address stays /storage/roms,
  # the Arch-friendly address /var/lib/archr/games is a symlink so
  # ARCHR_GAMES and inspection tools see the FHS path. Per-script
  # refactors can happen organically.
  ln -sf /storage/roms                     ${INSTALL}/var/lib/archr/games
  ln -sf /storage/backup                   ${INSTALL}/var/lib/archr/backup

  # Class Z odd corners. Each path has a different reason but the same
  # idea: surface lives at the FHS address, substrate stays on the
  # overlay so existing data persists.
  #
  # Only paths without an umbrella in scope need an explicit bridge.
  # hatari and openbor fall through the data/games umbrellas already:
  # /var/lib/archr/data/hatari resolves to /storage/.local/share/hatari
  # at runtime via the data symlink; same for games/openbor. The
  # start_hatari.sh and start_OpenBOR.sh scripts already mkdir -p the
  # final dir so it materializes on first launch.
  mkdir -p ${INSTALL}/opt
  ln -sf /storage/jdk                      ${INSTALL}/opt/jdk

  # Scripts and alpm hooks belong in makeinstall_target, NOT post_install:
  # post_install writes straight into the assembled image, so anything
  # done there never lands in the pacman package and stays flash-only.
  # These (archr-update, flash-sync, the depmod hook, wifictl, ...) must
  # reach users through `pacman -Syu` too, so they go here.
  mkdir -p ${INSTALL}/usr/bin
  cp ${PKG_DIR}/sources/scripts/* ${INSTALL}/usr/bin
  chmod 0755 ${INSTALL}/usr/bin/* 2>/dev/null ||:
  # Commands a port expects from the system it was written for; runemu.sh
  # puts this directory first on a port's PATH (only there).
  mkdir -p ${INSTALL}/usr/lib/archr/port-shims
  cp ${PKG_DIR}/sources/port-shims/* ${INSTALL}/usr/lib/archr/port-shims
  chmod 0755 ${INSTALL}/usr/lib/archr/port-shims/*
  mkdir -p ${INSTALL}/etc/pacman.d/hooks
  cp ${PKG_DIR}/sources/pacman-hooks/*.hook ${INSTALL}/etc/pacman.d/hooks
  install -Dm644 "${PKG_DIR}/sources/systemd/10-archr-internal-wifi.conf" \
    "${INSTALL}/usr/lib/systemd/system/iwd.service.d/10-archr-internal-wifi.conf"
  # Units from system.d/ reach an updated device through image-files/
  # (scripts/build, archr-image-files), which never replaces a file a
  # package owns. A drop-in is a new, packaged file: KillMode=process lets
  # a game save the guard started survive the guard's restart after an
  # update.
  mkdir -p ${INSTALL}/usr/lib/systemd/system/archr-battery-guard.service.d
  printf '[Service]\nKillMode=process\n' \
    >${INSTALL}/usr/lib/systemd/system/archr-battery-guard.service.d/10-killmode.conf
  # The low battery blink (archr-leds alert) ends with the guard: a restart
  # after an update or the power off leave the LED as the user set it.
  printf '[Service]\nExecStopPost=-/usr/bin/archr-leds alert stop\n' \
    >${INSTALL}/usr/lib/systemd/system/archr-battery-guard.service.d/20-leds.conf
  # The kernel's sleep: the blink pauses, and the LEDs come back on waking.
  install -Dm755 ${PKG_DIR}/sources/systemd/archr-leds.sleep \
    ${INSTALL}/usr/lib/systemd/system-sleep/archr-leds
  # Two real sleeps in a row without waking up: the alternative sleep.
  install -Dm755 ${PKG_DIR}/sources/systemd/archr-sleep-guard.sleep \
    ${INSTALL}/usr/lib/systemd/system-sleep/archr-sleep-guard
  # Out of memory, the OOM killer takes the process it scores highest, and
  # the GPU memory sway and the launcher map counts for them: on a 512 MB
  # console it killed sway and left a black screen. They are protected;
  # runemu.sh puts each game at 300, so the game goes first.
  # The sound too: killed, it came back without pipewire-pulse, and every
  # game and the launcher went silent until a reboot.
  for unit in sway:-800 archr-launcher-session:-500 pipewire:-800 wireplumber:-800 pipewire-pulse:-800; do
    mkdir -p ${INSTALL}/usr/lib/systemd/system/${unit%%:*}.service.d
    printf '[Service]\nOOMScoreAdjust=%s\n' "${unit#*:}" \
      >${INSTALL}/usr/lib/systemd/system/${unit%%:*}.service.d/10-oom.conf
  done
  # A port that removed /run/seatd.sock left sway failing at every restart
  # (see archr-seatd-check): seatd starts again first.
  printf '[Service]\nExecStartPre=-/usr/bin/archr-seatd-check\n' \
    >${INSTALL}/usr/lib/systemd/system/sway.service.d/20-seatd.conf
  # A game whose runner died too left sway without the screen: the launcher
  # would start and stop for ever (see archr-vt-back).
  printf '[Service]\nExecStartPre=-/usr/bin/archr-vt-back\n' \
    >${INSTALL}/usr/lib/systemd/system/archr-launcher-session.service.d/20-vt-back.conf
  # The rk817 outputs stay open (issue #80): an idle output closing powers
  # the codec down and the speaker pops; see udev.d/90-audio-pmdown.rules.
  mkdir -p ${INSTALL}/usr/share/wireplumber/wireplumber.conf.d
  cat >${INSTALL}/usr/share/wireplumber/wireplumber.conf.d/51-audio-no-suspend.conf <<EOF
monitor.alsa.rules = [
  {
    matches = [ { node.name = "~alsa_output.*rk817.*" } ]
    actions = { update-props = { session.suspend-timeout-seconds = 0 } }
  }
]
EOF
  # RetroArch asks for 384 frames and the rk817 speaker then ran at a
  # quantum of 256: it underran and crackled (issue #111). 512 is the floor.
  mkdir -p ${INSTALL}/usr/share/pipewire/pipewire.conf.d
  printf 'context.properties = {\n  default.clock.min-quantum = 512\n}\n' \
    >${INSTALL}/usr/share/pipewire/pipewire.conf.d/52-archr-quantum.conf
  # pipewire-pulse talks to one pipewire: when that one goes, it goes too,
  # and its socket starts a new one for the next client.
  printf '[Unit]\nBindsTo=pipewire.service\nAfter=pipewire.service\n' \
    >${INSTALL}/usr/lib/systemd/system/pipewire-pulse.service.d/20-bind.conf
  # Error reports (archr-error-report): units, the wants links that enable
  # them and the OnFailure= drop-in, all packaged for the same reason.
  # The drop-in covers archr-*.service and the services the console needs;
  # the reporter's own units and launcher modules (the launcher reports
  # those) get an empty file of the same name, which turns it off.
  local units=${INSTALL}/usr/lib/systemd/system
  mkdir -p ${units}/multi-user.target.wants
  cp ${PKG_DIR}/sources/systemd/archr-error-report* ${units}
  for unit in archr-error-report.path archr-error-report-kernel.service; do
    ln -sf ../${unit} ${units}/multi-user.target.wants/${unit}
  done
  # The battery's real capacity, learned from a full charge to the low
  # battery power off (archr-battery-learn): packaged with its link, so an
  # update brings it enabled.
  cp ${PKG_DIR}/sources/systemd/archr-battery-learn.service ${units}
  ln -sf ../archr-battery-learn.service ${units}/multi-user.target.wants/archr-battery-learn.service
  # Repeated kernel crashes: the CPU's ceiling drops to 1296 MHz.
  cp ${PKG_DIR}/sources/systemd/archr-cpu-rescue.service ${units}
  ln -sf ../archr-cpu-rescue.service ${units}/multi-user.target.wants/archr-cpu-rescue.service
  cp ${PKG_DIR}/sources/systemd/archr-sleep-guard.service ${units}
  ln -sf ../archr-sleep-guard.service ${units}/multi-user.target.wants/archr-sleep-guard.service
  # The RAM speed on the RK3326 (archr-ddr-speed): px30_dmc boots capped
  # at 528 and this lifts the cap to the user's choice (system.ddr.mhz,
  # 666 by default) once the board has shown it takes it.
  cp ${PKG_DIR}/sources/systemd/archr-ddr-speed.service ${units}
  ln -sf ../archr-ddr-speed.service ${units}/multi-user.target.wants/archr-ddr-speed.service
  # A USB Wi-Fi adapter that fails every join after a warm reboot is
  # re-plugged in software (archr-wifi-usb-guard).
  cp ${PKG_DIR}/sources/systemd/archr-wifi-usb-guard.service ${units}
  ln -sf ../archr-wifi-usb-guard.service ${units}/multi-user.target.wants/archr-wifi-usb-guard.service
  # An MT7601U whose MCU hangs mid-session (every command -110) is
  # re-plugged, so the patched driver loads its firmware again
  # (archr-wifi-mcu-guard).
  cp ${PKG_DIR}/sources/systemd/archr-wifi-mcu-guard.service ${units}
  # Started by udev when an MT7601U shows up (udev.d/86-mt7601u-guard.rules, #116).
  # Boot tuning (archr-boot-tuning): its stop at a clean shutdown tells the
  # initramfs guard that the voltages held.
  cp ${PKG_DIR}/sources/systemd/archr-boot-tuning.service ${units}
  ln -sf ../archr-boot-tuning.service ${units}/multi-user.target.wants/archr-boot-tuning.service
  # An update a power cut interrupted is finished at the next boot, before
  # the UI (archr-update-repair); it runs only while archr-update's record
  # of the install exists.
  cp ${PKG_DIR}/sources/systemd/archr-update-repair.service ${units}
  # Started by archr-error-report when the launcher misses a library.
  cp ${PKG_DIR}/sources/systemd/archr-lib-repair.service ${units}
  ln -sf ../archr-update-repair.service ${units}/multi-user.target.wants/archr-update-repair.service
  # The clock chip of the RK809/RK817 moves forward once when the kernel
  # stops counting a November 31st on it (archr-rtc-gregorian, #89).
  cp ${PKG_DIR}/sources/systemd/archr-rtc-gregorian.service ${units}
  mkdir -p ${units}/sysinit.target.wants
  ln -sf ../archr-rtc-gregorian.service ${units}/sysinit.target.wants/archr-rtc-gregorian.service
  for dir in archr- iwd connman sway; do
    mkdir -p ${units}/${dir}.service.d
    cp ${PKG_DIR}/sources/systemd/10-error-report.conf ${units}/${dir}.service.d
  done
  for dir in archr-error- archr-mod-; do
    mkdir -p ${units}/${dir}.service.d
    : >${units}/${dir}.service.d/10-error-report.conf
  done
  # Exits that are an answer, not a fault, so OnFailure= stays quiet: the
  # switcher tapped with no game (1) or on an emulator that saves no state
  # (3), and an update the console refused (75: battery, network, space).
  # Both units are transient (systemd-run); drop-ins apply to them too.
  mkdir -p ${units}/archr-save-exit.service.d ${units}/archr-update.service.d
  printf '[Service]\nSuccessExitStatus=1 3\n' \
    >${units}/archr-save-exit.service.d/20-answers.conf
  printf '[Service]\nSuccessExitStatus=75\n' \
    >${units}/archr-update.service.d/20-answers.conf
  # Ports made for dArkOS/ArkOS (Debian) name Debian's multiarch library
  # folders (La-Mulana: LD_PRELOAD=/usr/lib/arm-linux-gnueabihf/libSDL2-2.0.so.0)
  # and restart ArkOS's oga_events. The folders lead to ours (no package has
  # them; the root is read-only, so they come from here); the service does
  # nothing, so the restart succeeds.
  ln -sfn . ${INSTALL}/usr/lib/aarch64-linux-gnu
  ln -sfn ../lib32 ${INSTALL}/usr/lib/arm-linux-gnueabihf
  install -m644 ${PKG_DIR}/sources/systemd/oga_events.service ${units}/oga_events.service
  # Their helpers come from sources/scripts (maxperf, normperf,
  # show_splash.sh, lspci); ArkOS names the first two perfmax and perfnorm.
  ln -sf maxperf ${INSTALL}/usr/bin/perfmax
  ln -sf normperf ${INSTALL}/usr/bin/perfnorm
  # The kernel names the faulting library and address of a crashed program
  # in its log, which the report carries (no core dumps on the console).
  mkdir -p ${INSTALL}/usr/lib/sysctl.d
  echo "debug.exception-trace=1" >${INSTALL}/usr/lib/sysctl.d/60-archr-error-report.conf
  # A console that froze stayed black until the reset button. systemd
  # feeds the SoC watchdog (enabled in the device tree, patch 047), which
  # resets a console whose PID 1 stops answering for 30 s; the next boot
  # reports that it ended without a shutdown (archr-error-report boot).
  # On RK3326 the first expiry panics (linux patch 072: no pre-timeout
  # governor is built, so systemd's RuntimeWatchdogPreSec cannot be used)
  # and the SoC reset comes ~43 s after the last feed; either way the
  # PMIC restarts with the SoC on the R36S family (linux patch 071), so a
  # card in 1.8 V UHS signalling is power-cycled and the console boots.
  mkdir -p ${INSTALL}/usr/lib/systemd/system.conf.d
  printf '[Manager]\nRuntimeWatchdogSec=30s\nRebootWatchdogSec=2min\n' \
    >${INSTALL}/usr/lib/systemd/system.conf.d/60-archr-watchdog.conf
  # That report also carries the end of the boot that froze: the journal
  # is kept on the card (/var/log is /storage/.cache/log), info and up,
  # 8 MB at most. /usr/lib/systemd/journald.conf.d is archr-debug's link
  # to /storage, so this one lives in /etc; archr-debug's 50- wins over it.
  mkdir -p ${INSTALL}/etc/systemd/journald.conf.d
  # The base journald.conf is the RAM one (Compress=no); on the card the
  # files are compressed: less wear, more history in 8 MB (#115).
  printf '[Journal]\nStorage=persistent\nCompress=yes\nSystemMaxUse=8M\nSystemMaxFileSize=2M\nSystemKeepFree=256M\nMaxLevelStore=info\n' \
    >${INSTALL}/etc/systemd/journald.conf.d/40-archr-journal.conf
}

post_install() {
  ln -sf archr.target ${INSTALL}/usr/lib/systemd/system/default.target

  ### Locales live on /storage (generated on the device for the chosen
  ### language); glibc's default lookup, /usr/lib/locale, reaches them.
  ### Image-only links, like before: pacman never owned them.
  mkdir -p ${INSTALL}/usr/share ${INSTALL}/usr/lib
  ln -sf /storage/.config/locale ${INSTALL}/usr/share/locale
  ln -sf /usr/share/locale ${INSTALL}/usr/lib/locale

  if [ ! -d "${INSTALL}/usr/share" ]
  then
    mkdir "${INSTALL}/usr/share"
  fi
  cp ${PKG_DIR}/sources/post-update ${INSTALL}/usr/share
  chmod 755 ${INSTALL}/usr/share/post-update

  # Issue banner (no ASCII art - archr-splash handles the graphical logo)
  cat <<EOF >> ${INSTALL}/etc/issue

... Version: ${OS_VERSION} (${OS_BUILD})
... Built: ${BUILD_DATE}

EOF
  cp ${PKG_DIR}/sources/motd ${INSTALL}/etc
  cat ${INSTALL}/etc/issue >> ${INSTALL}/etc/motd

  ### Install man pages
  if [ -d "${PKG_DIR}/sources/man" ]; then
    for page in ${PKG_DIR}/sources/man/*.[1-9]; do
      [ -f "${page}" ] || continue
      section=${page##*.}
      mkdir -p ${INSTALL}/usr/share/man/man${section}
      cp ${page} ${INSTALL}/usr/share/man/man${section}/
    done
  fi

  ### Fix and migrate to autostart package
  enable_service archr-autostart.service

  ### ZRAM/Swap and Memory Manager Service
  enable_service archr-memory-manager.service

  ### Take a backup of the system configuration on shutdown
  enable_service save-sysconfig.service

  ### Low and critical battery: a warning, then save the game and power off
  ### (Energia; archr-battery-guard, archr-game-save-exit).
  enable_service archr-battery-guard.service

  ### Boot trace on /flash while /flash/archr-trace exists (opt-in: the
  ### user creates it from a PC): a frozen screen says nothing.
  enable_service archr-boot-trace.service

  ### Off and on the charger, plugging the cable turns the console on: the
  ### PMIC says so (ON_SOURCE), and archr-charge-boot shows the charging
  ### screen (archr-charge, archr-splash) or goes back off.
  enable_service archr-charge-boot.service

  ### Launcher modules with network never reach this device's own
  ### addresses (archr-launcher docs/modulos.md, iptables from connman).
  enable_service archr-modules-firewall.service

  ### Expose PortMaster compat libs (/usr/lib/compat) in the default
  ### linker path. No ld.so.cache ships, so love_11.5 et al. fail on
  ### libtheoradec.so.1 unless it is symlinked into /usr/lib (see
  ### docs/PortMaster_CFW.md and the archr-compat-symlinks script).
  enable_service archr-compat-libs.service

  ### System locale. glibc/package.mk only generates en_US.UTF-8; without
  ### this file LANG stays empty and every shell falls back to POSIX,
  ### which breaks UTF-8 input, pacman messages and emulator menus.
  echo "LANG=en_US.UTF-8" > ${INSTALL}/etc/locale.conf

  sed -i "s#@DEVICENAME@#${DEVICE}#g" ${INSTALL}/usr/config/system/configs/system.cfg

  ### Defaults for non-main builds.
  BUILD_BRANCH="$(git branch --show-current)"
  if [ ! "${BUILD_BRANCH}" = "main" ]
  then
    sed -i "s#samba.enabled=0#samba.enabled=1#g" ${INSTALL}/usr/config/system/configs/system.cfg
    sed -i "s#ssh.enabled=0#ssh.enabled=1#g" ${INSTALL}/usr/config/system/configs/system.cfg
    sed -i "s#wifi.enabled=0#wifi.enabled=1#g" ${INSTALL}/usr/config/system/configs/system.cfg
    sed -i "s#system.loglevel=none#system.loglevel=verbose#g" ${INSTALL}/usr/config/system/configs/system.cfg
  fi

}
