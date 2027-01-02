# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2027-present ArchR (https://github.com/archr-linux/Arch-R)

PKG_NAME="compat-port-sdl"
PKG_VERSION="1.0"
PKG_REV="1"
PKG_LICENSE="GPL-2.0"
PKG_DEPENDS_TARGET="toolchain"
PKG_LONGDESC="Gives the system's SDL to ports that bring one without Wayland (SDL_DYNAMIC_API, set by runemu.sh). 64 and 32 bits: built for arm too, installed to /usr/lib32 by the aarch64 package."
PKG_TOOLCHAIN="manual"

make_target() {
  ${CC} ${CFLAGS} -Wall -Werror -fPIC -shared ${LDFLAGS} -o port-sdl.so ${PKG_DIR}/sources/port-sdl.c -ldl
}

# arm: kept out of the arm image's /usr/lib (lib32 copies that whole tree;
# this package owns the file). aarch64: ship the arm build in /usr/lib32.
makeinstall_target() {
  case ${TARGET_ARCH} in
    arm)
      mkdir -p ${INSTALL}/usr/lib-port-sdl32
      cp port-sdl.so ${INSTALL}/usr/lib-port-sdl32/
      ;;
    aarch64)
      arm="${ROOT}/build.${DISTRO}-${DEVICE}.arm/install_pkg/${PKG_NAME}-${PKG_VERSION}"
      [ -f "${arm}/usr/lib-port-sdl32/port-sdl.so" ] || die "${PKG_NAME}: build it for ARCH=arm first"
      mkdir -p ${INSTALL}/usr/lib/archr ${INSTALL}/usr/lib32/archr
      cp port-sdl.so ${INSTALL}/usr/lib/archr/
      cp ${arm}/usr/lib-port-sdl32/port-sdl.so ${INSTALL}/usr/lib32/archr/
      ;;
  esac
}
