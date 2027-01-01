#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)
#
# mesa-stub.sh: the library that stands in for the blob on panfrost must
# lead to the system's EGL and GLES by full path (the port's own libEGL.so.1
# is a link to it, so a bare name would find the stub again).
set -u
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d) || exit 1
trap 'rm -rf "${tmp:?}"' EXIT
fail=0
check() { if eval "$2"; then echo "ok: $1"; else echo "FAIL: $1"; fail=1; fi; }
mkdir "${tmp}/sys"
echo 'int eglGetDisplay(void){return 42;}' >"${tmp}/e.c"
echo 'void none(void){}' >"${tmp}/n.c"
cc -shared -fPIC "${tmp}/e.c" -Wl,-soname,libEGL.so.1 -o "${tmp}/sys/libEGL.so.1" || exit 1
for l in libGLESv2.so.2 libGLESv1_CM.so.1 libgbm.so.1; do cc -shared -fPIC "${tmp}/n.c" -Wl,-soname,"${l}" -o "${tmp}/sys/${l}"; done
sh "${here}/../scripts/mesa-stub.sh" cc "${tmp}/sys" "${tmp}/out/libmali.so.1"
d=$(readelf -d "${tmp}/out/libmali.so.1" 2>/dev/null)
check "soname is the blob's" 'echo "${d}" | grep -q "SONAME.*\[libmali.so.1\]"'
for l in libEGL.so.1 libGLESv2.so.2 libGLESv1_CM.so.1 libgbm.so.1; do
  check "needs ${l} by full path" 'echo "${d}" | grep -qF "[${tmp}/sys/${l}]"'
done
cat >"${tmp}/m.c" <<'C'
#include <dlfcn.h>
int main(void){void*h=dlopen("libEGL.so.1",RTLD_NOW|RTLD_LOCAL);int(*f)(void)=h?(int(*)(void))dlsym(h,"eglGetDisplay"):0;return f?f():1;}
C
cc "${tmp}/m.c" -o "${tmp}/m" -ldl
mkdir "${tmp}/shim"; ln -s "${tmp}/out/libmali.so.1" "${tmp}/shim/libEGL.so.1"
LD_LIBRARY_PATH="${tmp}/shim" "${tmp}/m"; rc=$?
check "a libEGL.so.1 link to it gives the system's eglGetDisplay" '[ "${rc}" = 42 ]'
# ${CC} is the build machine's compiler in a meson package: a stand-in for
# another machine than the blob's must stop the build.
printf '\177ELF\002\001\001\0\0\0\0\0\0\0\0\0\003\0\377\0' >"${tmp}/other"
check "stops when the blob is for another machine" \
  '! sh "${here}/../scripts/mesa-stub.sh" cc "${tmp}/sys" "${tmp}/o2/libmali.so.1" "${tmp}/other" 2>/dev/null'
check "goes on when it is the same machine" \
  'sh "${here}/../scripts/mesa-stub.sh" cc "${tmp}/sys" "${tmp}/o3/libmali.so.1" "${tmp}/sys/libEGL.so.1"'
exit "${fail}"
