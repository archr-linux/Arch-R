# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2019-present Shanti Gilbert (https://github.com/shantigilbert)
# Copyright (C) 2023 JELOS (https://github.com/JustEnoughLinuxOS)

# Archer-3000 beta, installed alongside ppsspp-arch on RK3326 and RK3562.
# Runtime changes from archeros/2.0.2-jit through 6775a7a6dc, followed
# by ArcherOS paths and per-launch frame skip / FPS controls.
PKG_NAME="archer3000"
PKG_VERSION="facf1f401c5fe1cf56c66463352c80ec1f2f7419" # PPSSPP v2.0.2
PKG_REV="4"
PKG_SITE="https://github.com/hrydgard/ppsspp"
PKG_URL="${PKG_SITE}.git"
PKG_LICENSE="GPLv2"
PKG_DEPENDS_TARGET="toolchain libzip SDL3 zlib zip"
PKG_PACMAN_DEPENDS="SDL3"
PKG_LONGDESC="Archer-3000, the ArcherOS beta of the PPSSPP emulator for PlayStation Portable"
PKG_TOOLCHAIN="cmake"
GET_HANDLER_SUPPORT="git"

PKG_CMAKE_OPTS_TARGET=" -DUSE_SYSTEM_FFMPEG=OFF \
                        -DCMAKE_BUILD_TYPE=Release \
                        -DCMAKE_SYSTEM_NAME=Linux \
                        -DBUILD_SHARED_LIBS=OFF \
                        -DUSE_SYSTEM_LIBPNG=OFF \
                        -DANDROID=OFF \
                        -DWIN32=OFF \
                        -DAPPLE=OFF \
                        -DCMAKE_CROSSCOMPILING=ON \
                        -DUSING_QT_UI=OFF \
                        -DUNITTEST=OFF \
                        -DSIMULATOR=OFF \
                        -DHEADLESS=OFF \
                        -DARCHEROS_MALI_VMA=ON \
                        -DARCHR_GPU_LTO=ON \
                        -DARCHR_PGO=OFF \
                        -DUSE_DISCORD=OFF"

if [ "${OPENGL_SUPPORT}" = "yes" ] && [ ! "${PREFER_GLES}" = "yes" ]; then
  PKG_DEPENDS_TARGET+=" ${OPENGL} glu libglvnd glew"
  PKG_CMAKE_OPTS_TARGET+=" -DUSING_FBDEV=OFF \
                           -DUSING_GLES2=OFF"

elif [ "${OPENGLES_SUPPORT}" = "yes" ]; then
  PKG_DEPENDS_TARGET+=" ${OPENGLES}"
  PKG_CMAKE_OPTS_TARGET+=" -DUSING_FBDEV=ON \
                           -DUSING_EGL=OFF \
                           -DUSING_GLES2=ON"
fi

if [ "${VULKAN_SUPPORT}" = "yes" ]
then
  PKG_DEPENDS_TARGET+=" ${VULKAN}"
  PKG_CMAKE_OPTS_TARGET+=" -DUSE_VULKAN_DISPLAY_KHR=ON \
                           -DUSING_X11_VULKAN=OFF \
                           -DVULKAN=ON \
                           -DEGL_NO_X11=1 \
                           -DMESA_EGL_NO_X11_HEADERS=1"
else
  PKG_CMAKE_OPTS_TARGET+=" -DVULKAN=OFF \
                           -DUSE_VULKAN_DISPLAY_KHR=OFF \
                           -DUSING_X11_VULKAN=OFF"
fi

if [ "${DISPLAYSERVER}" = "wl" ]; then
  PKG_DEPENDS_TARGET+=" wayland ${WINDOWMANAGER}"
  PKG_CMAKE_OPTS_TARGET+=" -DUSE_WAYLAND_WSI=ON"
else
  PKG_CMAKE_OPTS_TARGET+=" -DUSE_WAYLAND_WSI=OFF"
fi

pre_configure_target() {
  sed -i 's/-O[23]//g' "${PKG_BUILD}/CMakeLists.txt"
  sed -i "s|include_directories(/usr/include/drm)|include_directories(${SYSROOT_PREFIX}/usr/include/drm)|" "${PKG_BUILD}/CMakeLists.txt"
}

pre_make_target() {
  export CPPFLAGS="${CPPFLAGS} -Wno-error"
  export CFLAGS="${CFLAGS} -Wno-error"

  # Keep the target headers ahead of host headers when cross-compiling.
  find "${PKG_BUILD}" \( -name flags.make -o -name build.ninja \) \
    -exec sed -i 's:isystem :I:g' {} +
}

makeinstall_target() {
  local dest="${INSTALL}/usr/config/archer-3000"
  install -Dm755 PPSSPPSDL "${INSTALL}/usr/bin/archer-3000"
  install -Dm755 "${PKG_DIR}/scripts/start_archer-3000.sh" "${INSTALL}/usr/bin/start_archer-3000.sh"
  install -Dm755 "${PKG_DIR}/libexec/migrate-ff.py" "${INSTALL}/usr/libexec/archer-3000/migrate-ff.py"
  install -Dm644 "${PKG_BUILD}/LICENSE.TXT" "${INSTALL}/usr/share/licenses/archer-3000/LICENSE.TXT"
  install -d "${dest}/PSP/SYSTEM"
  install -m644 "${PKG_DIR}/sources/${DEVICE}/"*.ini "${dest}/PSP/SYSTEM/"

  # CMake stages the matching UI, fonts, translations and shaders in assets.
  # /usr/bin/assets belongs to ppsspp-arch. Read this set in place on every launch.
  test -s assets/ui_images/buttons.svg || return 1
  test -s assets/ppge_atlas.zim || return 1
  cp -a assets "${dest}/"
  # The system's SDL mappings from /etc/profile take precedence.
  rm -f "${dest}/assets/gamecontrollerdb.txt" "${dest}/assets/debugger/.git"
}
