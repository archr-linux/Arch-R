# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2018-present Team LibreELEC (https://libreelec.tv)

PKG_NAME="shared-mime-info"
PKG_VERSION="2.4"
PKG_REV="2"
PKG_LICENSE="GPL-2.0-only"
PKG_SITE="https://freedesktop.org/wiki/Software/shared-mime-info/"
PKG_URL="https://gitlab.freedesktop.org/xdg/${PKG_NAME}/-/archive/${PKG_VERSION}/${PKG_NAME}-${PKG_VERSION}.tar.bz2"
PKG_DEPENDS_HOST="toolchain:host glib:host libxml2:host gettext:host itstool:host"
PKG_DEPENDS_TARGET="toolchain glib libxml2 gettext shared-mime-info:host"
PKG_LONGDESC="The shared-mime-info package contains the core database of common types."
PKG_BUILD_FLAGS="-parallel"

configure_package() {
  # Sway Support
  if [ ! "${WINDOWMANAGER}" = "sway" ]; then
    PKG_BUILD_FLAGS+=" -sysroot"
  fi
}

PKG_MESON_OPTS_HOST="-Dupdate-mimedb=false"
PKG_MESON_OPTS_TARGET="-Dupdate-mimedb=false"

post_makeinstall_target() {
  mkdir -p ${SYSROOT_PREFIX}/usr/lib/pkgconfig
    cp shared-mime-info.pc ${SYSROOT_PREFIX}/usr/lib/pkgconfig

  # Create /usr/share/mime/mime.cache. This was done only for a window manager
  # called "sway"; ours is "swaywm-env", and without the file GTK recognizes no
  # picture, not even a PNG. The folders with one file per type only hold their
  # descriptions.
  ${TOOLCHAIN}/bin/update-mime-database ${INSTALL}/usr/share/mime
  [ -s ${INSTALL}/usr/share/mime/mime.cache ] || die "shared-mime-info: no mime.cache"
  find ${INSTALL}/usr/share/mime -mindepth 1 -maxdepth 1 -type d ! -name packages -exec rm -r {} +
}
