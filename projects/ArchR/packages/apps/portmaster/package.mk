# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2024-present ArchR (https://github.com/archr-linux/Arch-R)

PKG_NAME="portmaster"
PKG_VERSION="2026.11.17-0700"
PKG_REV="35"
PKG_ARCH="arm aarch64"
PKG_LICENSE="MIT"
PKG_SITE="https://github.com/PortsMaster/PortMaster-GUI"
PKG_URL="https://github.com/PortsMaster/PortMaster-GUI/releases/download/${PKG_VERSION}/PortMaster.zip"
PKG_DEPENDS_TARGET="toolchain archr-hotkey gamecontrollerdb oga_controls control-gen xmlstarlet list-guid gst-plugins-base Python3 xz portmaster-compat-libs openssl11 SDL3 lib32-openssl11 lib32-libzip physfs tinyxml2-so10 libfmt-so10 libavfilter-so7 compat-port-sdl compat-libisl22 compat-libmpfr6 compat-libmpc3 libsamplerate archr-debian-libs"
PKG_LONGDESC="Portmaster - a simple tool that allows you to download various game ports"
PKG_TOOLCHAIN="manual"
# Consoles updated with pacman get libssl 1.1 (64 and 32-bit), SDL3 and the
# libsndio/libbsd/libmd that ports built on Debian link too, and
# libsamplerate.so.0 (PS2Recomp, 2026-12-30), and every library a Debian 13
# handheld system has (archr-debian-libs).
PKG_PACMAN_DEPENDS="openssl11 SDL3 lib32-openssl11 lib32-libzip physfs tinyxml2-so10 libfmt-so10 libavfilter-so7 compat-sndio compat-libbsd compat-libmd compat-port-sdl compat-libisl22 compat-libmpfr6 compat-libmpc3 libsamplerate archr-debian-libs"

COMPAT_URL="https://github.com/archr-linux/packages/raw/main/compat.zip"

makeinstall_target() {
  export STRIP=true

  mkdir -p ${INSTALL}/usr/config/PortMaster
    cp -a ${PKG_DIR}/sources/* ${INSTALL}/usr/config/PortMaster

  mkdir -p ${INSTALL}/usr/bin
    cp -a ${PKG_DIR}/scripts/* ${INSTALL}/usr/bin

  # Ports the launcher offers to run with panfrost or libmali (see the files).
  mkdir -p ${INSTALL}/usr/share/archr/portmaster
    cp -a ${PKG_DIR}/share/panfrost.txt ${INSTALL}/usr/share/archr/portmaster
    cp -a ${PKG_DIR}/share/libmali.txt ${INSTALL}/usr/share/archr/portmaster

  ### gptokeyb2 needs PortMaster's libinterpose, which only its own
  ### $GPTOKEYB2 line preloads: a port that calls gptokeyb2 by itself
  ### (Carrion, CTupe) had no buttons and no exit shortcut.
  mkdir -p ${INSTALL}/usr/lib
    ln -sf /storage/roms/ports/PortMaster/libinterpose.aarch64.so ${INSTALL}/usr/lib/libinterpose.aarch64.so

  mkdir -p ${INSTALL}/usr/config/PortMaster/release
    curl -Lo ${INSTALL}/usr/config/PortMaster/release/PortMaster.zip ${PKG_URL}

  mkdir -p ${INSTALL}/usr/lib/compat
    curl -Lo ${PKG_BUILD}/compat.zip ${COMPAT_URL}
    unzip -qq ${PKG_BUILD}/compat.zip -d ${INSTALL}/usr/lib/compat
    # The zip's libcrypto.so.1.1 is 1.1.1c and comes without libssl.so.1.1;
    # openssl11 (dependency) ships the pair from 1.1.1w.
    rm -f ${INSTALL}/usr/lib/compat/libcrypto.so.1.1
    # The zip's libgdk_pixbuf opens pictures with modules that are in no
    # package and came before the system's, which has them built in: GTK
    # ended ports with "Unable to load image-loading module" (Switchfin).
    rm -f ${INSTALL}/usr/lib/compat/libgdk_pixbuf-2.0.so.0

    # libcodec2.so.0.9, libx264.so.160 e libx265.so.192 (SONAMEs do
    # Debian 11 listados no PortMaster_CFW.md) sao instaladas como
    # arquivos reais pelo pacote portmaster-compat-libs (dependencia).
}
