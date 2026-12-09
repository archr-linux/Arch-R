# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)

PKG_NAME="compat-sndio"
PKG_VERSION="1.10.0"
PKG_SHA256="bebd3bfd01c50c9376cf3e7814b9379bed9e17d0393b5113b7eb7a3d0d038c54"
PKG_ARCH="aarch64"
PKG_LICENSE="ISC"
PKG_SITE="https://sndio.org/"
PKG_URL="https://sndio.org/sndio-${PKG_VERSION}.tar.gz"
PKG_SOURCE_DIR="sndio-${PKG_VERSION}"
PKG_DEPENDS_TARGET="toolchain alsa-lib"
PKG_LONGDESC="libsndio.so.7 for ports built on Debian or Arch (GTA:SA for dArkOSen and other SDL2 ports link it). The sndio package only goes into the toolchain's sysroot; this one ships the shared library in /usr/lib/compat."
PKG_BUILD_FLAGS="+pic"
PKG_TOOLCHAIN="manual"

make_target() {
  cd ${PKG_BUILD}
  # Its own configure (not autoconf): the cross tools go in as arguments.
  ./configure --prefix=/usr --enable-alsa \
    CC="${CC}" CFLAGS="${CFLAGS}" LDFLAGS="${LDFLAGS}" AR="${AR}"
  make -C libsndio
}

makeinstall_target() {
  mkdir -p ${INSTALL}/usr/lib/compat
  cp -a ${PKG_BUILD}/libsndio/libsndio.so.7* ${INSTALL}/usr/lib/compat/
  # In the default path with the package, so no reboot is needed.
  ln -sf compat/libsndio.so.7 ${INSTALL}/usr/lib/libsndio.so.7
}
