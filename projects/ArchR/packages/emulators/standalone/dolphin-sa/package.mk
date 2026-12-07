# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2022-present JELOS (https://github.com/JustEnoughLinuxOS)
# Copyright (C) 2024-present ArchR (https://github.com/archr-linux/Arch-R)

# Dolphin (GameCube / Wii), NoGUI only, rendering with Vulkan on the sway
# session: patches/archr adds a Wayland window to NoGUI and the Wayland
# surface to the Vulkan backend (upstream has neither). With libmali the
# surface comes from Arm's WSI layer (vulkan-wsi-layer), with panfrost from
# PanVK. No Qt, no X11, no EGL: the OpenGL backend has no window here.

PKG_NAME="dolphin-sa"
PKG_VERSION="f84df02055ab9610feec48e65648cac5a3c098fa" # release 2609
PKG_REV="1"
PKG_LICENSE="GPLv2"
PKG_SITE="https://github.com/dolphin-emu/dolphin"
PKG_URL="${PKG_SITE}.git"
# What the build finds in the sysroot and links (readelf NEEDED); the rest
# (cubeb, fmt, hidapi, mbedtls, minizip-ng, pugixml, SFML, spng, xxhash)
# comes static from Externals.
PKG_DEPENDS_TARGET="toolchain libevdev systemd alsa-lib pulseaudio wayland wayland:host wayland-protocols \
                    ${VULKAN} glslang enet bluez curl lz4 libusb zstd xz bzip2 zlib lzo"
PKG_LONGDESC="Dolphin is a GameCube / Wii emulator (standalone, NoGUI, Vulkan on Wayland)."
PKG_TOOLCHAIN="cmake"
PKG_PATCH_DIRS="archr"

pre_configure_target() {
  PKG_CMAKE_OPTS_TARGET="-DCMAKE_BUILD_TYPE=Release \
                         -DDISTRIBUTOR=ArchR \
                         -DENABLE_QT=OFF \
                         -DENABLE_NOGUI=ON \
                         -DENABLE_WAYLAND=ON \
                         -DWAYLAND_SCANNER_EXECUTABLE=${TOOLCHAIN}/bin/wayland-scanner \
                         -DWAYLAND_PROTOCOLS_DIR=${SYSROOT_PREFIX}/usr/share/wayland-protocols \
                         -DENABLE_X11=OFF \
                         -DENABLE_EGL=OFF \
                         -DENABLE_VULKAN=ON \
                         -DENABLE_EVDEV=ON \
                         -DENABLE_SDL=OFF \
                         -DENABLE_CUBEB=ON \
                         -DENABLE_PULSEAUDIO=ON \
                         -DENABLE_ALSA=ON \
                         -DENABLE_LLVM=OFF \
                         -DENABLE_TESTS=OFF \
                         -DENABLE_ANALYTICS=OFF \
                         -DENABLE_AUTOUPDATE=OFF \
                         -DENABLE_CLI_TOOL=OFF \
                         -DENCODE_FRAMEDUMPS=OFF \
                         -DUSE_DISCORD_PRESENCE=OFF \
                         -DUSE_MGBA=OFF \
                         -DUSE_UPNP=OFF \
                         -DUSE_RETRO_ACHIEVEMENTS=OFF \
                         -DENABLE_LTO=ON \
                         -DLINUX_LOCAL_DEV=OFF \
                         -DCMAKE_POLICY_VERSION_MINIMUM=3.5"
}

makeinstall_target() {
  mkdir -p ${INSTALL}/usr/bin
  cp ${PKG_BUILD}/.${TARGET_NAME}/Binaries/dolphin-emu-nogui ${INSTALL}/usr/bin/
  for f in start_dolphin.sh start_dolphin_gc.sh start_dolphin_wii.sh; do
    cp ${PKG_DIR}/scripts/${f} ${INSTALL}/usr/bin/
  done
  chmod 0755 ${INSTALL}/usr/bin/*

  # Dolphin's Sys data (game fixes, DSP and font ROMs) where the binary
  # looks for it (DATA_DIR, from the /usr prefix). Themes are Qt's.
  mkdir -p ${INSTALL}/usr/share/dolphin-emu
  cp -r ${PKG_BUILD}/Data/Sys ${INSTALL}/usr/share/dolphin-emu/Sys
  rm -rf ${INSTALL}/usr/share/dolphin-emu/Sys/Themes

  # Defaults for the user folder, copied by start_dolphin.sh.
  mkdir -p ${INSTALL}/usr/config/dolphin-emu
  cp -rH ${PKG_DIR}/config/${DEVICE}/* ${INSTALL}/usr/config/dolphin-emu/
}
