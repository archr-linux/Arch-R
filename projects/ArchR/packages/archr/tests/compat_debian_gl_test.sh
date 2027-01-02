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
# PortMaster's westonwrap looks for libdrm.so, a name only Debian's -dev
# package has: without it Switchfin never drew here. Debian's own library.
mkdir -p "${tmp}/rt/.archr" "${tmp}/rt/usr/lib/aarch64-linux-gnu"
( . "${tmp}/f.sh"; host_gl "${tmp}/rt/.archr/gl" )
check "no libdrm in the runtime: no link" '[ ! -L "${tmp}/rt/.archr/gl/libdrm.so" ]'
: >"${tmp}/rt/usr/lib/aarch64-linux-gnu/libdrm.so.2"
( . "${tmp}/f.sh"; host_gl "${tmp}/rt/.archr/gl" )
check "libdrm.so is the runtime's libdrm.so.2" '[ "$(readlink "${tmp}/rt/.archr/gl/libdrm.so")" = /usr/lib/aarch64-linux-gnu/libdrm.so.2 ]'
# Ports for Debian 11 systems want OpenSSL 1.1, which Debian 13 left out:
# Switchfin ended at "libcrypto.so.1.1: cannot open shared object file".
mkdir -p "${tmp}/usr/lib/compat"
: >"${tmp}/usr/lib/compat/libcrypto.so.1.1"
: >"${tmp}/usr/lib/compat/libssl.so.1.1"
run panfrost
check "OpenSSL 1.1 is the system's" '[ -L "${tmp}/gl-panfrost/libcrypto.so.1.1" ] && [ -L "${tmp}/gl-panfrost/libssl.so.1.1" ]'
# sway's X lock names a process of outside; in here it must name a living
# one. A lock left by an ended server goes, also when its number is now
# another process's.
mkdir -p "${tmp}/rx/tmp/.X11-unix" "${tmp}/rx/run" "${tmp}/proc/4242" "${tmp}/proc/215"
echo sway >"${tmp}/proc/4242/comm"
echo kworker/0:1 >"${tmp}/proc/215/comm"
printf '%10d\n' 4242 >"${tmp}/rx/tmp/.X0-lock"
printf '%10d\n' 215 >"${tmp}/rx/tmp/.X1-lock"
printf '%10d\n' 999 >"${tmp}/rx/tmp/.X2-lock"
touch "${tmp}/rx/tmp/.X11-unix/X0" "${tmp}/rx/tmp/.X11-unix/X1"
(
  mount() { cp "$3" "$4"; }
  eval "$(sed -n '/^host_displays() {/,/^}/p; /^port_displays() {/,/^}/p; /^lock_pid() {/,/^}/p; /^drop_display() {/,/^}/p' "${script}")"
  host_displays "${tmp}/rx" "${tmp}/proc"
  ls -A "${tmp}/rx/tmp" "${tmp}/rx/tmp/.X11-unix" | grep X >"${tmp}/x-start"
  printf '%10d\n' 88 >"${tmp}/rx/tmp/.X1-lock"
  port_displays "${tmp}/rx"
)
check "the lock of a living X server names PID 1" '[ "$(tr -d " " <"${tmp}/rx/tmp/.X0-lock")" = 1 ]'
check "locks of ended servers go, sockets too" '[ "$(grep -cE "^(X[12]|\.X[12]-lock)$" "${tmp}/x-start")" = 0 ] && grep -qx X0 "${tmp}/x-start"'
check "what the port's own server left goes with it" '[ ! -e "${tmp}/rx/tmp/.X1-lock" ] && [ -e "${tmp}/rx/tmp/.X0-lock" ] && [ -e "${tmp}/rx/tmp/.X11-unix/X0" ]'
# Closing a port ends every program of its group, this script's helpers too:
# a lock read as nothing was taken for another server's and sway's socket
# went, while its lock, mounted over, stayed.
printf '%10d\n' 1 >"${tmp}/rx/tmp/.X0-lock"
(
  tr() { return 143; }
  cat() { return 143; }
  eval "$(sed -n '/^host_displays() {/,/^}/p; /^port_displays() {/,/^}/p; /^lock_pid() {/,/^}/p; /^drop_display() {/,/^}/p' "${script}")"
  port_displays "${tmp}/rx"
)
check "helpers ended by the closing: sway's socket stays" '[ -e "${tmp}/rx/tmp/.X11-unix/X0" ]'
touch "${tmp}/rx/tmp/.X11-unix/X0"
: >"${tmp}/rx/tmp/.X0-lock"
(
  eval "$(sed -n '/^host_displays() {/,/^}/p; /^port_displays() {/,/^}/p; /^lock_pid() {/,/^}/p; /^drop_display() {/,/^}/p' "${script}")"
  port_displays "${tmp}/rx"
)
check "an empty lock says nothing: its socket stays" '[ -e "${tmp}/rx/tmp/.X11-unix/X0" ]'
touch "${tmp}/rx/tmp/.X11-unix/X0"
printf '%10d\n' 77 >"${tmp}/rx/tmp/.X0-lock"
(
  rm() { # as with a mount over the lock: the rest goes
    local f r=0
    for f; do case "${f}" in -*) ;; *-lock) r=1 ;; *) command rm -f "${f}" ;; esac; done
    return "${r}"
  }
  eval "$(sed -n '/^host_displays() {/,/^}/p; /^port_displays() {/,/^}/p; /^lock_pid() {/,/^}/p; /^drop_display() {/,/^}/p' "${script}")"
  port_displays "${tmp}/rx"
)
check "a lock that cannot go keeps its socket" '[ -e "${tmp}/rx/tmp/.X11-unix/X0" ]'
# dbus-run-session: the port gets a bus and what it preloads; the system's
# programs do not, and the bus ends with the port.
mkdir -p "${tmp}/rt2/.archr/shims"
sed -n "/shims\/dbus-run-session\" <<'EOF'/,/^EOF/p" "${script}" | sed '1d;$d' |
  sed "s#/.archr/shims#${tmp}/rt2/.archr/shims#" >"${tmp}/rt2/dbus-run-session"
printf '#!/bin/sh\necho "[${LD_PRELOAD-}]" >"%s"\nsleep 60 >/dev/null 2>&1 &\necho "unix:path=/tmp/dbus-x,guid=1"\necho $!\necho $! >"%s"\n' "${tmp}/bus.preload" "${tmp}/bus.pid" \
  >"${tmp}/rt2/.archr/shims/dbus-daemon"
chmod +x "${tmp}/rt2/.archr/shims/dbus-daemon"
out=$(KEEP=preload LD_PRELOAD=/none.so sh "${tmp}/rt2/dbus-run-session" -- sh -c 'echo "${DBUS_SESSION_BUS_ADDRESS}|${KEEP}|$1"; exit 7' x "two words" 2>/dev/null)
rc=$?
check "the port gets its bus, its words and what it preloads" '[ "${out}" = "unix:path=/tmp/dbus-x,guid=1|preload|two words" ]'
# westonwrap's says "Crusty loaded by ..." where the address is read.
check "the bus starts without it" '[ "$(cat "${tmp}/bus.preload")" = "[]" ]'
check "and its exit code is kept" '[ "${rc}" = 7 ]'
check "the bus ends with the port" '! kill -0 "$(cat "${tmp}/bus.pid")" 2>/dev/null || [ "$(ps -o stat= -p "$(cat "${tmp}/bus.pid")" | cut -c1)" = Z ]'
exit "${fail}"
