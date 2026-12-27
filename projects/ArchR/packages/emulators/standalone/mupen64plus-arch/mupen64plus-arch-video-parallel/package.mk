# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026-present ArcherOS (https://arch-r.io)

# ParaLLEl-RDP (Vulkan, low-level RDP) as a Mupen64Plus video plugin: the
# RMG branch of Rosalie Wanders' parallel-rdp-standalone, the plugin RMG
# ships (parallel-rdp core 1cecd042). An optional choice on RK3326 with
# the LibMali Next Vulkan driver; GLideN64 stays the default.
PKG_NAME="mupen64plus-arch-video-parallel"
PKG_VERSION="7d1281997ff5a03378c9dd51fefb164cdb4e7877"
PKG_LICENSE="MIT"
PKG_SITE="https://github.com/Rosalie241/parallel-rdp-standalone"
PKG_URL="${PKG_SITE}/archive/${PKG_VERSION}.tar.gz"
PKG_DEPENDS_TARGET="toolchain mupen64plus-arch-core"
PKG_LONGDESC="Mupen64Plus Standalone ParaLLEl-RDP Vulkan Video Plugin"
PKG_TOOLCHAIN="cmake"

# The plugin loads libvulkan itself (volk) and carries its own Vulkan
# headers; it only needs the core's plugin API.
PKG_CMAKE_OPTS_TARGET="-DCMAKE_BUILD_TYPE=Release -DCONFIG_GUI=OFF"

pre_configure_target() {
  export CFLAGS="${CFLAGS} -I$(get_build_dir mupen64plus-arch-core)/src/api -mno-outline-atomics"
  export CXXFLAGS="${CXXFLAGS} -I$(get_build_dir mupen64plus-arch-core)/src/api -mno-outline-atomics"
}

makeinstall_target() {
  mkdir -p ${INSTALL}/usr/local/lib/mupen64plus
  cp ${PKG_BUILD}/.${TARGET_NAME}/mupen64plus-video-parallel.so ${INSTALL}/usr/local/lib/mupen64plus/
  chmod 0644 ${INSTALL}/usr/local/lib/mupen64plus/mupen64plus-video-parallel.so
}
