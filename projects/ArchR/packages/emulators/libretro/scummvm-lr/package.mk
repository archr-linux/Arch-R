################################################################################
#      This file is part of OpenELEC - http://www.openelec.tv
#      Copyright (C) 2009-2012 Stephan Raue (stephan@openelec.tv)
#      Copyright (C) 2023 JELOS (https://github.com/JustEnoughLinuxOS)
#
#  This Program is free software; you can redistribute it and/or modify
#  it under the terms of the GNU General Public License as published by
#  the Free Software Foundation; either version 2, or (at your option)
#  any later version.
#
#  This Program is distributed in the hope that it will be useful,
#  but WITHOUT ANY WARRANTY; without even the implied warranty of
#  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
#  GNU General Public License for more details.
#
#  You should have received a copy of the GNU General Public License
#  along with OpenELEC.tv; see the file COPYING.  If not, write to
#  the Free Software Foundation, 51 Franklin Street, Suite 500, Boston, MA 02110, USA.
#  http://www.gnu.org/copyleft/gpl.html
################################################################################

PKG_NAME="scummvm-lr"
PKG_VERSION="9d31b31c179fd4a43f7cfc383a3435a9070c6aa8"
PKG_REV="2"
PKG_LICENSE="GPLv2"
PKG_SITE="https://github.com/libretro/scummvm"
PKG_URL="${PKG_SITE}.git"
PKG_DEPENDS_TARGET="toolchain"
PKG_LONGDESC="ScummVM with libretro backend."

PKG_TOOLCHAIN="make"
PKG_BUILD_FLAGS="-lto"
PKG_MAKE_OPTS_TARGET="DEBUG_ALLOW_DIRTY_SUBMODULES=1"

pre_make_target() {
  CXXFLAGS+=" -DHAVE_POSIX_MEMALIGN=1"
  cd ${PKG_BUILD}/backends/platform/libretro
  # libco on AArch64 keeps d8-d15 across co_switch. libretro-common is
  # fetched by the backend's own script, not unpacked with the sources, so
  # fetch it here, patch it, and tell make to keep it as it is.
  sh scripts/configure_submodules.sh https://github.com/libretro/libretro-common \
    70ed90c42ddea828f53dd1b984c6443ddb39dbd6 \
    ${PKG_BUILD}/backends/platform/libretro/deps 0 libretro-common
  patch -d ${PKG_BUILD} -p1 <${PKG_DIR}/libco/090-libco-aarch64-preserve-d8-d15.patch
}

makeinstall_target() {
  mkdir -p ${INSTALL}/usr/lib/libretro
  cp scummvm_libretro.so ${INSTALL}/usr/lib/libretro/
}
