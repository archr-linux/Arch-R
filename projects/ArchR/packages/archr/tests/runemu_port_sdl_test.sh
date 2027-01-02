#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# port_sdl: ports whose own SDL has no Wayland are offered the system's
# (compat-port-sdl), and the Debian mode names the same files where it has them.
HERE="$(cd "$(dirname "$0")" && pwd)"
S="$(dirname "${HERE}")/sources/scripts"
FAILED=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1 (got '$2', expected '$3')"; FAILED=1; fi; }
eval "$(sed -n '/^function port_sdl() {/,/^}/p' "${S}/runemu.sh")"
eval "$(sed -n '/^host_port_sdl() {/,/^}/p' "${S}/archr-compat-debian")"
T=$(mktemp -d)
trap 'rm -rf "${T:?}"' EXIT
mkdir -p "${T}/usr/lib/archr" "${T}/usr/lib32/archr"
list="${T}/usr/lib/archr/port-sdl.so,${T}/usr/lib32/archr/port-sdl.so,${T}/usr/share/box64/lib/port-sdl.so"
run() { ( PORT_SDL_ROOT=${T}; unset SDL_DYNAMIC_API SDL3_DYNAMIC_API; [ -n "$1" ] && export SDL_DYNAMIC_API=$1; port_sdl; env | sed -n 's/^SDL3*_DYNAMIC_API=//p' | tr '\n' ' ' ); }
check "without the package: nothing set" "$(run)" ""
touch "${T}/usr/lib/archr/port-sdl.so"
check "SDL 2 and SDL 3 get both sizes" "$(run)" "${list} ${list} "
check "a chosen SDL stays" "$(run /x/libSDL2.so)" "/x/libSDL2.so "
inside() { ( unset SDL_DYNAMIC_API SDL3_DYNAMIC_API; [ -n "$1" ] && export SDL_DYNAMIC_API=$1 SDL3_DYNAMIC_API=$1; host_port_sdl; env | sed -n 's/^SDL3*_DYNAMIC_API=//p' | tr '\n' ' ' ); }
h=/.host/usr/lib/archr/port-sdl.so,/.host/usr/lib32/archr/port-sdl.so,/.host/usr/share/box64/lib/port-sdl.so
check "Debian mode: the files are in /.host" "$(inside /usr/lib/archr/port-sdl.so,/usr/lib32/archr/port-sdl.so,/usr/share/box64/lib/port-sdl.so)" "${h} ${h} "
check "Debian mode: a chosen SDL stays" "$(inside /x/libSDL2.so)" "/x/libSDL2.so /x/libSDL2.so "
check "Debian mode: unset stays unset" "$(inside)" ""
n=$(grep -cE '^ +port_sdl$' "${S}/runemu.sh"); check "ports call it" "${n}" 1
n=$(grep -cE '^ +host_port_sdl$' "${S}/archr-compat-debian"); check "the Debian mode calls it" "${n}" 1
exit "${FAILED}"
