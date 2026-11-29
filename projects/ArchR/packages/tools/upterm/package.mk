# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026 ArchR (https://github.com/archr-linux/Arch-R)

PKG_NAME="upterm"
PKG_VERSION="0.41.1"
PKG_SHA256="25353fd52538acb9b2a5c95f2d9d3caa6df14f50413c2a56f33cded83b9bc1e9"
PKG_ARCH="aarch64"
PKG_LICENSE="Apache-2.0"
PKG_SITE="https://github.com/owenthereal/upterm"
# The project's own static build (Go): nothing to compile here.
PKG_URL="${PKG_SITE}/releases/download/v${PKG_VERSION}/upterm_linux_arm64.tar.gz"
PKG_SOURCE_NAME="upterm_linux_arm64-${PKG_VERSION}.tar.gz"
PKG_DEPENDS_TARGET="toolchain"
PKG_LONGDESC="upterm: shares a terminal through a relay over SSH; archr-remote-support uses it for Settings › System › Remote support"
PKG_TOOLCHAIN="manual"

unpack() {
  # The tarball has no top folder.
  mkdir -p "${PKG_BUILD}"
  tar -xzf "${SOURCES}/${PKG_NAME}/${PKG_SOURCE_NAME}" -C "${PKG_BUILD}"
}

makeinstall_target() {
  install -Dm755 "${PKG_BUILD}/upterm" "${INSTALL}/usr/bin/upterm"
  install -Dm644 "${PKG_BUILD}/LICENSE" "${INSTALL}/usr/share/licenses/upterm/LICENSE"
}
