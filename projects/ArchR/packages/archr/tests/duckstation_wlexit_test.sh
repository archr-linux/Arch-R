#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)
#
# Host test for libduckstation-wlexit.so: wl_display_disconnect ends the EGL
# display made on that connection first, only when the process has libEGL,
# and still disconnects; start_duckstation.sh preloads it on libmali only.
#   bash projects/ArchR/packages/archr/tests/duckstation_wlexit_test.sh

# Checks are eval'd strings: variables are read only there.
# shellcheck disable=SC2016
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
PKG="$(dirname "$(dirname "${HERE}")")/emulators/standalone/duckstation-sa"
SHIM="${PKG}/sources/libduckstation-wlexit.c"
START="${PKG}/scripts/start_duckstation.sh"
T=$(mktemp -d)
FAILED=0
trap 'rm -rf "${T}"' EXIT

check() {
  if eval "$2"; then
    echo "ok   $1"
  else
    echo "FAIL $1"
    FAILED=1
  fi
}

CC=${CC:-cc}

# The shim, a fake libwayland-client and a fake libEGL.so.1 that log calls.
cat >"${T}/wl.c" <<'C'
#include <stdio.h>
void wl_display_disconnect(void *d) { fprintf(stderr, "disconnect %p\n", d); }
C
cat >"${T}/egl.c" <<'C'
#include <stdio.h>
#include <stdint.h>
void *eglGetPlatformDisplay(unsigned p, void *native, const intptr_t *a) {
  (void)a; fprintf(stderr, "get 0x%x %p\n", p, native); return native;
}
unsigned eglTerminate(void *d) { fprintf(stderr, "terminate %p\n", d); return 1; }
C
cat >"${T}/main.c" <<'C'
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>
void wl_display_disconnect(void *d);
int main(int argc, char **argv) {
  if (argc > 1 && strcmp(argv[1], "egl") == 0 && !dlopen("libEGL.so.1", RTLD_NOW | RTLD_GLOBAL))
    return 2;
  wl_display_disconnect((void *)0x1234);
  return 0;
}
C
${CC} -shared -fPIC -o "${T}/libwayland-client.so" "${T}/wl.c" &&
${CC} -shared -fPIC -o "${T}/libEGL.so.1" "${T}/egl.c" &&
${CC} -Wall -Wextra -Werror -shared -fPIC -o "${T}/libduckstation-wlexit.so" "${SHIM}" -ldl &&
${CC} -o "${T}/main" "${T}/main.c" -L"${T}" -lwayland-client -ldl -Wl,-rpath,"${T}"
check "the shim and the fakes build (warnings are errors)" '[ -x "${T}/main" ]'
check "the shim exports wl_display_disconnect" \
  'nm -D --defined-only "${T}/libduckstation-wlexit.so" | grep -q " T wl_display_disconnect$"'

WITH=$(LD_LIBRARY_PATH="${T}" LD_PRELOAD="${T}/libduckstation-wlexit.so" "${T}/main" egl 2>&1)
check "with libEGL: the Wayland display is asked for (0x31d8, the connection)" \
  'printf "%s\n" "${WITH}" | grep -qx "get 0x31d8 0x1234"'
check "with libEGL: terminate comes before disconnect" \
  '[ "$(printf "%s\n" "${WITH}" | grep -v ^get | tr "\n" " ")" = "terminate 0x1234 disconnect 0x1234 " ]'

WITHOUT=$(LD_LIBRARY_PATH="${T}" LD_PRELOAD="${T}/libduckstation-wlexit.so" "${T}/main" 2>&1)
check "without libEGL: only the disconnect, libEGL never loaded" \
  '[ "${WITHOUT}" = "disconnect 0x1234" ]'

# start_duckstation.sh: preload on libmali only, kept ahead of any other.
check "start script preloads the shim on libmali only" \
  'grep -q "\"\$(/usr/bin/gpudriver)\" = \"libmali\"" "${START}" && grep -q "WLEXIT=/usr/lib/libduckstation-wlexit.so" "${START}"'
check "start script keeps an LD_PRELOAD already set" \
  'grep -qF "LD_PRELOAD=\"\${WLEXIT}\${LD_PRELOAD:+:\${LD_PRELOAD}}\"" "${START}"'
check "the preload is set before DuckStation runs" \
  '[ "$(grep -n "export LD_PRELOAD" "${START}" | cut -d: -f1)" -lt "$(grep -n "duckstation-sa -fullscreen" "${START}" | cut -d: -f1)" ]'
check "package builds and installs the shim" \
  'grep -q "sources/libduckstation-wlexit.c" "${PKG}/package.mk" && grep -qF "libduckstation-wlexit.so \${INSTALL}/usr/lib/" "${PKG}/package.mk"'

exit "${FAILED}"
