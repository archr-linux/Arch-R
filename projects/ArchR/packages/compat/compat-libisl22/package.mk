# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)

PKG_NAME="compat-libisl22"
PKG_VERSION="0.22.1"
PKG_SHA256="28658ce0f0bdb95b51fd2eb15df24211c53284f6ca2ac5e897acc3169e55b60f"
PKG_ARCH="aarch64"
PKG_LICENSE="MIT"
PKG_SITE="https://libisl.sourceforge.io/"
PKG_URL="https://libisl.sourceforge.io/isl-${PKG_VERSION}.tar.xz"
PKG_SOURCE_DIR="isl-${PKG_VERSION}"
PKG_DEPENDS_TARGET="toolchain gmp"
PKG_LONGDESC="libisl.so.22 (the Ubuntu 20.04 version) for ports that bring a gcc built there: Render96ex runs its own cc1 to extract the game's assets. Library only, in /usr/lib/compat."
PKG_TOOLCHAIN="configure"
PKG_BUILD_FLAGS="+pic"
PKG_CONFIGURE_OPTS_TARGET="--disable-static --enable-shared --with-int=gmp --with-gmp-prefix=${SYSROOT_PREFIX}/usr"

makeinstall_target() {
  make install DESTDIR=${PKG_BUILD}/.stage
  mkdir -p ${INSTALL}/usr/lib/compat
  cp -a ${PKG_BUILD}/.stage/usr/lib/libisl.so.22 ${PKG_BUILD}/.stage/usr/lib/libisl.so.22.0.1 ${INSTALL}/usr/lib/compat/
  ln -sf compat/libisl.so.22 ${INSTALL}/usr/lib/libisl.so.22
}
