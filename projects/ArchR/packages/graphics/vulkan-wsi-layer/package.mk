# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026 ArchR (https://github.com/archr-linux/Arch-R)

PKG_NAME="vulkan-wsi-layer"
PKG_VERSION="56e7a91f04f4e922a7869119b256770a07524518"
PKG_REV="2"
PKG_LICENSE="MIT"
PKG_SITE="https://gitlab.freedesktop.org/mesa/vulkan-wsi-layer"
PKG_URL="${PKG_SITE}/-/archive/${PKG_VERSION}/vulkan-wsi-layer-${PKG_VERSION}.tar.gz"
PKG_DEPENDS_TARGET="toolchain vulkan-headers vulkan-loader libdrm wayland wayland-protocols Python3:host"
PKG_LONGDESC="Arm's Vulkan WSI layer: VK_KHR_wayland_surface and swapchains for the libmali Vulkan driver, which has none of its own."
PKG_TOOLCHAIN="cmake"

pre_configure_target() {
  # The layer links with --no-undefined; outline atomics would need
  # libgcc's LSE helpers (aarch64 only: armhf has no such option).
  if [ "${ARCH}" = "aarch64" ]; then
    TARGET_CFLAGS+=" -mno-outline-atomics"
    TARGET_CXXFLAGS+=" -mno-outline-atomics"
  else
    # The layer builds with -Werror -Wconversion, and on armhf size_t is
    # 32 bits: its 64-bit sizes narrow with a warning (lib32 build).
    # setup_toolchain has already exported CFLAGS by now.
    export CFLAGS+=" -Wno-error=conversion"
    export CXXFLAGS+=" -Wno-error=conversion"
  fi
  PKG_CMAKE_OPTS_TARGET="-DCMAKE_BUILD_TYPE=Release \
                         -DBUILD_WSI_HEADLESS=ON \
                         -DBUILD_WSI_WAYLAND=ON \
                         -DBUILD_WSI_DISPLAY=OFF \
                         -DSELECT_EXTERNAL_ALLOCATOR=dma_buf_heaps \
                         -DWSIALLOC_MEMORY_HEAP_NAME=system \
                         -DKERNEL_HEADER_DIR=${SYSROOT_PREFIX}/usr/include \
                         -DWAYLAND_SCANNER_EXEC=${TOOLCHAIN}/bin/wayland-scanner"
}

makeinstall_target() {
  mkdir -p ${INSTALL}/usr/lib ${INSTALL}/usr/share/vulkan/implicit_layer.d
  cp -P libVkLayer_window_system_integration.so ${INSTALL}/usr/lib/
  # Implicit, so SDL sees VK_KHR_wayland_surface when it asks the loader.
  # Marked 64 so the 32-bit loader takes lib32's _32 copy instead (on the
  # arm pass lib32 rewrites this one as that copy).
  # gpudriver masks this file while panfrost drives the GPU (panvk has its
  # own WSI and must not get this layer on top).
  sed -e 's#"library_path": *"[^"]*"#"library_path": "/usr/lib/libVkLayer_window_system_integration.so"#' \
      VkLayer_window_system_integration.json \
    | ${TOOLCHAIN}/bin/python3 -c 'import json,sys; d=json.load(sys.stdin); d["layer"]["disable_environment"]={"DISABLE_WSI_LAYER":"1"}; d["layer"]["library_arch"]="64"; json.dump(d,sys.stdout,indent=2)' \
    > ${INSTALL}/usr/share/vulkan/implicit_layer.d/VkLayer_window_system_integration.json
}
