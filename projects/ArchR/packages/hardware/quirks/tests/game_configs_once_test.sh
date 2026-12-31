#!/usr/bin/bash
# SPDX-License-Identifier: GPL-2.0
# A model's DraStic and mupen64plus profile goes in once: what the player
# saves in the emulator stays over the next boots (#137).
#   bash projects/ArchR/packages/hardware/quirks/tests/game_configs_once_test.sh
set -eu
pkg=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "${tmp:?}"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }

for model in "Powkiddy RGB10X:s1_f2" "Powkiddy RGB10:ogabe" "ODROID-GO Advance Black Edition:ogabe"; do
  name=${model%:*} ext=${model##*:}
  for upgrade in 0 1; do
    r="$tmp/$ext$upgrade${name// /}"
    mkdir -p "$r/usr/config/drastic/config" "$r/usr/local/share/mupen64plus" \
      "$r/usr/config/ppsspp/PSP/SYSTEM" "$r/storage/.config"
    echo default > "$r/usr/config/drastic/config/drastic.cfg"
    echo model > "$r/usr/config/drastic/config/drastic.cfg.$ext"
    echo default > "$r/usr/local/share/mupen64plus/mupen64plus.cfg"
    echo model > "$r/usr/local/share/mupen64plus/mupen64plus.cfg.$ext"
    : > "$r/usr/config/ppsspp/PSP/SYSTEM/controls.ini"
    sed -e "s#/storage/#$r/storage/#g" -e "s#/usr/config#$r/usr/config#g" \
        -e "s#/usr/local/share#$r/usr/local/share#g" \
        "$pkg/devices/$name/050-game_configs" > "$r/quirk"
    boot() { sh "$r/quirk" >/dev/null 2>&1 || :; }
    dr="$r/storage/.config/drastic/config/drastic.cfg"
    mu="$r/storage/.config/mupen64plus/mupen64plus.cfg"
    if [ "$upgrade" = 1 ]; then
      # An install the old quirk ran on: the profile is still beside it.
      cp -r "$r/usr/config/drastic" "$r/storage/.config/"
      cp -r "$r/usr/local/share/mupen64plus" "$r/storage/.config/"
      echo player > "$dr"; echo player > "$mu"
    else
      boot
      [ "$(cat "$dr")" = model ] || fail "$name: DraStic's profile"
      [ "$(cat "$mu")" = model ] || fail "$name: mupen64plus's profile"
      echo player > "$dr"; echo player > "$mu"
    fi
    boot; boot
    [ "$(cat "$dr")" = player ] || fail "$name ($upgrade): a boot undid DraStic's settings"
    [ "$(cat "$mu")" = player ] || fail "$name ($upgrade): a boot undid mupen64plus's settings"
  done
done
echo "game configs once: ok"
