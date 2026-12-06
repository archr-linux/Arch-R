# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)

PKG_NAME="arqgba-lr"
PKG_VERSION="ae35f3d81fdeb0d9f58a4a02906633db23724a70" # main, 2026-12-05 (the arq_gba name; v2.1.1 still builds armgba_libretro)
PKG_LICENSE="GPL-2.0"
PKG_SITE="https://github.com/Arqulation/arqGBA"
# A git clone: CMakeLists.txt always reads the arqulators submodule, which
# the GitHub archive leaves out.
PKG_URL="${PKG_SITE}.git"
PKG_DEPENDS_TARGET="toolchain"
PKG_LONGDESC="arqGBA: Game Boy Advance, Game Boy, Game Boy Color and Mega Duck libretro core with an ARM recompiler for low-power handhelds (armGBA's successor)"
PKG_TOOLCHAIN="cmake"
GET_HANDLER_SUPPORT="git"

PKG_CMAKE_OPTS_TARGET="-DCMAKE_BUILD_TYPE=Release -DARQ_GBA_JIT=ON -DARQ_GBA_SDL=OFF"

makeinstall_target() {
  mkdir -p ${INSTALL}/usr/lib/libretro
  cp ${PKG_BUILD}/.${TARGET_NAME}/arq_gba_libretro.so ${INSTALL}/usr/lib/libretro/
  cp ${PKG_BUILD}/libretro/arq_gba_libretro.info ${INSTALL}/usr/lib/libretro/
}
