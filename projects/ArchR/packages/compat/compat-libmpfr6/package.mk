# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)

PKG_NAME="compat-libmpfr6"
PKG_VERSION="4.2.2"
PKG_SHA256="b67ba0383ef7e8a8563734e2e889ef5ec3c3b898a01d00fa0a6869ad81c6ce01"
PKG_ARCH="aarch64"
PKG_LICENSE="LGPL"
PKG_SITE="http://www.mpfr.org/"
PKG_URL="https://mirrors.kernel.org/gnu/mpfr/mpfr-${PKG_VERSION}.tar.xz"
PKG_SOURCE_DIR="mpfr-${PKG_VERSION}"
PKG_DEPENDS_TARGET="toolchain gmp"
PKG_LONGDESC="libmpfr.so.6 for ports that bring their own gcc (Render96ex's cc1). Library only, in /usr/lib/compat; the system's mpfr stays static."
PKG_TOOLCHAIN="configure"
PKG_BUILD_FLAGS="+pic"
PKG_CONFIGURE_OPTS_TARGET="--disable-static --enable-shared"

# A stage of its own, not the sysroot: compat-libmpc3 builds against it, and
# the toolchain's static mpfr stays the one other packages see.
makeinstall_target() {
  make install DESTDIR=${PKG_BUILD}/.stage
  rm -f ${PKG_BUILD}/.stage/usr/lib/*.la
  mkdir -p ${INSTALL}/usr/lib/compat
  cp -a ${PKG_BUILD}/.stage/usr/lib/libmpfr.so.6* ${INSTALL}/usr/lib/compat/
  ln -sf compat/libmpfr.so.6 ${INSTALL}/usr/lib/libmpfr.so.6
}
