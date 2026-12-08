# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2025 ArchR (https://github.com/archr-linux/Arch-R)

PKG_NAME="archr-splash"
PKG_VERSION="380b392e48edc44acb0420c1e64bd14f59ebacb9"
PKG_SHA256="a71f1391f91fa0dff77af69a1c6247aa5fba85ba4bb8f94787b94d5212b5e262"
PKG_LICENSE="GPL"
PKG_SITE="https://arch-r.io"
PKG_URL="https://github.com/archr-linux/${PKG_NAME}/archive/${PKG_VERSION}.tar.gz"
PKG_DEPENDS_INIT="toolchain zstd"
PKG_DEPENDS_TARGET="toolchain zstd"
PKG_LONGDESC="Arch R boot screen: the Pixel Odyssey animation with the current boot step"

# The initramfs starts the player (/usr/bin/archr-splash); the animations
# stay on the system partition (/usr/share/archr-splash), read from
# /sysroot once it is mounted, so the initramfs does not grow.
makeinstall_init() {
  mkdir -p ${INSTALL}/usr/bin
  cp archr-splash ${INSTALL}/usr/bin/
}

makeinstall_target() {
  mkdir -p ${INSTALL}/usr/bin ${INSTALL}/usr/share/archr-splash
  cp archr-splash ${INSTALL}/usr/bin/
  cp assets/*.anim ${INSTALL}/usr/share/archr-splash/
}
