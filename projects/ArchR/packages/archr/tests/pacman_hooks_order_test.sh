#!/bin/bash
# The SDL2 mounts go back after the GPU driver's: archr-sdl-bind tells
# libmali by its libEGL mount, which archr-gpu-bind lifts and restores in a
# transaction that touches both (lib32 and SDL2 together). pacman runs the
# hooks in the order of their file names.
set -eu
cd "$(dirname "$0")/../sources/pacman-hooks"
order=$(LC_ALL=C ls | grep -E -- '-archr-(gpu|sdl)-bind\.hook$' | sed 's/^[0-9]*-//' | tr '\n' ' ')
[ "${order}" = "archr-gpu-bind.hook archr-sdl-bind.hook " ] ||
  { echo "FAIL: SDL2 is bound before the GPU driver: ${order}"; exit 1; }
echo "ok: the GPU driver's mounts come back before SDL2's"
