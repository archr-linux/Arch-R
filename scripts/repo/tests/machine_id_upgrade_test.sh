#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Run from either distribution checkout. Use real libalpm in disposable roots.
set -euo pipefail
cd "$(dirname "$0")/../../.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
src="$tmp/build/install_pkg"
printf '[options]\nArchitecture = aarch64\nSigLevel = Never\n' > "$tmp/conf"
id=0123456789abcdef0123456789abcdef
pc() {
    unshare -r pacman --root "$r" --dbpath "$r/db" --cachedir "$r/cache" \
        --config "$tmp/conf" --logfile "$r/log" --noconfirm --assume-installed coreutils=9.6-2 "$@" >>"$r/out" 2>&1 ||
        { cat "$r/out"; exit 1; }
}
newroot() {
    r="$tmp/$1"
    mkdir -p "$r"/{etc,db,cache,usr/bin,tmp}
    ln -s usr/bin "$r/bin"
    local bin lib
    for bin in /usr/bin/{bash,ln,mv,cp,rm}; do
        cp "$bin" "$r/usr/bin/"
        for lib in $(ldd "$bin" | grep -o '/[^ ]*'); do
            [[ -f $r$lib ]] || cp -L --parents "$lib" "$r"
        done
    done
    ln -s bash "$r/usr/bin/sh"
}
check_id() {
    if grep -Eq "error:|failed to execute|syntax error|too many arguments|command not found" "$r/out"; then cat "$r/out"; exit 1; fi
    [[ ! -e $r/etc/.archr-machine-id ]]
    [[ -f $r/etc/machine-id && $(cat "$r/etc/machine-id") == "$id" ]] ||
        { echo "FAIL lost machine-id in $r"; tail -15 "$r/out"; exit 1; }
}
for pkg in busybox dbus; do
    case $pkg in busybox) ver=1.36.1;; dbus) ver=1.16.2;; esac
    d="$src/$pkg-$ver"
    mkdir -p "$d/etc" "$tmp/stamps/$pkg"
    touch "$tmp/stamps/$pkg/install_target" "$d/etc/machine-id" "$d/etc/$pkg.conf"
    printf 'INFO_PKG_NAME="%s"\n' "$pkg" > "$d/.archr-package"
    # Legacy archives both own the empty file. The generator must filter
    # it even when a rebuild starts with one of these stale install trees.
    printf 'pkgname = %s\npkgver = %s-1\narch = aarch64\n' "$pkg" "$ver" > "$d/.PKGINFO"
    (cd "$d" && tar -czf "$tmp/$pkg.pkg.tar.gz" .PKGINFO etc)
done
SIGNER='' BUILD_DIR="$tmp/build" OUT_DIR="$tmp/new" bash scripts/repo/gen-pacman-repo >"$tmp/build.log" 2>&1
bash scripts/repo/gen-image-localdb "$src" "$tmp/stamps" test "$tmp/seed.tar.gz"
for first in busybox dbus; do
    second=busybox
    [[ $first == busybox ]] && second=dbus
    newroot "$first"
    pc -U "$tmp/busybox.pkg.tar.gz"
    pc -U --overwrite etc/machine-id "$tmp/dbus.pkg.tar.gz"
    echo "$id" > "$r/etc/machine-id"
    for pkg in "$first" "$second" "$first"; do
        pc -U "$tmp/new/$pkg-"*.pkg.tar.zst
        check_id
    done
    echo "ok $first first and reinstall"
done
newroot both
pc -U "$tmp/busybox.pkg.tar.gz"
pc -U --overwrite etc/machine-id "$tmp/dbus.pkg.tar.gz"
echo "$id" > "$r/etc/machine-id"
pc -U "$tmp/new/"*.pkg.tar.zst
check_id
newroot fresh
pc -U "$tmp/new/"*.pkg.tar.zst
[[ ! -e $r/etc/machine-id ]]
tar -xOf "$tmp/seed.tar.gz" --wildcards 'local/*/files' > "$tmp/files"
! grep -qx 'etc/machine-id' "$tmp/files" || exit 1
for archive in "$tmp/new/"*.pkg.tar.zst; do
    tar -tf "$archive" > "$tmp/list"
    ! grep -qx 'etc/machine-id' "$tmp/list" || exit 1
done
echo "ok joint upgrade, fresh install, archives and image database"

# A power cut after unlink and before post_upgrade must not change the
# identity on next boot. Exercise the exact recovery branch in the initramfs.
init=projects/ArchR/packages/sysutils/busybox/scripts/init
sed -n '/^if .*sysroot\/etc\/machine-id /,/^fi$/p' "$init" |
    sed "s|/sysroot/|$r/|g; s|/usr/bin/busybox mv|mv|" > "$tmp/recover"
echo "$id" > "$r/etc/.archr-machine-id"
sh "$tmp/recover"
check_id
echo stale > "$r/etc/.archr-machine-id"
sh "$tmp/recover"
[[ $(cat "$r/etc/machine-id") == "$id" ]]
echo "ok pre-boot recovery never overwrites a non-empty machine ID"
