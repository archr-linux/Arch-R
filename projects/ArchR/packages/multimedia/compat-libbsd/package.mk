# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)

PKG_NAME="compat-libbsd"
PKG_VERSION="0.12.2"
PKG_SHA256="b88cc9163d0c652aaf39a99991d974ddba1c3a9711db8f1b5838af2a14731014"
PKG_ARCH="aarch64"
PKG_LICENSE="BSD"
PKG_SITE="https://libbsd.freedesktop.org/"
PKG_URL="https://libbsd.freedesktop.org/releases/libbsd-${PKG_VERSION}.tar.xz"
PKG_SOURCE_DIR="libbsd-${PKG_VERSION}"
PKG_DEPENDS_TARGET="toolchain compat-libmd"
PKG_LONGDESC="libbsd.so.0 (the Debian 13 and Arch version) for ports built on Debian or Arch (GTA:SA for dArkOSen links it). Library only, in /usr/lib/compat."
PKG_TOOLCHAIN="configure"
PKG_BUILD_FLAGS="+pic"
PKG_CONFIGURE_OPTS_TARGET="--disable-static --enable-shared"

# libmd comes from compat-libmd's own stage (it stays out of the sysroot).
pre_configure_target() {
  local md=$(get_build_dir compat-libmd)/.stage/usr
  [ -e "${md}/lib/libmd.so.0" ] || die "${PKG_NAME}: build compat-libmd first"
  export CPPFLAGS+=" -I${md}/include"
  export LDFLAGS+=" -L${md}/lib"
}

makeinstall_target() {
  make install DESTDIR=${PKG_BUILD}/.stage
  mkdir -p ${INSTALL}/usr/lib/compat
  cp -a ${PKG_BUILD}/.stage/usr/lib/libbsd.so.0* ${INSTALL}/usr/lib/compat/
  ln -sf compat/libbsd.so.0 ${INSTALL}/usr/lib/libbsd.so.0
}
