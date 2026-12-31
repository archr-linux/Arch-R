# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)

PKG_NAME="archr-debian-libs"
PKG_VERSION="13.8"
PKG_REV="2"
PKG_ARCH="aarch64"
PKG_LICENSE="various (see /usr/share/licenses/archr-debian-libs)"
PKG_SITE="https://www.debian.org/"
PKG_URL=""
PKG_DEPENDS_TARGET="toolchain"
PKG_LONGDESC="Every shared library a Debian 13 handheld system (DavOS, 2026-12-20) has and ArcherOS lacks, 64 and 32-bit, taken unchanged from official Debian packages, so ports built on Debian find them natively."
PKG_TOOLCHAIN="manual"
# Ours always win: /usr/lib and /usr/lib32 come first in the loader's list,
# and only sonames ArcherOS lacks are here (the list is checked against the
# image, 2026-12-30; RK3562 also gets libfreeimage, libseccomp and libvlc,
# which only the RK3326 image ships). Debian's GPU stack (Mesa, LLVM, other GPUs' libdrm),
# its loader and its glibc stay out.

makeinstall_target() {
  local cache="${SOURCES}/${PKG_NAME}"
  mkdir -p "${cache}"
  grep -v '^#' "${PKG_DIR}/debs.list" | while read -r pkg arch rel ver url sha libs; do
    f="${cache}/${arch}_$(basename "${url}")"
    if ! echo "${sha}  ${f}" | sha256sum -c --status 2>/dev/null; then
      curl -fsSL --retry 3 -o "${f}" "${url}"
      echo "${sha}  ${f}" | sha256sum -c --status || { echo "bad sha256: ${url}"; exit 1; }
    fi
  done
  python3 "${PKG_DIR}/scripts/stage.py" "${PKG_DIR}/debs.list" "${cache}" "${INSTALL}"

  echo "${PKG_VERSION}-${PKG_REV}" > ${INSTALL}/usr/share/licenses/${PKG_NAME}/VERSION
  mkdir -p ${INSTALL}/etc/pacman.d/hooks ${INSTALL}/usr/bin
  cp ${PKG_DIR}/hooks/*.hook ${INSTALL}/etc/pacman.d/hooks/
  cp ${PKG_DIR}/scripts/archr-compat-native ${INSTALL}/usr/bin/

  mkdir -p ${INSTALL}/etc/ld.so.conf.d
  printf '/usr/lib\n/usr/lib32\n/usr/lib/debian\n/usr/lib32/debian\n' \
    > ${INSTALL}/etc/ld.so.conf.d/zz-archr-debian.conf
}
