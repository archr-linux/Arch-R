# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2023 JELOS (https://github.com/JustEnoughLinuxOS)

PKG_NAME="mali-bifrost"
PKG_REV="4"
PKG_LICENSE="GPL"
PKG_SITE="https://developer.arm.com/downloads/-/mali-drivers/bifrost-kernel"
PKG_LONGDESC="mali-bifrost: Linux drivers for Mali Bifrost GPUs"
PKG_TOOLCHAIN="manual"
PKG_IS_KERNEL_PKG="yes"
# The pacman name carries the Arm release (pkg-identity cuts the dirname at
# its first "-<digit>"): r54p3 on the RK3326 takes over r52p0's module.
PKG_REPLACES="mali-bifrost-r52p0"

case ${DEVICE} in
  RK3326)
  # Mali-G31 on the Bifrost release (BX304EG52, job manager, UK 11.46): it
  # pairs with the libmali g29p1 user blob of libmali-next. It takes optional
  # regulators by itself, so the RK3326 device patches that took devm_
  # regulator/clock (and made rmmod oops in power_control_term) are gone.
  PKG_VERSION="r54p3-02eac0"
  # Arm publishes no direct link for it: our unmodified mirror (GPLv2).
  PKG_URL="https://github.com/archr-linux/mali_kbase/releases/download/bifrost-${PKG_VERSION}/BX304EG52-SW-99002-${PKG_VERSION}.tar"
  PKG_PATCH_DIRS+=" r54p3"
  ;;
  RK3562)
  # Mali-G52 (Bifrost, job manager) on the same Arm release as the RK3326,
  # paired with libmali-next's g29p1 user blob. r54p3 takes optional
  # regulators and a NULL-terminated OPP list by itself; r54p3-7.3 adds the
  # Linux 7.3 API changes and the RK3562 clock handling (SCMI clk_mali).
  PKG_VERSION="r54p3-02eac0"
  PKG_URL="https://github.com/archr-linux/mali_kbase/releases/download/bifrost-${PKG_VERSION}/BX304EG52-SW-99002-${PKG_VERSION}.tar"
  PKG_PATCH_DIRS+=" r54p3 r54p3-7.3"
  ;;
  *)
  PKG_VERSION="422e192b7e3aa3140f34de34765b798817c1f749"
  PKG_URL="https://github.com/archr-linux/mali_kbase/archive/${PKG_VERSION}.tar.gz"
  ;;
esac

make_target() {
  # S922X is an actual Amlogic Meson SoC — it requires the meson platform
  # backend for correct GPU clock and power domain handling.
  # Rockchip devices use the devicetree backend which properly coordinates
  # with kernel power domain drivers during runtime PM suspend/resume cycles.
  case ${DEVICE} in
    S922X)
      MALI_PLATFORM="meson"
      ;;
    *)
      MALI_PLATFORM="devicetree"
      ;;
  esac

  kernel_make KDIR=$(kernel_path) -C ${PKG_BUILD} \
       CONFIG_MALI_MIDGARD=m CONFIG_MALI_PLATFORM_NAME=${MALI_PLATFORM} CONFIG_MALI_REAL_HW=y CONFIG_MALI_DEVFREQ=y CONFIG_MALI_GATOR_SUPPORT=y
}

makeinstall_target() {
  DRIVER_DIR=${PKG_BUILD}/product/kernel/drivers/gpu/arm/midgard

  mkdir -p ${INSTALL}/$(get_full_module_dir)/${PKG_NAME}
    cp ${DRIVER_DIR}/mali_kbase.ko ${INSTALL}/$(get_full_module_dir)/${PKG_NAME}
}
