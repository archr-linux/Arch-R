# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)

PKG_NAME="compat-libmd"
PKG_VERSION="1.1.0"
PKG_SHA256="1bd6aa42275313af3141c7cf2e5b964e8b1fd488025caf2f971f43b00776b332"
PKG_ARCH="aarch64"
PKG_LICENSE="BSD"
PKG_SITE="https://www.hadrons.org/software/libmd/"
PKG_URL="https://archive.hadrons.org/software/libmd/libmd-${PKG_VERSION}.tar.xz"
PKG_SOURCE_DIR="libmd-${PKG_VERSION}"
PKG_DEPENDS_TARGET="toolchain"
PKG_LONGDESC="libmd.so.0 (the Debian 13 version) for ports built on Debian or Arch: libbsd.so.0 links it. Library only, in /usr/lib/compat."
PKG_TOOLCHAIN="configure"
PKG_BUILD_FLAGS="+pic"
PKG_CONFIGURE_OPTS_TARGET="--disable-static --enable-shared"

# Installed into a stage of its own, not the sysroot: compat-libbsd builds
# against it, and no other package should start linking libmd by chance.
makeinstall_target() {
  make install DESTDIR=${PKG_BUILD}/.stage
  rm -f ${PKG_BUILD}/.stage/usr/lib/*.la
  mkdir -p ${INSTALL}/usr/lib/compat
  cp -a ${PKG_BUILD}/.stage/usr/lib/libmd.so.0* ${INSTALL}/usr/lib/compat/
  # The link in the default path ships with the package, so it works
  # without a reboot; archr-compat-symlinks skips names that exist.
  ln -sf compat/libmd.so.0 ${INSTALL}/usr/lib/libmd.so.0
}
