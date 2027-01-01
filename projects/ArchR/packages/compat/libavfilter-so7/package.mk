# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)

PKG_NAME="libavfilter-so7"
PKG_VERSION="4.1.11"
PKG_SHA256="10af4b401cd719d969eb52185a6566556dd6770b9578860dd312ad2ed84ea5f4"
PKG_ARCH="aarch64"
PKG_LICENSE="GPL-2.0-or-later"
PKG_SITE="https://ffmpeg.org"
PKG_URL="${PKG_SITE}/releases/ffmpeg-${PKG_VERSION}.tar.xz"
PKG_SOURCE_DIR="ffmpeg-${PKG_VERSION}"
PKG_DEPENDS_TARGET="toolchain"
PKG_LONGDESC="libavfilter.so.7 and libpostproc.so.55 (FFmpeg 4.1) for ports built on Debian 10 (wiliwili), next to the system's FFmpeg."
PKG_TOOLCHAIN="manual"

# PortMaster's compat libraries carry libavcodec.so.58 (Lavc58.35.100, 4.1),
# libavformat.so.58, libavutil.so.56, libswscale.so.5 and libswresample.so.3,
# but not these two. Same release line, symbol versions on, as Debian builds
# them; codecs and formats are only linked against here, at run time they come
# from PortMaster's set.
make_target() {
  cd ${PKG_BUILD}
  ./configure --prefix=/usr \
    --enable-cross-compile \
    --cross-prefix="${TARGET_PREFIX}" \
    --sysroot="${SYSROOT_PREFIX}" \
    --arch="${TARGET_ARCH}" \
    --target-os=linux \
    --cc="${CC}" --ld="${CC}" --as="${CC}" --ar="${AR}" --nm="${NM}" \
    --host-cc="${HOST_CC}" \
    --extra-cflags="$(echo "${CFLAGS}" | sed -E 's/-flto[^ ]*|-fipa-pta|-Ofast//g') -O2" \
    --enable-gpl --enable-postproc \
    --enable-shared --disable-static --enable-pic \
    --disable-programs --disable-doc --disable-debug \
    --disable-autodetect --disable-network --disable-avdevice \
    --disable-encoders --disable-decoders --disable-hwaccels \
    --disable-muxers --disable-demuxers --disable-parsers \
    --disable-bsfs --disable-protocols --enable-protocol=file
  make
}

makeinstall_target() {
  mkdir -p ${INSTALL}/usr/lib ${INSTALL}/usr/share/licenses/${PKG_NAME}
  cp -L ${PKG_BUILD}/libavfilter/libavfilter.so.7 ${PKG_BUILD}/libpostproc/libpostproc.so.55 ${INSTALL}/usr/lib/
  cp -a ${PKG_BUILD}/COPYING.GPLv2 ${PKG_BUILD}/LICENSE.md ${INSTALL}/usr/share/licenses/${PKG_NAME}/
}
