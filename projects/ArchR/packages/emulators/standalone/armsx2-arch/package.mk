# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)

PKG_NAME="armsx2-arch"
PKG_VERSION="ec011393b185471573a1a03c6c71fba5efcf0f63"
PKG_REV="2"
PKG_LICENSE="GPLv3"
PKG_SITE="https://github.com/ARMSX2/ARMSX2"
PKG_URL="${PKG_SITE}/archive/${PKG_VERSION}.tar.gz"
PKG_DEPENDS_TARGET="toolchain llvm:host SDL3 zlib zstd lz4 libpng libjpeg-turbo libwebp freetype harfbuzz \
                    fontconfig curl libpcap dbus systemd alsa-lib vulkan-headers vulkan-loader wayland \
                    wayland-protocols malisx2"
PKG_PACMAN_DEPENDS="malisx2"
PKG_LONGDESC="ARMSX2: PlayStation 2 emulator (PCSX2 for ARM64), SDL3 frontend, Vulkan through malisx2"
PKG_TOOLCHAIN="manual"

# Built with clang, as upstream does: on ARM64 the recompilers need
# __attribute__((preserve_most)) (pcsx2/vtlb.h), which GCC lacks. The
# toolchain's clang targets the device with our sysroot and GCC runtime.
#
# Three dependencies upstream builds itself have no package here; they are
# built static inside this package at upstream's pins: plutovg and plutosvg
# (from ARMSX2's own 3rdparty/), shaderc (with ARMSX2's patch), and ECM for
# the Wayland include lookup.
ARMSX2_SHADERC="2025.4"
ARMSX2_SHADERC_GLSLANG="7a47e2531cb334982b2a2dd8513dca0a3de4373d"
ARMSX2_SHADERC_SPIRVHEADERS="b824a462d4256d720bebb40e78b9eb8f78bbb305"
ARMSX2_SHADERC_SPIRVTOOLS="971a7b6e8d7740035bbff089bbbf9f42951ecfd5"
ARMSX2_ECM="v6.8.0"

case ${DEVICE} in
  RK3326) ARMSX2_CPU="cortex-a35" ;;
  *)      ARMSX2_CPU="cortex-a53" ;;
esac

armsx2_fetch() { # URL FILE: into the package's source cache, once
  local file="${SOURCES}/${PKG_NAME}/${2}"
  if [ ! -s "${file}" ]; then
    mkdir -p "${SOURCES}/${PKG_NAME}"
    curl -fL --retry 5 -o "${file}.part" "${1}"
    mv "${file}.part" "${file}"
  fi
  echo "${file}"
}

