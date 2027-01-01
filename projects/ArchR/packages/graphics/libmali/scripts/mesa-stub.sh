#!/bin/sh
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)
#
# mesa-stub.sh CC LIBDIR OUT [BLOB]
#
# A libmali.so.1 with no code that leads to the system's EGL, GLES and GBM.
# gpudriver binds it over the blob while panfrost drives the GPU: ports that
# link their own libEGL.so.1 and libGLESv2.so.2 to the blob whenever the
# file exists (Need for Speed: Most Wanted) then get Mesa instead of a
# driver that has no device. LIBDIR is where the libraries are on the
# console; they are needed by full path, as the port's libEGL.so.1 is a link
# to this very file. With BLOB, OUT must be for the same machine.
set -e
cc=$1 libdir=$2 out=$3
tmp=$(mktemp -d)
trap 'rm -rf "${tmp:?}"' EXIT
: >"${tmp}/empty.c"
deps=""
for so in libEGL.so.1 libGLESv2.so.2 libGLESv1_CM.so.1 libgbm.so.1; do
  "${cc}" -shared -nostdlib "${tmp}/empty.c" -Wl,-soname,"${libdir}/${so}" -o "${tmp}/${so}"
  deps="${deps} ${tmp}/${so}"
done
mkdir -p "${out%/*}"
# shellcheck disable=SC2086
"${cc}" -shared -nostdlib "${tmp}/empty.c" -Wl,-soname,libmali.so.1 \
  -Wl,--no-as-needed ${deps} -o "${out}"
machine() { od -An -tx1 -j4 -N1 "$1"; od -An -tx1 -j18 -N2 "$1"; }
if [ -n "$4" ] && [ "$(machine "${out}")" != "$(machine "$4")" ]; then
  echo "mesa-stub: ${out} is not for the machine of $4" >&2
  exit 1
fi
