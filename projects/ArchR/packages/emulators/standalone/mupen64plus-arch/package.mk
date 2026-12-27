# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2009-2016 Stephan Raue (stephan@openelec.tv)
# Copyright (C) 2019-present Team LibreELEC (https://libreelec.tv)
# Copyright (C) 2023 JELOS (https://github.com/JustEnoughLinuxOS)

PKG_NAME="mupen64plus-arch"
PKG_REPLACES="mupen64plus-sa"
PKG_VERSION="f8adbe08805d9fe9171cb2e3078f383631d1331d"
PKG_LICENSE="GPL"
PKG_SITE="https://mupen64plus.org/"
PKG_URL=""
PKG_DEPENDS_TARGET="toolchain mupen64plus-arch-ui-console mupen64plus-arch-audio-sdl mupen64plus-arch-input-sdl mupen64plus-arch-rsp-hle mupen64plus-arch-rsp-cxd4 mupen64plus-arch-video-rice mupen64plus-arch-video-glide64mk2 mupen64plus-arch-video-gliden64"
PKG_SECTION="virtual"

# ParaLLEl-RDP (Vulkan) with its low-level RSP, an optional plugin
if [ "${VULKAN_SUPPORT}" = "yes" ] && [ "${DEVICE}" = "RK3326" ]; then
  PKG_DEPENDS_TARGET+=" mupen64plus-arch-video-parallel mupen64plus-arch-rsp-parallel"
fi
PKG_LONGDESC="Meta package for installing the different Mupen64Plus standalone modules"
