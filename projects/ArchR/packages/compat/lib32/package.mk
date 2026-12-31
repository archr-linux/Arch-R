# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2021-present 351ELEC (https://github.com/351ELEC)

PKG_NAME="lib32"
PKG_VERSION="1.0"
PKG_REV="10"
PKG_ARCH="aarch64"
PKG_LICENSE="GPLv2"
PKG_DEPENDS_TARGET="toolchain retroarch SDL2 libsndfile libmodplug"
PKG_LONGDESC="ARM 32bit bundle for aarch64"
PKG_TOOLCHAIN="manual"
PKG_BUILD_FLAGS="-strip"

makeinstall_target() {
  case ${TARGET_ARCH} in
    aarch64)
      LIBARCH="arm"
      LDSO="ld-linux-armhf.so.3"
      ;;
  esac

  cd ${PKG_BUILD}
  LIBROOT="${ROOT}/build.${DISTRO}-${DEVICE}.${LIBARCH}/image/system/"
  mkdir -p ${INSTALL}/usr/lib32
  rsync -al ${LIBROOT}/usr/lib/* ${INSTALL}/usr/lib32 >/dev/null 2>&1
  rsync -al ${LIBROOT}/usr/lib32/* ${INSTALL}/usr/lib32 >/dev/null 2>&1
  # A libtool leftover of the arm gcc install (libasan.so.8.0.0T, #117).
  rm -f ${INSTALL}/usr/lib32/*.so.*T
  mkdir -p ${INSTALL}/usr/lib
  ln -s /usr/lib32/${LDSO} ${INSTALL}/usr/lib/${LDSO}

  mkdir -p "${INSTALL}/etc/ld.so.conf.d"
  echo "/usr/lib32" > "${INSTALL}/etc/ld.so.conf.d/${LIBARCH}-lib32.conf"

  mkdir -p ${INSTALL}/usr/bin
  cp ${LIBROOT}/usr/bin/ldd ${INSTALL}/usr/bin/ldd32

  # panvk for 32-bit programs: the arm image's manifest already says
  # /usr/lib32 and library_arch 32 (Demon's Souls and God of War Collection,
  # Vita ports, found no Vulkan driver under panfrost). gpudriver masks
  # panfrost_icd.*.json under libmali.
  for icd in "${LIBROOT}"/usr/share/vulkan/icd.d/panfrost_icd.*.json; do
    [ -f "${icd}" ] && grep -q '"/usr/lib32/libvulkan_panfrost.so"' "${icd}" &&
      [ -e "${INSTALL}/usr/lib32/libvulkan_panfrost.so" ] || continue
    mkdir -p "${INSTALL}/usr/share/vulkan/icd.d"
    cp "${icd}" "${INSTALL}/usr/share/vulkan/icd.d/"
  done
}
