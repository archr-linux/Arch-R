# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 ArchR (https://github.com/archr-linux/Arch-R)

PKG_NAME="arch-player"
PKG_REPLACES="gmu"
# Built from the archr-launcher repository (crates archr-player,
# archr-playerd, archr-player-proto); same revision pin as the launcher.
PKG_VERSION="31fd73db283a605501d90d9c5877f849614a5590"
PKG_SHA256="a6bec29be5d810044ee9d542ad752bac21fbf30b94ad65a94f83b99de6fcab2c"
PKG_ARCH="aarch64"
# A recreation in Rust of KPlayer (kaiaum01, GPL-2.0); credit in
# /usr/share/licenses/arch-player/CREDITS. Bundled fonts keep their OFL.
PKG_LICENSE="GPL-2.0-or-later"
PKG_SITE="https://github.com/archr-linux/archr-launcher"
PKG_URL="${PKG_SITE}/archive/${PKG_VERSION}.tar.gz"
PKG_DEPENDS_TARGET="toolchain SDL2 SDL2_image SDL2_ttf mpv pulseaudio p7zip cargo:host rust:host"
# libmpv (mpv built with -Dlibmpv=true), and archr-levels / archr-osd from
# the base system and the launcher; 7z (p7zip) for the file manager's archives.
PKG_PACMAN_DEPENDS="mpv p7zip"
PKG_LONGDESC="Archer Player: music, video, radio and IPTV player (app and playback daemon), and Arquivos"
PKG_TOOLCHAIN="manual"

# Same source mechanism as archr-launcher: a local checkout instead of the
# pinned archive (scripts/get + scripts/extract accept file:// dirs).
if [ -n "${ARCHR_LAUNCHER_SOURCE_DIR}" ]; then
  case "${ARCHR_LAUNCHER_SOURCE_DIR}" in
    /*) ;;
    *) die "ARCHR_LAUNCHER_SOURCE_DIR must be an absolute directory" ;;
  esac
  [ -f "${ARCHR_LAUNCHER_SOURCE_DIR}/crates/archr-playerd/Cargo.toml" ] || die "Invalid launcher source directory (no archr-playerd)"
  PKG_URL="file://${ARCHR_LAUNCHER_SOURCE_DIR}"
  PKG_SHA256=""
  PKG_TAR_COPY_OPTS="--exclude=./.git --exclude=./.svn --exclude=./target --exclude=./.superpowers --exclude=./.serena --exclude=./supertool --exclude=./.claude --exclude=./.remember --exclude=./spikes --exclude=./docs --exclude=./tools"
  PKG_NEED_UNPACK+=" ${ARCHR_LAUNCHER_SOURCE_DIR}/LICENSE ${ARCHR_LAUNCHER_SOURCE_DIR}/Cargo.toml ${ARCHR_LAUNCHER_SOURCE_DIR}/Cargo.lock ${ARCHR_LAUNCHER_SOURCE_DIR}/crates ${ARCHR_LAUNCHER_SOURCE_DIR}/session ${ARCHR_LAUNCHER_SOURCE_DIR}/themes ${ARCHR_LAUNCHER_SOURCE_DIR}/locales"
elif [ "${0##*/}" = "get" ] && \
     [ ! -f "${SOURCES}/${PKG_NAME}/${PKG_NAME}-${PKG_VERSION}.tar.gz.sha256" ] && \
     ! wget -q --spider --timeout=30 --tries=2 "${PKG_URL}" >/dev/null 2>&1; then
  die "arch-player: cannot download ${PKG_URL}
The pinned revision is not published at ${PKG_SITE} (or the network is down).
Build from a local checkout:
  ARCHR_LAUNCHER_SOURCE_DIR=/abs/path/to/archr-launcher
  DOCKER_EXTRA_OPTS=\"-v /abs/path/to/archr-launcher:/abs/path/to/archr-launcher\""
fi

make_target() {
  # The daemon plays through libmpv only with the "mpv" feature; without
  # it it refuses to serve. The app reads no ScreenScraper login.
  cargo build --locked --release --target "${TARGET_NAME}" \
    --manifest-path "${PKG_BUILD}/Cargo.toml" \
    --package archr-playerd --features archr-playerd/mpv \
    --package archr-player
}

makeinstall_target() {
  local rel="${PKG_BUILD}/.${TARGET_NAME}/target/${TARGET_NAME}/release"
  install -Dm755 "${rel}/archr-playerd" "${INSTALL}/usr/bin/archr-playerd"
  # Also the cover helper archr-osd runs for the mini-player card
  # (archr-player --thumb), found on the PATH (/usr/bin).
  install -Dm755 "${rel}/archr-player" "${INSTALL}/usr/bin/archr-player"
  install -Dm755 "${PKG_DIR}/scripts/start_archplayer.sh" "${INSTALL}/usr/bin/start_archplayer.sh"
  # Arquivos alone (the launcher's system app, archr-player --arquivos).
  install -Dm755 "${PKG_DIR}/scripts/start_archfiles.sh" "${INSTALL}/usr/bin/start_archfiles.sh"
  # run_request (Arquivos' "executar"), sourced by both start scripts.
  install -Dm644 "${PKG_DIR}/scripts/run-request.sh" "${INSTALL}/usr/lib/archr/run-request.sh"
  install -Dm644 "${PKG_BUILD}/session/archr-playerd.service" \
    "${INSTALL}/usr/lib/systemd/system/archr-playerd.service"
  # Enabled here, not in post_install (that runs only for the image): the
  # pacman package carries the link too. Under sway.service, so the daemon
  # starts with sway and never brings sway up before the GPU driver.
  mkdir -p "${INSTALL}/usr/lib/systemd/system/sway.service.wants"
  ln -sf ../archr-playerd.service "${INSTALL}/usr/lib/systemd/system/sway.service.wants/archr-playerd.service"
  install -Dm644 "${PKG_BUILD}/LICENSE" "${INSTALL}/usr/share/licenses/arch-player/LICENSE"
  install -Dm644 "${PKG_DIR}/CREDITS" "${INSTALL}/usr/share/licenses/arch-player/CREDITS"
  # Data the app reads (plan 3): the built-in official channels, the
  # public-domain movie and series catalogue, the full credits. Nothing
  # is created in /storage at install; user lists stay in /storage/roms.
  local data="${PKG_BUILD}/crates/archr-player/data"
  install -Dm644 "${data}/iptv/oficiais.m3u" "${INSTALL}/usr/share/arch-player/iptv/oficiais.m3u"
  install -Dm644 "${data}/vod/dominio-publico.toml" "${INSTALL}/usr/share/arch-player/vod/dominio-publico.toml"
  install -Dm644 "${data}/CREDITS" "${INSTALL}/usr/share/arch-player/CREDITS"
}
