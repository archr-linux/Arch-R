# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2019-present Team LibreELEC (https://libreelec.tv)
# Copyright (C) 2023 JELOS (https://github.com/JustEnoughLinuxOS)
# Copyright (C) 2024 ArchR (https://github.com/archr-linux/Arch-R)

PKG_NAME="libmali"
PKG_LICENSE="nonfree"
PKG_SITE="https://github.com/archr-linux/libmali"
PKG_VERSION="0fe30426b822699f0a660268a6040fdafce229d1"
# zip format makes extract very fast (<1s). tgz takes 20 seconds to scan the whole file
PKG_URL="${PKG_SITE}/archive/${PKG_VERSION}.zip"
PKG_DEPENDS_TARGET="toolchain libdrm patchelf:host gpudriver"
PKG_LONGDESC="OpenGL ES user-space binary for the ARM Mali GPU family"
PKG_TOOLCHAIN="meson"
PKG_PATCH_DIRS+=" ${DEVICE}"

# patchelf is incompatible with strip, but is needed to ensure apps call wrapped functions
PKG_BUILD_FLAGS="-strip"

case "${DEVICE}" in
  S922X)
    DRIVER_VERSION="r51p0"
    PKG_DEPENDS_TARGET+=" vulkan-wsi-layer vulkan-tools"
  ;;
  RK3588)
    DRIVER_VERSION="g13p0"
  ;;
  RK3326|RK3562)
    if [ "${ARCH}" = "aarch64" ]; then
      # Mali-G31 (RK3326) and G52 (RK3562) on libmali-next (JeffyCN mirrors): g29p1 user blob, the
      # hook made for it (EGL display fallback for every platform) and the
      # libMaliVulkan wrapper, with our vulkan-wsi-layer for Wayland. Pairs
      # with the r54p3 Bifrost kernel driver (mali-bifrost), which still
      # serves the 32-bit g24p0 below.
      LIBMALI_NEXT="yes"
      DRIVER_VERSION="g29p1"
      PKG_SITE="https://github.com/JeffyCN/mirrors"
      PKG_VERSION="bf621d15f009509557d6b28f81427651695cac20"
      PKG_URL="${PKG_SITE}/archive/${PKG_VERSION}.zip"
      PKG_DEPENDS_TARGET+=" vulkan-wsi-layer Python3:host"
      # The Vulkan driver is no use without the layer: pull it on update.
      PKG_PACMAN_DEPENDS="vulkan-wsi-layer"
    else
      # 32-bit GLES stays on g24p0 (lib32 bundles it): measured on the RG43V
      # PRO, the 32-bit g29p1 fills faster (1.3 against 1.8 ms) but takes
      # 17% longer with many draws (7.1 against 6.05 ms for 800) and 10% to
      # compile. Its Vulkan comes with the 64-bit package, see below.
      DRIVER_VERSION="g24p0"
    fi
  ;;
  *) # RK3566
    DRIVER_VERSION="g24p0"
  ;;
esac

case "${DISPLAYSERVER}" in
  wl)
    PLATFORM="wayland-gbm"
    PKG_DEPENDS_TARGET+=" wayland"
    ;;
  x11)
    PLATFORM="x11-gbm"
    ;;
  *)
    PLATFORM="gbm"
    ;;
esac

if [ "${LIBMALI_NEXT}" = "yes" ]; then
  # libmali-next: wrappers is a boolean; the g29p1 blob has no wl_egl_*, so
  # wayland's own libwayland-egl stays (no wrapper over it).
  PLATFORM=""
  PKG_MESON_OPTS_TARGET+=" -Darch=${ARCH} -Dgpu=${MALI_FAMILY} -Dversion=${DRIVER_VERSION} -Dplatform= \
                         -Dkhr-header=false -Dvendor-package=true -Dwrappers=true -Dhooks=true -Dwayland-egl=false"
else
  PKG_MESON_OPTS_TARGET+=" -Darch=${ARCH} -Dgpu=${MALI_FAMILY} -Dversion=${DRIVER_VERSION} -Dplatform=${PLATFORM} \
                         -Dkhr-header=false -Dvendor-package=true -Dwrappers=enabled -Dhooks=true"
fi


unpack() {
  mkdir -p "${PKG_BUILD}"
  cd "${PKG_BUILD}"
  pwd
  # Extract only what is needed
  LIBNAME="libmali-${MALI_FAMILY}-${DRIVER_VERSION}${PLATFORM:+-${PLATFORM}}.so"
  unzip -q "${SOURCES}/${PKG_NAME}/${PKG_SOURCE_NAME}" "*/hook/*" "*/include/*" "*/scripts/*" "*/meson*" "*/data/*" "*/${LIBNAME}"
  TOPDIR=$(ls -d */ | grep -v '^optimize_3/$' | head -1)
  mv "${TOPDIR}"* .
  rmdir "${TOPDIR}"
  if [ "${MALI_FAMILY}" = "meson" ]; then
    mv data/vulkan/mali_meson.json.in data/vulkan/mali.json.in
  fi
  ln -s lib optimize_3
}

