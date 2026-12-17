# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)

# Nintendo 3DS for RK3326 and RK3562: the Azahar libretro core with the andr36oid
# patch series (R36S Android build, Season 4 "Frontier"), in Vulkan. Upstream
# is the unified source release (pinned submodules included). The patches go
# in the order of andr36oid's scripts/cores/azahar.sh; sources/azahar.notice
# keeps their notice (GammaOS azahar-nano and the dArkOS RG52 Mini series).
PKG_NAME="azahar-andr36oid"
PKG_VERSION="2127.0.1"
PKG_REV="2"
PKG_SHA256="303304254e3847821017fd091a5e3cbfd754727b6efac1f4ed2a9f3ef34eb881"
PKG_LICENSE="GPL-2.0-or-later"
PKG_SITE="https://github.com/azahar-emu/azahar"
PKG_URL="${PKG_SITE}/releases/download/${PKG_VERSION}/azahar-unified-source-${PKG_VERSION}.tar.xz"
PKG_SOURCE_DIR="azahar-unified-source-${PKG_VERSION}"
# llvm:host: the toolchain's clang reads andr36oid's PGO profile (NDK r28).
PKG_DEPENDS_TARGET="toolchain llvm:host"
PKG_LONGDESC="Azahar (Nintendo 3DS) libretro core with the andr36oid patches"
PKG_TOOLCHAIN="manual"

# The profile (azahar.profdata.xz) comes from real play on an RK3326 and
# was written by NDK r28's clang (LLVM 19); LLVM 20 reads it. Functions
# whose code differs from the Android build (libstdc++ in place of libc++)
# just go unprofiled. andr36oid also links with ThinLTO; our toolchain has
# no LTO-capable linker for clang (no lld, no LLVMgold), so no LTO here.
# Exclude OpenGL from the core options too. The GLES path crashes during shader setup.
make_target() {
  local flags="-march=armv8-a+crc -mtune=${TARGET_CPU} -mno-outline-atomics -O3"
  xz -dc "${PKG_DIR}/sources/azahar.profdata.xz" >"${PKG_BUILD}/azahar.profdata"
  flags+=" -fprofile-use=${PKG_BUILD}/azahar.profdata"
  flags+=" -Wno-profile-instr-unprofiled -Wno-profile-instr-out-of-date -Wno-backend-plugin"

  cat >"${PKG_BUILD}/clang-${TARGET_NAME}.cmake" <<EOF
set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR ${TARGET_ARCH})
set(CMAKE_SYSROOT ${SYSROOT_PREFIX})
set(CMAKE_C_COMPILER ${TOOLCHAIN}/bin/clang)
set(CMAKE_CXX_COMPILER ${TOOLCHAIN}/bin/clang++)
set(CMAKE_C_COMPILER_TARGET ${TARGET_NAME})
set(CMAKE_CXX_COMPILER_TARGET ${TARGET_NAME})
set(CMAKE_C_FLAGS_INIT "--gcc-toolchain=${TOOLCHAIN}")
set(CMAKE_CXX_FLAGS_INIT "--gcc-toolchain=${TOOLCHAIN}")
set(CMAKE_SHARED_LINKER_FLAGS_INIT "--gcc-toolchain=${TOOLCHAIN}")
set(CMAKE_EXE_LINKER_FLAGS_INIT "--gcc-toolchain=${TOOLCHAIN}")
set(CMAKE_AR ${TOOLCHAIN}/bin/llvm-ar)
set(CMAKE_RANLIB ${TOOLCHAIN}/bin/llvm-ranlib)
set(CMAKE_FIND_ROOT_PATH ${SYSROOT_PREFIX})
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)
EOF

  # The package's CFLAGS are GCC's; clang takes its own.
  CFLAGS="" CXXFLAGS="" LDFLAGS="" \
  cmake -S "${PKG_BUILD}" -B "${PKG_BUILD}/.${TARGET_NAME}" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_TOOLCHAIN_FILE="${PKG_BUILD}/clang-${TARGET_NAME}.cmake" \
    "-DCMAKE_C_FLAGS=${flags}" "-DCMAKE_CXX_FLAGS=${flags}" \
    -DENABLE_LIBRETRO=ON -DENABLE_OPENGL=OFF -DENABLE_VULKAN=ON -DENABLE_LTO=OFF \
    -DENABLE_BUILTIN_KEYBLOB=OFF -DCITRA_WARNINGS_AS_ERRORS=OFF -DENABLE_TESTS=OFF \
    -DCITRA_USE_PRECOMPILED_HEADERS=OFF -DGIT_EXECUTABLE=/bin/false
  cmake --build "${PKG_BUILD}/.${TARGET_NAME}" --target citra_libretro -j "${CONCURRENCY_MAKE_LEVEL:-$(nproc)}"
}

makeinstall_target() {
  mkdir -p ${INSTALL}/usr/lib/libretro ${INSTALL}/usr/share/licenses/${PKG_NAME}
  ${TOOLCHAIN}/bin/llvm-strip -o ${INSTALL}/usr/lib/libretro/azahar_libretro.so \
    ${PKG_BUILD}/.${TARGET_NAME}/bin/Release/azahar_libretro.so
  cp ${PKG_BUILD}/LICENSE.txt ${INSTALL}/usr/share/licenses/${PKG_NAME}/
  cp ${PKG_DIR}/sources/azahar.notice ${INSTALL}/usr/share/licenses/${PKG_NAME}/NOTICE
}
