#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Exercise the scriptlet from a pacman archive, never the host service manager.
set -eu
cd "$(dirname "$0")/../../.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
src="$tmp/build/install_pkg/arch-player-1.0"
mkdir -p "$src/usr/bin"
echo 'INFO_PKG_NAME="arch-player"' > "$src/.archr-package"
touch "$src/usr/bin/archr-playerd"
SIGNER='' BUILD_DIR="$tmp/build" OUT_DIR="$tmp/out" bash scripts/repo/gen-pacman-repo >"$tmp/log" 2>&1 || { cat "$tmp/log"; exit 1; }
tar -xOf "$tmp/out/"arch-player-*.pkg.tar.zst .INSTALL >"$tmp/install"
tar -xOf "$tmp/out/"arch-player-*.pkg.tar.zst .PKGINFO > "$tmp/info"
grep -qx "replaces = gmu" "$tmp/info"
grep -qx "conflict = gmu" "$tmp/info"
. "$tmp/install"
systemctl() {
    echo "$*" >>"$tmp/actions"
    case "$*" in
        'is-active --quiet sway.service') test "$session" = active ;;
        'is-active --quiet archr-playerd.service') test "$player" = active ;;
        'daemon-reload'|'enable archr-playerd.service'|'start --no-block archr-playerd.service') return 0 ;;
        *) echo "unexpected command: $*" >&2; exit 1 ;;
    esac
}
for action in post_install post_upgrade; do
    for session in inactive active; do
        for player in inactive active; do
            : > "$tmp/actions"
            "$action" 2 1
            grep -qx daemon-reload "$tmp/actions"
            grep -qx 'enable archr-playerd.service' "$tmp/actions"
            expected=0
            if [[ $session == active && $player == inactive ]]; then expected=1; fi
            [[ $(grep -cx 'start --no-block archr-playerd.service' "$tmp/actions") == "$expected" ]]
        done
    done
    echo "ok $action starts only a stopped daemon under active Sway"
done