configure_target() {
  # The target's flags are GCC's (-mabi=lp64 and friends, clang rejects
  # them); the clang toolchain file below carries ours.
  unset CFLAGS CXXFLAGS CPPFLAGS LDFLAGS
  ARMSX2_DEPS="${PKG_BUILD}/.deps"
  mkdir -p "${ARMSX2_DEPS}" "${PKG_BUILD}/.deps-src"

  local gccver=$(ls ${TOOLCHAIN}/lib/gcc/${TARGET_NAME}/ | head -n1)
  local cflags="--gcc-install-dir=${TOOLCHAIN}/lib/gcc/${TARGET_NAME}/${gccver} -B${TOOLCHAIN}/bin -mcpu=${ARMSX2_CPU}"
  ARMSX2_CMAKE_CONF="${PKG_BUILD}/clang-${TARGET_NAME}.cmake"
  cat > "${ARMSX2_CMAKE_CONF}" <<EOF
set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR aarch64)
set(CMAKE_SYSROOT ${SYSROOT_PREFIX})
set(CMAKE_C_COMPILER ${TOOLCHAIN}/bin/clang)
set(CMAKE_CXX_COMPILER ${TOOLCHAIN}/bin/clang++)
set(CMAKE_C_COMPILER_TARGET ${TARGET_NAME})
set(CMAKE_CXX_COMPILER_TARGET ${TARGET_NAME})
set(CMAKE_AR ${TOOLCHAIN}/bin/llvm-ar)
set(CMAKE_RANLIB ${TOOLCHAIN}/bin/llvm-ranlib)
set(CMAKE_C_FLAGS_INIT "${cflags}")
set(CMAKE_CXX_FLAGS_INIT "${cflags}")
set(CMAKE_EXE_LINKER_FLAGS_INIT "${cflags}")
set(CMAKE_SHARED_LINKER_FLAGS_INIT "${cflags}")
set(CMAKE_FIND_ROOT_PATH ${SYSROOT_PREFIX} ${ARMSX2_DEPS})
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)
EOF
  # The static dependencies install under .deps/usr, found through the
  # root path above.
  local dep_cmake="cmake -G Ninja -DCMAKE_TOOLCHAIN_FILE=${ARMSX2_CMAKE_CONF} -DCMAKE_BUILD_TYPE=Release \
                   -DCMAKE_INSTALL_PREFIX=/usr -DCMAKE_INSTALL_LIBDIR=lib -DBUILD_SHARED_LIBS=OFF \
                   -DCMAKE_POSITION_INDEPENDENT_CODE=ON"

  # ECM (CMake modules only; FindWayland for WAYLAND_API).
  if [ ! -d "${ARMSX2_DEPS}/usr/share/ECM" ]; then
    rm -rf "${PKG_BUILD}/.deps-src/ecm"
    mkdir -p "${PKG_BUILD}/.deps-src/ecm"
    tar -xzf "$(armsx2_fetch https://github.com/KDE/extra-cmake-modules/archive/refs/tags/${ARMSX2_ECM}.tar.gz ecm-${ARMSX2_ECM}.tar.gz)" \
      -C "${PKG_BUILD}/.deps-src/ecm" --strip-components=1
    cmake -G Ninja -S "${PKG_BUILD}/.deps-src/ecm" -B "${PKG_BUILD}/.deps-src/ecm/build" \
      -DCMAKE_INSTALL_PREFIX=/usr -DBUILD_TESTING=OFF -DBUILD_HTML_DOCS=OFF -DBUILD_MAN_DOCS=OFF \
      -DBUILD_QTHELP_DOCS=OFF -DBUILD_DOC=OFF
    DESTDIR="${ARMSX2_DEPS}" cmake --install "${PKG_BUILD}/.deps-src/ecm/build"
  fi

  # plutovg, plutosvg: ARMSX2's vendored copies.
  if [ ! -f "${ARMSX2_DEPS}/usr/lib/libplutosvg.a" ]; then
    ${dep_cmake} -S "${PKG_BUILD}/3rdparty/plutovg" -B "${PKG_BUILD}/.deps-src/plutovg" -DPLUTOVG_BUILD_EXAMPLES=OFF
    ninja -C "${PKG_BUILD}/.deps-src/plutovg" ${NINJA_OPTS}
    DESTDIR="${ARMSX2_DEPS}" cmake --install "${PKG_BUILD}/.deps-src/plutovg"
    ${dep_cmake} -S "${PKG_BUILD}/3rdparty/plutosvg" -B "${PKG_BUILD}/.deps-src/plutosvg" \
      -DPLUTOSVG_ENABLE_FREETYPE=ON -DPLUTOSVG_BUILD_EXAMPLES=OFF
    ninja -C "${PKG_BUILD}/.deps-src/plutosvg" ${NINJA_OPTS}
    DESTDIR="${ARMSX2_DEPS}" cmake --install "${PKG_BUILD}/.deps-src/plutosvg"
  fi

  # shaderc with its pinned glslang/SPIRV-Tools/SPIRV-Headers and ARMSX2's
  # patch (no glslc, the API PCSX2 adds).
  if [ ! -f "${ARMSX2_DEPS}/usr/lib/libshaderc.a" ] && [ ! -f "${ARMSX2_DEPS}/usr/lib/libshaderc_combined.a" ]; then
    local s="${PKG_BUILD}/.deps-src/shaderc"
    rm -rf "${s}"
    mkdir -p "${s}/third_party/glslang" "${s}/third_party/spirv-headers" "${s}/third_party/spirv-tools"
    tar -xzf "$(armsx2_fetch https://github.com/google/shaderc/archive/v${ARMSX2_SHADERC}.tar.gz shaderc-${ARMSX2_SHADERC}.tar.gz)" \
      -C "${s}" --strip-components=1
    tar -xzf "$(armsx2_fetch https://github.com/KhronosGroup/glslang/archive/${ARMSX2_SHADERC_GLSLANG}.tar.gz glslang-${ARMSX2_SHADERC_GLSLANG}.tar.gz)" \
      -C "${s}/third_party/glslang" --strip-components=1
    tar -xzf "$(armsx2_fetch https://github.com/KhronosGroup/SPIRV-Headers/archive/${ARMSX2_SHADERC_SPIRVHEADERS}.tar.gz spirv-headers-${ARMSX2_SHADERC_SPIRVHEADERS}.tar.gz)" \
      -C "${s}/third_party/spirv-headers" --strip-components=1
    tar -xzf "$(armsx2_fetch https://github.com/KhronosGroup/SPIRV-Tools/archive/${ARMSX2_SHADERC_SPIRVTOOLS}.tar.gz spirv-tools-${ARMSX2_SHADERC_SPIRVTOOLS}.tar.gz)" \
      -C "${s}/third_party/spirv-tools" --strip-components=1
    patch -d "${s}" -p1 < "${PKG_BUILD}/.github/workflows/scripts/common/shaderc-changes-static.patch"
    ${dep_cmake} -S "${s}" -B "${s}/build" -DSHADERC_SKIP_TESTS=ON -DSHADERC_SKIP_EXAMPLES=ON \
      -DSHADERC_SKIP_COPYRIGHT_CHECK=ON -DSPIRV_SKIP_EXECUTABLES=ON -DENABLE_GLSLANG_BINARIES=OFF
    ninja -C "${s}/build" ${NINJA_OPTS}
    DESTDIR="${ARMSX2_DEPS}" cmake --install "${s}/build"
  fi

  # No -g1 in Release: the toolchain's clang 20.1.8 (assertions on) aborts
  # in LiveDebugValues on EeFpuModel::Mul (pcsx2/FPU.cpp), and the binary
  # is stripped anyway.
  sed -i 's/add_compile_options(\$<\$<CONFIG:Release>:-g1>)/# &/' "${PKG_BUILD}/cmake/BuildParameters.cmake"

  # The handheld frontend only: Vulkan GS, no Qt, no X11, no OpenGL (the GS
  # needs desktop GL 4.6, which no Mali driver here has). Wayland in, so it
  # draws inside our sway session instead of taking the display.
  cmake -G Ninja -S "${PKG_BUILD}" -B "${PKG_BUILD}/.${TARGET_NAME}" \
    -DCMAKE_TOOLCHAIN_FILE="${ARMSX2_CMAKE_CONF}" \
    -DCMAKE_BUILD_TYPE=Release \
    -DECM_DIR="${ARMSX2_DEPS}/usr/share/ECM/cmake" \
    -DENABLE_QT_UI=OFF \
    -DENABLE_SDL_FRONTEND=ON \
    -DENABLE_GSRUNNER=OFF \
    -DENABLE_TESTS=OFF \
    -DENABLE_RECOMPILER_TEST_HOOKS=OFF \
    -DENABLE_SETCAP=OFF \
    -DUSE_BACKTRACE=OFF \
    -DX11_API=OFF \
    -DWAYLAND_API=ON \
    -DUSE_OPENGL=OFF \
    -DUSE_VULKAN=ON \
    -DBUNDLE_EMOJI_FONT=OFF \
    -DDISABLE_ADVANCE_SIMD=TRUE \
    -DCMAKE_DISABLE_PRECOMPILE_HEADERS=ON
}

