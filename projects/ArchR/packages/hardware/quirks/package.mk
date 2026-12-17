# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2023 JELOS (https://github.com/JustEnoughLinuxOS)

PKG_NAME="quirks"
PKG_VERSION="2.1"
PKG_REV="17"
PKG_LICENSE="GPLv2"
PKG_SITE=""
PKG_URL=""
PKG_DEPENDS_TARGET="toolchain autostart"
PKG_LONGDESC="Quirks is a simple package that provides device quirks."
PKG_TOOLCHAIN="manual"

makeinstall_target() {
  mkdir -p ${INSTALL}/usr/lib/autostart/quirks/{platforms,devices}
  cp -r ${PKG_DIR}/devices/* ${INSTALL}/usr/lib/autostart/quirks/devices
  if [ -d "${PKG_DIR}/platforms/${DEVICE}" ]
  then
    cp -r ${PKG_DIR}/platforms/* ${INSTALL}/usr/lib/autostart/quirks/platforms
  fi
  chmod -R 0755 ${INSTALL}/usr/lib/autostart/quirks
  mkdir -p ${INSTALL}/etc/pacman.d/hooks
  cp ${PKG_DIR}/pacman-hooks/*.hook ${INSTALL}/etc/pacman.d/hooks
  # RK3562 (AISLPC): HDMI on the RK628 bridge. Picture and sound follow the
  # cable as on the factory firmware (built-in screen off while it is in).
  # Packaged, not in devices/RK3562/filesystem, so updates carry it.
  if [ "${DEVICE}" = "RK3562" ]
  then
    cp -PR ${PKG_DIR}/hdmi-rk3562/* ${INSTALL}/
    chmod 0755 ${INSTALL}/usr/bin/archr-hdmi-switch
    mkdir -p ${INSTALL}/usr/lib/systemd/system/sway.service.wants
    ln -sf ../archr-hdmi-switch.service ${INSTALL}/usr/lib/systemd/system/sway.service.wants/archr-hdmi-switch.service
  fi
}

post_install() {
  enable_service led-poweroff.service
  if [ "${DEVICE}" = "RK3566" ]
  then
    enable_service volume-fixup.service
  fi
}
