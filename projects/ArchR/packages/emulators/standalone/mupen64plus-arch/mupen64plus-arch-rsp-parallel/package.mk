# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026-present ArcherOS (https://arch-r.io)

# ParaLLEl-RSP (low-level RSP with a GNU Lightning JIT) as a Mupen64Plus
# RSP plugin, from the RMG branch of Rosalie Wanders' fork. The ParaLLEl-RDP
# video plugin needs a low-level RSP: high-level RSP hands the display lists
# to the video plugin, which ParaLLEl-RDP does not draw.
PKG_NAME="mupen64plus-arch-rsp-parallel"
PKG_VERSION="67437f784f421cc9000ec9a319cf289ffd757628"
PKG_LICENSE="LGPLv3"
PKG_SITE="https://github.com/Rosalie241/parallel-rsp"
PKG_URL="${PKG_SITE}/archive/${PKG_VERSION}.tar.gz"
PKG_DEPENDS_TARGET="toolchain mupen64plus-arch-core"
PKG_LONGDESC="Mupen64Plus Standalone ParaLLEl-RSP Plugin"
PKG_TOOLCHAIN="cmake"

PKG_CMAKE_OPTS_TARGET="-DCMAKE_BUILD_TYPE=Release -DPARALLEL_RSP_BAKED_LIGHTNING=ON"

pre_configure_target() {
  export CFLAGS="${CFLAGS} -I$(get_build_dir mupen64plus-arch-core)/src/api -mno-outline-atomics"
  export CXXFLAGS="${CXXFLAGS} -I$(get_build_dir mupen64plus-arch-core)/src/api -mno-outline-atomics"
}

makeinstall_target() {
  mkdir -p ${INSTALL}/usr/local/lib/mupen64plus
  cp ${PKG_BUILD}/.${TARGET_NAME}/mupen64plus-rsp-parallel.so ${INSTALL}/usr/local/lib/mupen64plus/
  chmod 0644 ${INSTALL}/usr/local/lib/mupen64plus/mupen64plus-rsp-parallel.so
}
