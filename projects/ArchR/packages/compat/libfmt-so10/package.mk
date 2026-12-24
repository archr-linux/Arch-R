# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)

PKG_NAME="libfmt-so10"
PKG_VERSION="10.2.1"
PKG_SHA256="1250e4cc58bf06ee631567523f48848dc4596133e163f02615c97f78bab6c811"
PKG_ARCH="aarch64"
PKG_LICENSE="MIT"
PKG_SITE="https://github.com/fmtlib/fmt"
PKG_URL="${PKG_SITE}/archive/${PKG_VERSION}.tar.gz"
PKG_SOURCE_DIR="fmt-${PKG_VERSION}"
PKG_DEPENDS_TARGET="toolchain"
PKG_LONGDESC="libfmt.so.10 for 64-bit PortMaster ports built against fmt 10 (PvZ Portable). Shared library only, next to the system's libfmt.so.9."
PKG_TOOLCHAIN="manual"

# Ports built elsewhere link to fmt under its soname
# (PvZ Portable: "libfmt.so.10: cannot open shared object file").
make_target() {
  ${CXX} ${CXXFLAGS} -std=c++17 -fPIC -shared -DFMT_LIB_EXPORT \
    -I${PKG_BUILD}/include -Wl,-soname,libfmt.so.10 ${LDFLAGS} \
    ${PKG_BUILD}/src/format.cc ${PKG_BUILD}/src/os.cc -o libfmt.so.10.2.1
}

makeinstall_target() {
  mkdir -p ${INSTALL}/usr/lib ${INSTALL}/usr/share/licenses/${PKG_NAME}
  cp -a libfmt.so.10.2.1 ${INSTALL}/usr/lib/
  ln -sf libfmt.so.10.2.1 ${INSTALL}/usr/lib/libfmt.so.10
  cp -a ${PKG_BUILD}/LICENSE ${INSTALL}/usr/share/licenses/${PKG_NAME}/
}
