# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)

PKG_NAME="armgba-lr"
PKG_VERSION="b1c4a69c99797d93f0f96901b69b9fd7bf7917c3" # v1.5
PKG_LICENSE="GPL-2.0"
PKG_SITE="https://github.com/ratherDashing/armGBA"
PKG_URL="${PKG_SITE}.git"
PKG_DEPENDS_TARGET="toolchain"
PKG_LONGDESC="armGBA: Game Boy Advance, Game Boy and Game Boy Color libretro core with an ARM recompiler for low-power handhelds"
PKG_TOOLCHAIN="cmake"
GET_HANDLER_SUPPORT="git"

# Only the libretro core: the SDL app (ARMGBA_SDL) needs the armulators
# submodule and is not used here.
PKG_CMAKE_OPTS_TARGET="-DCMAKE_BUILD_TYPE=Release -DARMGBA_JIT=ON -DARMGBA_SDL=OFF"

makeinstall_target() {
  mkdir -p ${INSTALL}/usr/lib/libretro
  cp ${PKG_BUILD}/.${TARGET_NAME}/armgba_libretro.so ${INSTALL}/usr/lib/libretro/
  cp ${PKG_BUILD}/libretro/armgba_libretro.info ${INSTALL}/usr/lib/libretro/
}
