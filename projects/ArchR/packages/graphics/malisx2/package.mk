# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)

PKG_NAME="malisx2"
PKG_VERSION="8d410bde46ff3f034ff9d1f1d1fcedd951540214"
PKG_LICENSE="MIT"
PKG_SITE="https://github.com/bmdhacks/malisx2"
PKG_URL="${PKG_SITE}/archive/${PKG_VERSION}.tar.gz"
PKG_DEPENDS_TARGET="toolchain cargo:host Mako:host pyyaml:host libdrm systemd expat zlib ${OPENGLES}"
PKG_LONGDESC="malisx2: Vulkan driver for Mali Bifrost/Valhall on Arm's kbase kernel driver, written for ARMSX2. Private ICD: only the programs that name it (VK_ICD_FILENAMES) load it."
PKG_TOOLCHAIN="meson"

# Mesa sources the driver compiles parts of (branch malisx2 of
# bmdhacks/armsx2-turnip): the commit malisx2's meson.build pins.
MALISX2_MESA_COMMIT="06333fd661117469915183a9acb1b403b4f6381b"
# Mesa refuses bindgen 0.72.0 (the toolchain's bindgen-cli); 0.72.1 is built
# here for this package only.
MALISX2_BINDGEN="0.72.1"
MALISX2_MESON="1.10.0"

PKG_MESON_OPTS_TARGET="-Dmeasurement=false -Dpoly=disabled"

post_unpack() {
  local tarball="${SOURCES}/${PKG_NAME}/armsx2-turnip-${MALISX2_MESA_COMMIT}.tar.gz"
  if [ ! -s "${tarball}" ]; then
    mkdir -p "${SOURCES}/${PKG_NAME}"
    curl -fL --retry 5 -o "${tarball}.part" \
      "https://github.com/bmdhacks/armsx2-turnip/archive/${MALISX2_MESA_COMMIT}.tar.gz"
    mv "${tarball}.part" "${tarball}"
  fi
  mkdir -p "${PKG_BUILD}/mesa"
  tar -xzf "${tarball}" -C "${PKG_BUILD}/mesa" --strip-components=1
}

pre_configure_target() {
  local rust_host
  case "${MACHINE_HARDWARE_NAME}" in
    aarch64) rust_host="aarch64-unknown-linux-gnu" ;;
    *)       rust_host="x86_64-unknown-linux-gnu" ;;
  esac

  # bindgen for the build machine, outside the target's compiler settings.
  if [ ! -x "${PKG_BUILD}/.bindgen/bin/bindgen" ]; then
    env -u CC -u CXX -u CFLAGS -u CXXFLAGS -u CPPFLAGS -u LDFLAGS -u PKG_CONFIG_PATH \
        -u PKG_CONFIG_LIBDIR -u PKG_CONFIG_SYSROOT_DIR \
      CARGO_HOME="${PKG_BUILD}/.cargo-home" CARGO_TARGET_DIR="${PKG_BUILD}/.bindgen-target" \
      cargo install --locked bindgen-cli --version "${MALISX2_BINDGEN}" \
        --root "${PKG_BUILD}/.bindgen" --target "${rust_host}"
  fi
  export PATH="${PKG_BUILD}/.bindgen/bin:${PATH}"
  export LIBCLANG_PATH="${TOOLCHAIN}/lib"
  # Our rustc target (aarch64-archr-linux-gnu) is a JSON spec, found by name.
  export RUST_TARGET_PATH="${TOOLCHAIN}/lib/rustlib/"
  # meson setup fetches eight small crates (subprojects/*.wrap) with the
  # toolchain's Python, which has no CA bundle of its own.
  [ -f /etc/ssl/certs/ca-certificates.crt ] && export SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt
  # The toolchain's meson (1.8.2) dies on Mesa's bindgen output inside
  # structured_sources (CustomTargetIndex has no subdir before 1.10): this
  # package configures with meson 1.10.0, run by the toolchain's Python.
  local mtar="${SOURCES}/${PKG_NAME}/meson-${MALISX2_MESON}.tar.gz"
  if [ ! -s "${mtar}" ]; then
    curl -fL --retry 5 -o "${mtar}.part" \
      "https://github.com/mesonbuild/meson/releases/download/${MALISX2_MESON}/meson-${MALISX2_MESON}.tar.gz"
    mv "${mtar}.part" "${mtar}"
  fi
  if [ ! -x "${PKG_BUILD}/.meson/bin/meson" ]; then
    mkdir -p "${PKG_BUILD}/.meson/src" "${PKG_BUILD}/.meson/bin"
    tar -xzf "${mtar}" -C "${PKG_BUILD}/.meson/src" --strip-components=1
    printf '#!/bin/sh\nexec "%s" "%s" "$@"\n' "${TOOLCHAIN}/bin/python3" \
      "${PKG_BUILD}/.meson/src/meson.py" > "${PKG_BUILD}/.meson/bin/meson"
    chmod 0755 "${PKG_BUILD}/.meson/bin/meson"
  fi
  export PATH="${PKG_BUILD}/.meson/bin:${PATH}"

  # The cross file the build makes names rustc without a target: kraid
  # (Rust) is built for the device, the proc-macro crates for the build
  # machine. bindgen runs libclang, which needs the sysroot named.
  cat > "${PKG_BUILD}/malisx2-cross.ini" <<EOF
[binaries]
rust = ['${TOOLCHAIN}/bin/rustc', '--target', '${TARGET_NAME}', '-C', 'target-cpu=${TARGET_CPU}']

[properties]
bindgen_clang_arguments = ['--sysroot=${SYSROOT_PREFIX}', '-I${SYSROOT_PREFIX}/usr/include']
EOF
  cat > "${PKG_BUILD}/malisx2-native.ini" <<EOF
[binaries]
rust = ['${TOOLCHAIN}/bin/rustc']
EOF
  PKG_MESON_OPTS_TARGET+=" --cross-file=${PKG_BUILD}/malisx2-cross.ini --native-file=${PKG_BUILD}/malisx2-native.ini"
}

makeinstall_target() {
  # Not in /usr/share/vulkan/icd.d: every Vulkan program would see a second
  # driver for the GPU. Programs that want it point VK_ICD_FILENAMES here.
  mkdir -p ${INSTALL}/usr/lib/malisx2
  cp -f $(find ${PKG_BUILD}/.${TARGET_NAME} -name libvulkan_malisx2.so -type f | head -n1) \
    ${INSTALL}/usr/lib/malisx2/libvulkan_malisx2.so
  ${TARGET_PREFIX}strip --strip-unneeded ${INSTALL}/usr/lib/malisx2/libvulkan_malisx2.so
  cat > ${INSTALL}/usr/lib/malisx2/malisx2_icd.json <<EOF
{
    "file_format_version": "1.0.1",
    "ICD": {
        "library_path": "/usr/lib/malisx2/libvulkan_malisx2.so",
        "api_version": "1.3.0"
    }
}
EOF
}
