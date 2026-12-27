# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2021-present Shanti Gilbert (https://github.com/shantigilbert)
# Copyright (C) 2022-present JELOS (https://github.com/JustEnoughLinuxOS)

# ArcherFly: Flycast v2.7 with the ArcherOS speed work (Davcast's
# improvements ported, threaded sound made deterministic, the SDK wait loop
# skipped exactly, frame pacing on the host clock). Beta, next to flycast-sa:
# measured on the RK3326 at 93-97 % of a Dreamcast's speed with a P95 frame
# time of 37-43 ms in Crazy Taxi 2, Demolish Fist and Faster Than Speed.
# The patches come from archr-linux/flycast-archr, branch archeros/2.7.
# Rev 2: Dreamcast triggers on L1/R1 on pads with digital L2/R2 (035),
# Naomi/Atomiswave ROM and BIOS files found loose or in other archives (036),
# SDK wait loop skip across timeslice ends without events (037).

PKG_NAME="archerfly"
PKG_VERSION="5aa091fde632fb332c8d8c34e280d62dc951954c" # Flycast v2.7
PKG_REV="2"
PKG_LICENSE="GPLv2"
PKG_SITE="https://github.com/flyinghead/flycast"
PKG_URL="${PKG_SITE}.git"
PKG_DEPENDS_TARGET="toolchain alsa SDL2 libzip zip curl miniupnpc lua54 libao libpng"
PKG_LONGDESC="ArcherFly, the ArcherOS build of Flycast, a Sega Dreamcast, Naomi and Atomiswave emulator"
PKG_TOOLCHAIN="cmake"
PKG_PATCH_DIRS+="${DEVICE}"

if [ "${OPENGL_SUPPORT}" = "yes" ] && [ ! "${PREFER_GLES}" = "yes" ]; then
  PKG_DEPENDS_TARGET+=" ${OPENGL} glu libglvnd"
  PKG_CMAKE_OPTS_TARGET+="  -DUSE_OPENGL=ON -DUSE_GLES=OFF"

elif [ "${OPENGLES_SUPPORT}" = yes ]; then
  PKG_DEPENDS_TARGET+=" ${OPENGLES}"
  PKG_CMAKE_OPTS_TARGET+=" -DUSE_GLES=ON"
fi

if [ "${VULKAN_SUPPORT}" = "yes" ]; then
  PKG_DEPENDS_TARGET+=" ${VULKAN}"
  PKG_CMAKE_OPTS_TARGET+=" -DUSE_VULKAN=ON"
  # Vulkan is the default (start_archerfly.sh), GL without a Vulkan driver.
  GRENDERER="4"
else
  PKG_CMAKE_OPTS_TARGET+=" -DUSE_VULKAN=OFF"
  GRENDERER="0"
fi

pre_configure_target() {
  export CXXFLAGS="${CXXFLAGS} -Wno-error=array-bounds"
  PKG_CMAKE_OPTS_TARGET+=" -DUSE_OPENMP=ON"
}

makeinstall_target() {
  mkdir -p ${INSTALL}/usr/bin
  mkdir -p ${INSTALL}/usr/config/archerfly
  cp ${PKG_BUILD}/.${TARGET_NAME}/flycast ${INSTALL}/usr/bin/archerfly
  cp ${PKG_DIR}/scripts/* ${INSTALL}/usr/bin
  cp -rH ${PKG_DIR}/config/${DEVICE}/* ${INSTALL}/usr/config/archerfly
  cp -rf ${PKG_DIR}/config/archerfly.gptk ${INSTALL}/usr/config/archerfly
  cp -rf ${PKG_DIR}/config/SDL_Keyboard.cfg ${INSTALL}/usr/config/archerfly/mappings

  chmod +x ${INSTALL}/usr/bin/*
}

post_install() {
  sed -e "s/@GRENDERER@/${GRENDERER}/g" -i ${INSTALL}/usr/bin/start_archerfly.sh
}
