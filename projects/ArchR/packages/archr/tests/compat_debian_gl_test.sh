#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)
#
# host_gl of archr-compat-debian: the GL of the driver in use must reach the
# runtime with every library it needs newer than Debian's.
set -u
here=$(cd "$(dirname "$0")" && pwd)
script="${here}/../sources/scripts/archr-compat-debian"
tmp=$(mktemp -d) || exit 1
trap 'rm -rf "${tmp:?}"' EXIT
fail=0
check() { if eval "$2"; then echo "ok: $1"; else echo "FAIL: $1"; fail=1; fi; }

mkdir -p "${tmp}/usr/lib/mali" "${tmp}/usr/lib/gbm" "${tmp}/usr/lib/dri" \
  "${tmp}/usr/lib32/gbm" "${tmp}/usr/lib32/dri"
for f in libEGL_mesa.so.0 libgallium-26.2.7.so libgbm.so.1 libwayland-client.so.0 \
  libSDL2-2.0.so.0 libjpeg.so.8 libmali.so.1 mali/libEGL.so.1; do
  echo "${f}" >"${tmp}/usr/lib/${f}"
done
run() { # DRIVER
  printf '#!/bin/sh\necho %s\n' "$1" >"${tmp}/gpudriver"
  chmod +x "${tmp}/gpudriver"
  sed -n '/^host_gl() {/,/^}/p' "${script}" |
    sed -e "s#/usr/bin/gpudriver#${tmp}/gpudriver#; s#\([ \"]\)/usr/lib#\1${tmp}/usr/lib#g" >"${tmp}/f.sh"
  ( . "${tmp}/f.sh"; host_gl "${tmp}/gl-$1"; echo "${COMPAT_GBM:-}" >"${tmp}/gbm-$1"; echo "${COMPAT_DRI:-}" >"${tmp}/dri-$1" )
}
run panfrost
run libmali
check "panfrost: Mesa's EGL is there" '[ -L "${tmp}/gl-panfrost/libEGL_mesa.so.0" ]'
# Mesa 26.2 needs wl_fixes_interface (wayland 1.24); Debian 13 has 1.23 and
# the vendor library failed to load: "Could not get EGL display".
check "panfrost: with the wayland client Mesa was built against" '[ -L "${tmp}/gl-panfrost/libwayland-client.so.0" ]'
check "libmali: the blob is there" '[ -L "${tmp}/gl-libmali/libEGL.so.1" ] && [ -L "${tmp}/gl-libmali/libmali.so.1" ]'
check "libmali: no Mesa" '[ ! -e "${tmp}/gl-libmali/libEGL_mesa.so.0" ] && [ ! -L "${tmp}/gl-libmali/libEGL_mesa.so.0" ]'
# A 32-bit port (Oceanhorn) got only the 64-bit folder: "wrong ELF class",
# no GBM device and a SIGSEGV. Mesa tries each folder of the list.
host() { sed "s#${tmp}##g" "$1"; }
check "panfrost: GBM for 64 and 32 bits" '[ "$(host "${tmp}/gbm-panfrost")" = /.host/usr/lib/gbm:/.host/usr/lib32/gbm ]'
check "panfrost: DRI for 64 and 32 bits" '[ "$(host "${tmp}/dri-panfrost")" = /.host/usr/lib/dri:/.host/usr/lib32/dri ]'
check "libmali: no GBM folder" '[ -z "$(cat "${tmp}/gbm-libmali")" ]'
mv "${tmp}/usr/lib32" "${tmp}/no-lib32"
run panfrost
check "no 32-bit Mesa: only the 64-bit folder" '[ "$(host "${tmp}/gbm-panfrost")" = /.host/usr/lib/gbm ]'
exit "${fail}"
