# SPDX-License-Identifier: GPL-3.0-only
PKG_NAME="raofflineproxy"
PKG_VERSION="3.3.0.alpha1"
PKG_REV="3"
PKG_LICENSE="GPL-3.0-only"
PKG_SITE="https://github.com/misantronic/RAOfflineProxy"
PKG_URL="${PKG_SITE}/archive/88dc0ec88ff556b6e53d29381296a92800dfc7c5.tar.gz"
PKG_SOURCE_DIR="RAOfflineProxy-88dc0ec88ff556b6e53d29381296a92800dfc7c5"
PKG_SHA256="a4d6aee0d39245bdf8b207146dddc011b2a4ca4f99b7c40e11183fcafa42c473"
PKG_DEPENDS_TARGET="toolchain Python3"
PKG_PACMAN_DEPENDS="Python3"
PKG_LONGDESC="Local RetroArch RetroAchievements cache and Casual queue"
PKG_TOOLCHAIN="manual"

make_target() {
  :
}

makeinstall_target() {
  local lib="${INSTALL}/usr/lib/archr-ra-offline"
  local doc="${INSTALL}/usr/share/licenses/raofflineproxy"
  local units="${INSTALL}/usr/lib/systemd/system"
  mkdir -p "$lib" "$doc" "$units/multi-user.target.wants"
  # Run the corresponding Python sources directly. No upstream installer,
  # updater, UI, assets, bundled interpreter or precompiled libraries.
  (cd "${PKG_BUILD}/linux" && find raofflineproxy -name '*.py' -type f \
    ! -name main.py ! -name menu_sdl.py ! -name update.py ! -name log_uploader.py ! -name usage_report.py \
    -exec cp --parents -t "$lib/" {} +)
  install -m644 "${PKG_DIR}"/files/*.py "$lib/"
  install -Dm755 "${PKG_DIR}/files/archr-ra-offline" "${INSTALL}/usr/bin/archr-ra-offline"
  install -Dm644 "${PKG_DIR}/files/raofflineproxy.conf" "${INSTALL}/usr/lib/tmpfiles.d/raofflineproxy.conf"
  install -m644 "${PKG_DIR}/files/archr-ra-offline.service" "$units/"
  ln -s ../archr-ra-offline.service "$units/multi-user.target.wants/"
  install -m644 "${PKG_BUILD}/LICENSE" "${PKG_DIR}/NOTICE" "${PKG_DIR}/package.mk" \
    "${PKG_DIR}"/patches/*.patch "$doc/"
}
