# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)

PKG_NAME="dsperate-arch"
PKG_VERSION="61539c5d92c60f3eafb30bf36d1a8e9927fddba4" # v4.4.2
PKG_REV="1"
PKG_LICENSE="GPLv3"
PKG_SITE="https://github.com/beebono/DSperate"
PKG_URL="${PKG_SITE}.git"
PKG_GIT_CLONE_BRANCH="main"
PKG_DEPENDS_TARGET="toolchain SDL2"
PKG_LONGDESC="DSperate: Nintendo DS and DSi emulator with DraStic's recompiler and NEON techniques, layouts, picture-in-picture and local wireless"
PKG_TOOLCHAIN="cmake"

if [ "${VULKAN_SUPPORT}" = "yes" ]; then
  PKG_DEPENDS_TARGET+=" ${VULKAN}"
fi

# The committed PGO profiles only match the upstream compilers; ours is
# another GCC, so the recompiler and kernels are tuned by -mcpu alone.
case ${DEVICE} in
  RK3326) DSPERATE_CPU="cortex-a35" ;;
  RK3562|RK3566|H700) DSPERATE_CPU="cortex-a53" ;;
  *) DSPERATE_CPU="" ;;
esac

pre_configure_target() {
  PKG_CMAKE_OPTS_TARGET+=" -DCMAKE_BUILD_TYPE=Release \
                           -DDSPERATE_TESTS=OFF \
                           -DDSPERATE_HEADLESS=ON \
                           -DDSPERATE_SDL=ON \
                           -DDSPERATE_WAYLAND=ON \
                           -DDSPERATE_JIT=ON \
                           -DDSPERATE_NEON=ON \
                           -DDSPERATE_CHEEVOS=ON \
                           -DDSPERATE_NET=ON \
                           -DDSPERATE_PGO=OFF"
  if [ -n "${DSPERATE_CPU}" ]; then
    PKG_CMAKE_OPTS_TARGET+=" -DDSPERATE_TUNE=-mcpu=${DSPERATE_CPU}"
  fi
}

makeinstall_target() {
  mkdir -p ${INSTALL}/usr/bin
  cp -f $(find ${PKG_BUILD}/.${TARGET_NAME} -type f -name dsperate -perm -u+x | head -n1) ${INSTALL}/usr/bin/dsperate
  cp -f $(find ${PKG_BUILD}/.${TARGET_NAME} -type f -name dsperate-headless -perm -u+x | head -n1) ${INSTALL}/usr/bin/dsperate-headless
  cp -f ${PKG_DIR}/scripts/start_dsperate.sh ${INSTALL}/usr/bin/
  chmod 0755 ${INSTALL}/usr/bin/dsperate ${INSTALL}/usr/bin/dsperate-headless ${INSTALL}/usr/bin/start_dsperate.sh

  mkdir -p ${INSTALL}/usr/config/dsperate
  cp -f ${PKG_DIR}/config/dsperate.ini ${INSTALL}/usr/config/dsperate/
}
