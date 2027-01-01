# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2021-present Shanti Gilbert (https://github.com/shantigilbert)
# Copyright (C) 2022-present JELOS (https://github.com/JustEnoughLinuxOS)

# ArcherFly: Flycast v2.7 on andr36oid's Cortex-A35 work (faster SH4 and
# ARM7 translators, sound synthesis, wait loop skip, Mali paths; GPL-2.0,
# github.com/andr36oid/flycast 5cb7eeb, patches 0001-0017 by itskenny0) with
# the ArcherOS work on top: threaded sound made deterministic, the wait loop
# skip made exact, frame pacing on the host clock, Naomi files found in
# more places, L1/R1 triggers. The default since 20261228.84; flycast-sa stays. Crazy Taxi 2 in a
# race at 640x480: 95-99 % of a Dreamcast's speed (rev 2: 79-84 %,
# andr36oid's own build: 88-92 %), emulated state identical to rev 2.
# The patches come from archr-linux/flycast-archr, branch
# archeros/2.7-andr36oid.
# RK3562 (Cortex-A53, Mali-G52): the same A35 options (ARMv8.0 code
# generation and opt-in Vulkan paths, nothing tied to the A35 or the G31),
# scheduled for the A53 (patches/RK3562); config/RK3562 is RK3326's, as
# in flycast-sa.

PKG_NAME="archerfly"
PKG_VERSION="5aa091fde632fb332c8d8c34e280d62dc951954c" # Flycast v2.7
PKG_REV="5"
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
  # andr36oid's Cortex-A35 build (the options of its andr36oid/build.sh
  # but the sound worker: ArcherFly runs its own deterministic sound thread)
  PKG_CMAKE_OPTS_TARGET+=" -DFLYCAST_A35=ON -DFLYCAST_A35_FIGHT_JIT=ON -DFLYCAST_A35_TA_WORKER=ON \
                          -DFLYCAST_A35_MALI=ON -DFLYCAST_A35_REGISTER_CYCLES=ON"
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
