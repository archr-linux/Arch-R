# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2023 JELOS (https://github.com/JustEnoughLinuxOS)
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)

# Archer Ultra 64: ArcherOS's Nintendo 64 core, mupen64plus-libretro-nx with
# the ArcherOS patches (002: core, paraLLEl RSP and RDP, libretro and
# GLideN64), on Vulkan with the paraLLEl RDP and RSP by default. It sits
# beside mupen64plus_next (same upstream, the mupen64plus-nx-lr package)
# with its own file and core name, so neither changes the other's options.
PKG_NAME="archer-ultra64-lr"
PKG_VERSION="7c7f11061f29b2ccd5d0952e2373ae5b55cfea8f"
PKG_REV="1"
PKG_LICENSE="GPLv2"
PKG_SITE="https://github.com/libretro/mupen64plus-libretro-nx"
PKG_URL="${PKG_SITE}/archive/${PKG_VERSION}.tar.gz"
PKG_DEPENDS_TARGET="toolchain nasm:host"
PKG_LONGDESC="Archer Ultra 64: Nintendo 64 on Vulkan (paraLLEl RDP and RSP), from mupen64plus-libretro-nx"
PKG_TOOLCHAIN="make"
PKG_BUILD_FLAGS="-lto"

# GLES3 stays for the GLideN64/HLE fallback the core options can pick.
if [ "${OPENGL_SUPPORT}" = "yes" ] && [ ! "${PREFER_GLES}" = "yes" ]; then
  PKG_DEPENDS_TARGET+=" ${OPENGL} glu libglvnd"
  PKG_MAKE_OPTS_TARGET+=" GL_LIB=\"-lGL\" GLES3=0"
elif [ "${OPENGLES_SUPPORT}" = yes ]; then
  PKG_DEPENDS_TARGET+=" ${OPENGLES}"
  PKG_MAKE_OPTS_TARGET+=" GL_LIB=\"-lGLESv2\" GLES3=1"
fi

# The paraLLEl RDP and RSP are the point of this core: no Vulkan, no build.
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
  for SOURCE in ${PKG_BUILD}/mupen64plus-rsp-paraLLEl/rsp_disasm.cpp ${PKG_BUILD}/mupen64plus-rsp-paraLLEl/rsp_disasm.hpp
  do
    sed -i '/include <string>/a #include <cstdint>' ${SOURCE}
  done
  sed -e "s|^GIT_VERSION ?.*$|GIT_VERSION := \" ${PKG_VERSION:0:7}\"|" -i Makefile
  sed -i 's/\-O[23]/-Ofast/' ${PKG_BUILD}/Makefile

  # Its own core name: RetroArch keeps options and overrides per core name
  # (config/Archer Ultra 64/), apart from mupen64plus_next's. The option
  # keys keep their mupen64plus- prefix (CORE_NAME), which the patches use.
  sed -i 's|info->library_name = "Mupen64Plus-Next";|info->library_name = "Archer Ultra 64";|' \
    ${PKG_BUILD}/libretro/libretro.c
  grep -q 'info->library_name = "Archer Ultra 64";' ${PKG_BUILD}/libretro/libretro.c || {
    echo "archer-ultra64-lr: library_name not set" >&2
    exit 1
  }

  case ${ARCH} in
    aarch64)
      PKG_MAKE_OPTS_TARGET+=" platform=${DEVICE}"
	;;
  esac
}

makeinstall_target() {
  mkdir -p ${INSTALL}/usr/lib/libretro ${INSTALL}/usr/config/retroarch
  cp mupen64plus_next_libretro.so ${INSTALL}/usr/lib/libretro/archer_ultra64_libretro.so
  # The core's defaults for a first start: paraLLEl RDP and RSP (setsettings
  # copies it once, the user's own choices stay after that).
  cp "${PKG_DIR}/config/Archer Ultra 64.opt" "${INSTALL}/usr/config/retroarch/"
}
