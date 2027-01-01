# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2025 ArchR (https://github.com/archr-linux/Arch-R)

PKG_NAME="archr-splash"
PKG_VERSION="83991e73321e26ffcf523c79738b3d800365ba9b"
PKG_SHA256="e17759d5ac6a828fd91bcbfa854d9bf4148cb89796dea0c3d0b8b97321fe2cbb"
PKG_LICENSE="GPL"
PKG_SITE="https://arch-r.io"
PKG_URL="https://github.com/archr-linux/${PKG_NAME}/archive/${PKG_VERSION}.tar.gz"
PKG_DEPENDS_INIT="toolchain zstd"
PKG_DEPENDS_TARGET="toolchain zstd"
PKG_LONGDESC="ArcherOS boot screen (the Arrow Strike animation with the current boot step) and charging screen"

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
  # The charging screen (archr-charge-boot runs it when only the charger
  # turned the console on) and its art, one file per art size. Not in the
  # initramfs: it runs from the system.
  cp archr-charge ${INSTALL}/usr/bin/
  cp assets/charge-*.chg ${INSTALL}/usr/share/archr-splash/
  # The player that runs at boot is the initramfs copy, built into the
  # kernel image: until linux is rebuilt it still opens odyssey-<width>.anim.
  # Same art box (16:9), so the old player shows the new art through these.
  # The 4:3 art (archeros-<w>x<h>.anim) is only read by the new player.
  for f in ${INSTALL}/usr/share/archr-splash/archeros-*.anim; do
    f=$(basename ${f})
    case ${f} in *x*.anim) continue ;; esac
    ln -sf ${f} ${INSTALL}/usr/share/archr-splash/odyssey-${f#archeros-}
  done
}