pre_configure_target() {
  if [ "${LIBMALI_NEXT}" = "yes" ]; then
    # Ports that load the blob itself, past our libEGL.so.1 and its hook, get
    # their Wayland display from eglGetDisplay too.
    ${TOOLCHAIN}/bin/python3 "${PKG_DIR}/scripts/egl-display-fallback.py" \
      "${PKG_BUILD}"/lib/aarch64-linux-gnu/libmali-${MALI_FAMILY}-${DRIVER_VERSION}.so
    # meson links the wrappers with the hook and the hook with libmali, but
    # the toolchain's --as-needed drops both (they are reached by dlsym);
    # linking them for real replaces the patchelf below, whose relocated
    # .dynamic ldconfig reads as "truncated". g29p1 has no wl_egl_*, which
    # retroarch and GTK took from the old libmali: the wrappers bring
    # wayland's libwayland-egl along instead.
    TARGET_LDFLAGS+=" -Wl,--no-as-needed -lwayland-egl"
  fi
}

post_makeinstall_target() {
  rm -rf "${SYSROOT_PREFIX}/usr/include"   # all needed headers are installed by glvnd, mesa and wayland
  rm -rf "${INSTALL}/etc/ld.so.conf.d" "${SYSROOT_PREFIX}/etc/ld.so.conf.d"  # upstream installs ld.so config and we don't need it

  # IDK how libs in ubuntu package get these dependencies. Need to specify them manually here.
  if [ "${LIBMALI_NEXT}" != "yes" ]; then
    for lib in "${INSTALL}"/usr/lib*/mali/lib*.so.*; do
      patchelf --add-needed libmali-hook.so.1 "${lib}"
    done
    patchelf --add-needed libmali.so.1 "${INSTALL}"/usr/lib*/libmali-hook.so.1
  fi

  # x11 lib needed for some applications on the RK3588
  if [ ${DEVICE} = "RK3588" ] && [ ${TARGET_ARCH} = "aarch64" ]; then
      curl -Lo ${INSTALL}/usr/lib/libmali-${MALI_FAMILY}-${DRIVER_VERSION}-x11-gbm.so ${PKG_SITE}/raw/master/lib/aarch64-linux-gnu/libmali-${MALI_FAMILY}-${DRIVER_VERSION}-x11-gbm.so
  fi
  if [ "${LIBMALI_NEXT}" = "yes" ]; then
    # Our vulkan-wsi-layer package (patched for sway) replaces the prebuilt
    # one libmali-next ships, which lacks opaque composite alpha.
    rm -f "${INSTALL}"/usr/lib/libVkLayer_window_system_integration.so
    rm -rf "${INSTALL}"/usr/share/vulkan/implicit_layer.d
    # libMaliVulkan.so.1 lives in /usr/lib/mali, out of the loader's path.
    # Marked 64 so the 32-bit loader takes the _32 copy.
    if [ -f "${INSTALL}"/usr/share/vulkan/icd.d/mali.json ]; then
      sed -i 's#"library_path" *: *"libMaliVulkan.so.1"#"library_path" : "/usr/lib/mali/libMaliVulkan.so.1", "library_arch" : "64"#;
              s#"file_format_version" *: *"1.0.0"#"file_format_version" : "1.0.1"#' \
        "${INSTALL}"/usr/share/vulkan/icd.d/mali.json
      if [ "${DEVICE}" = "RK3562" ]; then
        # Vulkan for 32-bit programs (lib32's g24p0 has none): the 32-bit
        # g29p1 whole, under the name and manifest the RK3326 has them, so a
        # port that opens either finds it. Nothing else loads this file.
        # The mirror's patchelf left its build-id note pointer on the
        # program headers, and the driver crashes in vkCreateInstance.
        mkdir -p "${INSTALL}"/usr/lib32/mali
        cp "${PKG_BUILD}"/lib/arm-linux-gnueabihf/libmali-${MALI_FAMILY}-${DRIVER_VERSION}.so \
          "${INSTALL}"/usr/lib32/mali/libMaliVulkan.so.1
        chmod 755 "${INSTALL}"/usr/lib32/mali/libMaliVulkan.so.1
        ${TOOLCHAIN}/bin/python3 "${PKG_DIR}/scripts/fix-note-phdr.py" "${INSTALL}"/usr/lib32/mali/libMaliVulkan.so.1
        ln -sf libMaliVulkan.so.1 "${INSTALL}"/usr/lib32/mali/libMaliVulkan.so
        sed 's#/usr/lib/mali/#/usr/lib32/mali/#; s#"library_arch" : "64"#"library_arch" : "32"#' \
          "${INSTALL}"/usr/share/vulkan/icd.d/mali.json > "${INSTALL}"/usr/share/vulkan/icd.d/mali_32.json
      fi
    fi
  fi
  # What gpudriver binds over the blob on panfrost (/usr/lib32 on the arm pass).
  local STUB_DIR="/usr/lib"
  [ "${ARCH}" = "arm" ] && STUB_DIR="/usr/lib32"
  # Not ${CC}: in a meson package that is the build machine's compiler.
  sh "${PKG_DIR}/scripts/mesa-stub.sh" "${TARGET_PREFIX}gcc" "${STUB_DIR}" \
    "${INSTALL}${STUB_DIR}/mali-mesa/libmali.so.1" "${INSTALL}${STUB_DIR}/libmali.so.1" || die "libmali: no Mesa stand-in"
  # S922X - mali vulkan libs need moving
  if [ "${DEVICE}" = "S922X" ] && [ "${ARCH}" = "aarch64" ]; then
    mv "${INSTALL}"/usr/lib/mali/libMaliVulkan.* "${INSTALL}"/usr/lib/
  fi
}
