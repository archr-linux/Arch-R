# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)

PKG_NAME="compat-libmpc3"
PKG_VERSION="1.3.1"
PKG_SHA256="ab642492f5cf882b74aa0cb730cd410a81edcdbec895183ce930e706c1c759b8"
PKG_ARCH="aarch64"
PKG_LICENSE="LGPL"
PKG_SITE="https://www.multiprecision.org"
PKG_URL="https://mirrors.kernel.org/gnu/mpc/mpc-${PKG_VERSION}.tar.gz"
PKG_SOURCE_DIR="mpc-${PKG_VERSION}"
PKG_DEPENDS_TARGET="toolchain gmp compat-libmpfr6"
PKG_LONGDESC="libmpc.so.3 for ports that bring their own gcc (Render96ex's cc1). Library only, in /usr/lib/compat."
PKG_TOOLCHAIN="configure"
PKG_BUILD_FLAGS="+pic"

# mpfr comes from compat-libmpfr6's own stage (it stays out of the sysroot).
pre_configure_target() {
  local mpfr=$(get_build_dir compat-libmpfr6)/.stage/usr
  [ -e "${mpfr}/lib/libmpfr.so.6" ] || die "${PKG_NAME}: build compat-libmpfr6 first"
  PKG_CONFIGURE_OPTS_TARGET="--disable-static --enable-shared --with-mpfr=${mpfr}"
}

makeinstall_target() {
  make install DESTDIR=${PKG_BUILD}/.stage
  mkdir -p ${INSTALL}/usr/lib/compat
  cp -a ${PKG_BUILD}/.stage/usr/lib/libmpc.so.3* ${INSTALL}/usr/lib/compat/
  ln -sf compat/libmpc.so.3 ${INSTALL}/usr/lib/libmpc.so.3
}
