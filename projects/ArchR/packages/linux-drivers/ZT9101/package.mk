# SPDX-License-Identifier: GPL-2.0-or-later

PKG_NAME="ZT9101"
PKG_REV="1"
PKG_VERSION="ffcda8d3aa5680038c8c9840784a6db8da9fc2ba"
PKG_SHA256="caae1055a57b3a075d1d01c43f3cb84ede5cba884ac2f9e12e19687ac102f298"
# The driver declares GPL. nic/utility/zt_pt.h restricts use to ZTop chips
# and imposes additional conditions on binaries. ArchR includes the XV20
# firmware by project decision. Upstream states no firmware-specific license.
PKG_LICENSE="GPL-2.0-or-later BSD-3-Clause custom"
PKG_SITE="https://github.com/yjun123/ZT9101_vendor_linux_driver"
PKG_URL="${PKG_SITE}/archive/${PKG_VERSION}.tar.gz"
PKG_LONGDESC="ZTop ZT9101 XV20 USB Wi-Fi driver and firmware"
PKG_TOOLCHAIN="manual"
PKG_IS_KERNEL_PKG="yes"

# Review nic/utility/zt_pt.h and the firmware redistribution terms before release.
ZT_VERSION="1.2.1800.20241115"

make_target() {
  local src="${PKG_BUILD}/ZT9101_android_V${ZT_VERSION}"
  # 350b:9101 uses the XV20 firmware. Do not claim XV30 devices.
  kernel_make -C "$(kernel_path)" M="${src}" WDRV_DIR="${src}" \
    CONFIG_DRIVER_VER="${ZT_VERSION}" CONFIG_ZT9101XV30_SUPPORT=n modules
}

makeinstall_target() {
  local src="${PKG_BUILD}/ZT9101_android_V${ZT_VERSION}"
  local fw="${INSTALL}/$(get_full_firmware_dir)/zt9101"
  install -Dm644 "${src}/zt9101_ztopmac_usb.ko" \
    "${INSTALL}/$(get_full_module_dir)/kernel/drivers/net/wireless/zt9101_ztopmac_usb.ko"
  install -Dm644 "${src}/fw/ZT9101_fw_c1ab8ba.bin" "${fw}/ZT9101_fw_c1ab8ba.bin"
  install -m644 "${src}/wifi.cfg" "${fw}/wifi.cfg"
}
