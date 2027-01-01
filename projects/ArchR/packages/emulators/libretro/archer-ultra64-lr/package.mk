# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2023 JELOS (https://github.com/JustEnoughLinuxOS)
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)

# Archer Ultra 64: ArcherOS's Nintendo 64 core, from mupen64plus-libretro-nx.
# Patch 002 is the tree of the private repository (N64-066 "wide", tag
# laboratorio/n64-066-wide, plus branch beta/ultra64): RSP HLE and GLideN64,
# drawn with Vulkan. Mali only (runemu.sh opens the standalone elsewhere).
# It sits beside mupen64plus_next (same upstream, mupen64plus-nx-lr) with
# its own file and core name, so neither changes the other's options.
PKG_NAME="archer-ultra64-lr"
PKG_VERSION="7c7f11061f29b2ccd5d0952e2373ae5b55cfea8f"
PKG_REV="2"
PKG_LICENSE="GPLv2"
PKG_SITE="https://github.com/libretro/mupen64plus-libretro-nx"
PKG_URL="${PKG_SITE}/archive/${PKG_VERSION}.tar.gz"
PKG_DEPENDS_TARGET="toolchain nasm:host glslang"
# hle54.cpp turns GLideN64's shaders into SPIR-V while the game runs.
PKG_PACMAN_DEPENDS="glslang"
PKG_LONGDESC="Archer Ultra 64: Nintendo 64 on Vulkan, from mupen64plus-libretro-nx"
PKG_TOOLCHAIN="make"
PKG_BUILD_FLAGS="-lto"

# GLideN64 is built for GLES3; hle54.cpp takes its calls.
if [ "${OPENGL_SUPPORT}" = "yes" ] && [ ! "${PREFER_GLES}" = "yes" ]; then
  PKG_DEPENDS_TARGET+=" ${OPENGL} glu libglvnd"
  PKG_MAKE_OPTS_TARGET+=" GL_LIB=\"-lGL\" GLES3=0"
elif [ "${OPENGLES_SUPPORT}" = yes ]; then
  PKG_DEPENDS_TARGET+=" ${OPENGLES}"
  PKG_MAKE_OPTS_TARGET+=" GL_LIB=\"-lGLESv2\" GLES3=1"
fi

# No Vulkan, no build. The paraLLEl RDP and RSP stay as core options.
if [ "${VULKAN_SUPPORT}" != "yes" ]; then
  echo "archer-ultra64-lr needs VULKAN_SUPPORT=yes" >&2
  exit 1
fi
PKG_DEPENDS_TARGET+=" ${VULKAN}"
PKG_MAKE_OPTS_TARGET+=" HAVE_PARALLEL_RSP=1 HAVE_PARALLEL_RDP=1"

pre_configure_target() {
  export CFLAGS="${CFLAGS} -DHAVE_UNISTD_H -Wno-error=incompatible-pointer-types"
  if [ "${ARCH}" = "aarch64" ]; then
    # This is only needed for armv8.2-a targets where we don't use this flag
    # as it prohibits the use of LSE-instructions, this is a package bug most likely
    export CXXFLAGS="${CXXFLAGS} -mno-outline-atomics"
  fi
  sed -e "s|^GIT_VERSION ?.*$|GIT_VERSION := \" ${PKG_VERSION:0:7}\"|" -i Makefile

  # Its own core name (patch 002): RetroArch keeps options and overrides per
  # core name (config/Archer Ultra 64/), apart from mupen64plus_next's. The
  # option keys keep their mupen64plus- prefix (CORE_NAME).
  case ${ARCH} in
    aarch64)
      PKG_MAKE_OPTS_TARGET+=" platform=${DEVICE}"
	;;
  esac
}

makeinstall_target() {
  mkdir -p ${INSTALL}/usr/lib/libretro ${INSTALL}/usr/config/retroarch
  cp mupen64plus_next_libretro.so ${INSTALL}/usr/lib/libretro/archer_ultra64_libretro.so
  # The options it was tuned and measured with (setsettings copies them
  # once, the user's own choices stay after that).
  cp "${PKG_DIR}/config/Archer Ultra 64.opt" "${INSTALL}/usr/config/retroarch/"
}