make_target() {
  ninja -C "${PKG_BUILD}/.${TARGET_NAME}" ${NINJA_OPTS} pcsx2-sdl
}

makeinstall_target() {
  local bin="${PKG_BUILD}/.${TARGET_NAME}/bin"
  # AppRoot is the directory of the real binary: resources/ sits beside it.
  mkdir -p ${INSTALL}/usr/lib/armsx2 ${INSTALL}/usr/bin ${INSTALL}/usr/config/armsx2
  cp -f "${bin}/armsx2-sdl" ${INSTALL}/usr/lib/armsx2/
  ${TOOLCHAIN}/bin/llvm-strip --strip-unneeded ${INSTALL}/usr/lib/armsx2/armsx2-sdl
  cp -rf "${bin}/resources" ${INSTALL}/usr/lib/armsx2/
  # SDL takes our controller database (start_armsx2.sh links it in).
  rm -f ${INSTALL}/usr/lib/armsx2/resources/game_controller_db.txt
  ln -sf /usr/lib/armsx2/armsx2-sdl ${INSTALL}/usr/bin/armsx2-sdl

  cp -f ${PKG_DIR}/scripts/start_armsx2.sh ${INSTALL}/usr/bin/
  chmod 0755 ${INSTALL}/usr/bin/start_armsx2.sh
  cp -f ${PKG_DIR}/config/PCSX2.ini ${INSTALL}/usr/config/armsx2/
}
