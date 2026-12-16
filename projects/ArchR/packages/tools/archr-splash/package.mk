# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2025 ArchR (https://github.com/archr-linux/Arch-R)

PKG_NAME="archr-splash"
PKG_VERSION="0abab9323e4dd5189f09de9cc15b0191cd7473bb"
PKG_SHA256="d4e22c0001b2161f0815086f281a4977c33c8e5e1b0b192ffcac5593c8f94ea8"
PKG_LICENSE="GPL"
PKG_SITE="https://arch-r.io"
PKG_URL="https://github.com/archr-linux/${PKG_NAME}/archive/${PKG_VERSION}.tar.gz"
PKG_DEPENDS_INIT="toolchain zstd"
PKG_DEPENDS_TARGET="toolchain zstd"
PKG_LONGDESC="ArcherOS boot screen: the Arrow Strike animation with the current boot step"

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
  # The player that runs at boot is the initramfs copy, built into the
  # kernel image: until linux is rebuilt it still opens odyssey-<width>.anim.
  # Same art box (16:9), so the old player shows the new art through these.
  for f in ${INSTALL}/usr/share/archr-splash/archeros-*.anim; do
    f=$(basename ${f})
    ln -sf ${f} ${INSTALL}/usr/share/archr-splash/odyssey-${f#archeros-}
  done
}
