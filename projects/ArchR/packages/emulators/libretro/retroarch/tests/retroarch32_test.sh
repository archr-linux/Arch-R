#!/bin/bash
# Run without arguments to test the recipe, or pass the RK3326 and RK3562
# pacman packages to check the actual shipping files.
set -eo pipefail
export LC_ALL=C
PKG_DIR=$(cd "$(dirname "$0")/.." && pwd)
ROOT=$(mktemp -d)
trap 'rm -rf "$ROOT"' EXIT
die() { echo "$*" >&2; exit 1; }
if (( $# )); then
  [ "$#" = 2 ] || die "expected RK3326 and RK3562 packages"
  for board in RK3326 RK3562; do
    target=$ROOT/$board
    mkdir "$target"
    bsdtar xf "$1" -C "$target"
    shift
    for exe in retroarch retroarch32; do
      [ -x "$target/usr/bin/$exe" ] || die "$board: missing $exe"
    done
    readelf -h "$target/usr/bin/retroarch" | grep -Eq 'Machine: +AArch64'
    readelf -h "$target/usr/bin/retroarch32" | grep -Eq 'Machine: +ARM$'
    readelf -h "$target/usr/bin/retroarch32" | grep -Eq 'Class: +ELF32'
    for kind in audio video; do
      filters="$target/usr/share/retroarch/filters"
      for file in "$filters"/64bit/"$kind"/*.so; do
        readelf -h "$filters/32bit/$kind/${file##*/}" | grep -Eq 'Machine: +ARM$'
      done
    done
    echo "ok - $board includes both RetroArch frontends and ARM filters"
  done
  exit 0
fi
DISTRO=ArchR
ARCH=aarch64
PKG_BUILD=$ROOT/build
mkdir -p "$PKG_BUILD"/{gfx/video_filters,libretro-common/audio/dsp_filters}
touch "$PKG_BUILD"/{retroarch,retroarch.cfg,gfx/video_filters/sample.{so,filt},libretro-common/audio/dsp_filters/sample.{so,dsp}}
for DEVICE in RK3326 RK3562; do
  INSTALL=$ROOT/install-$DEVICE
  . "$PKG_DIR/package.mk"
  arm=$ROOT/build.$DISTRO-$DEVICE.arm/install_pkg
  mkdir -p "$arm/retroarch-stale/usr/bin"
  cp /bin/true "$arm/retroarch-stale/usr/bin/retroarch"
  if (makeinstall_target) >"$ROOT/log" 2>&1; then die "$DEVICE accepted a missing ARM build"; fi
  grep -q 'ARCH=arm' "$ROOT/log"
  mkdir -p "$arm/retroarch-$PKG_VERSION/usr/bin"
  cp /bin/true "$arm/retroarch-$PKG_VERSION/usr/bin/retroarch"
  if (makeinstall_target) >"$ROOT/log" 2>&1; then die "$DEVICE accepted a host executable"; fi
  grep -q 'ARCH=arm' "$ROOT/log"
  echo "ok - $DEVICE rejects missing, stale and non-ARM frontends"
done
