# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)

PKG_NAME="tinyxml2-so10"
PKG_VERSION="10.0.0"
PKG_SHA256="3bdf15128ba16686e69bce256cc468e76c7b94ff2c7f391cc5ec09e40bff3839"
PKG_ARCH="aarch64"
PKG_LICENSE="zlib"
PKG_SITE="https://github.com/leethomason/tinyxml2"
PKG_URL="${PKG_SITE}/archive/${PKG_VERSION}.tar.gz"
PKG_SOURCE_DIR="tinyxml2-${PKG_VERSION}"
PKG_DEPENDS_TARGET="toolchain"
PKG_LONGDESC="libtinyxml2.so.10 for 64-bit PortMaster ports built on Arch or Debian (Ship of Harkinian HD). Shared library only; the system's own tinyxml2 is a static build."
PKG_TOOLCHAIN="manual"

# Ports built elsewhere link to the shared library under its soname
# (Ship of Harkinian: "libtinyxml2.so.10: cannot open shared object file").
make_target() {
  ${CXX} ${CXXFLAGS} -fPIC -shared -Wl,-soname,libtinyxml2.so.10 ${LDFLAGS} \
    ${PKG_BUILD}/tinyxml2.cpp -o libtinyxml2.so.10.0.0
}

makeinstall_target() {
  mkdir -p ${INSTALL}/usr/lib
  cp -a libtinyxml2.so.10.0.0 ${INSTALL}/usr/lib/
  ln -sf libtinyxml2.so.10.0.0 ${INSTALL}/usr/lib/libtinyxml2.so.10
}
