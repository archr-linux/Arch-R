#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Keep both generators and the active boot choice in step on AISLPC.
set -Eeu
trap 'printf "FAIL %s:%d (exit %d) %s\n" "${BASH_SOURCE[0]}" "$LINENO" "$?" "$BASH_COMMAND" >&2' ERR
cd "$(dirname "$0")/../../.."
for tool in vercmp xmlstarlet repo-add; do
    command -v "$tool" >/dev/null || { echo "SKIP: missing $tool"; exit 0; }
done
tmp=$(mktemp -d)
# Generators and repo-add may report errors on stdout. Keep their output
# on failure, including when errexit stops us before the first assertion.
cleanup() {
    local rc=$?
    if (( rc != 0 )) && [[ -s $tmp/build.log ]]; then
        cat "$tmp/build.log" >&2
    fi
    rm -rf "$tmp"
    exit "$rc"
}
trap cleanup EXIT
build="$tmp/build.ArchR-RK3562.aarch64"
stamps="$build/stamps"
(
    DEVICE=RK3562
    PROJECT_DIR=$PWD/projects PROJECT=ArchR
    CONFIGXML=$PWD/projects/ArchR/config.xml
    PKG_DIR=$PWD/projects/ArchR/devices/RK3562/packages/u-boot
    DISTRO_BOOTLABEL=ARCHR DISTRO_ROOTLABEL=SYSTEM DISTRO_DISKLABEL=STORAGE EXTRA_CMDLINE=quiet
    . "$PKG_DIR/package.mk"
    INSTALL="$build/install_pkg/$PKG_NAME-$PKG_VERSION"
    makeinstall_target >"$tmp/build.log"
    echo 'INFO_PKG_NAME="u-boot"' >"$INSTALL/.archr-package"
    mkdir -p "$stamps/u-boot"
    touch "$stamps/u-boot/install_target"
)
# A staged package from an older build has no device metadata.
unset DEVICE
bash scripts/repo/gen-image-localdb "$build/install_pkg" "$stamps" test "$tmp/image.tar.gz" >>"$tmp/build.log"
SIGNER='' BUILD_DIR="$build" OUT_DIR="$tmp/repo" bash scripts/repo/gen-pacman-repo >>"$tmp/build.log"
version_of() { tar -xOzf "$1" --wildcards "$2" | awk '/^%VERSION%$/ {getline; print; exit}'; }
image=$(version_of "$tmp/image.tar.gz" 'local/u-boot-*/desc')
repo=$(version_of "$tmp/repo/archr.db" 'u-boot-*/desc')
[[ $repo == "$image" ]] || { echo "FAIL repo $repo vs image $image"; exit 1; }
[[ $(vercmp "$repo" 2025.04-1) == 1 ]] || { echo "FAIL $repo does not upgrade 2025.04-1"; exit 1; }
echo "ok image and repo agree on u-boot $repo"

# An incremental repo may stage packages under an arbitrary path.
# Its recorded device wins over the environment and the generic recipe.
(
    . scripts/repo/pkg-identity
    moved=$tmp/staging/install_pkg/u-boot-1.0
    mkdir -p "$moved"
    printf '%s\n' 'INFO_PKG_NAME="u-boot"' 'INFO_PKG_DEVICE="RK3562"' >"$moved/.archr-package"
    DEVICE=RK3326 pkg_identity "$moved"
    [[ $version-$pkgrel == "$repo" && $fileversion == 1.0 ]]
    echo "ok relocated package keeps device identity and epoch-free filename"

    # Keep the old pacman name for letter-prefixed versions, but read
    # revision metadata from the corresponding device, never a sibling.
    other=$tmp/build.ArchR-RK3326.aarch64/install_pkg/u-boot-v2025.10
    mkdir -p "$other"
    echo 'INFO_PKG_NAME="u-boot"' >"$other/.archr-package"
    pkg_identity "$other"
    [[ $name == u-boot-v2025.10 && $relmk == projects/ArchR/devices/RK3326/packages/u-boot/package.mk ]] ||
        { echo "FAIL wrong RK3326 recipe: $relmk"; exit 1; }
    echo "ok RK3326 keeps its name and recipe"
)

root="$tmp/root"
mkdir -p "$root/flash/extlinux" "$root/flash/dtbs"
tar -xf "$tmp/repo/"u-boot-*.pkg.tar.zst -C "$root" usr/share/bootloader
profiles="$root/usr/share/bootloader/extlinux"
grep -Fxq '  FDT /dtbs/rk3562-aislpc-rg43h-pro.dtb' "$profiles/extlinux.conf.rg43h-pro"
# The packaged default is V. A card may instead have the H, a rotated
# Mini or a user-edited command line. A kernel update also runs the hook.
mkdir -p "$root/usr/share/bootloader/device_trees"
for board in rg43v-pro rg43h-pro rg52-mini; do
    dtb=rk3562-aislpc-$board.dtb
    echo old >"$root/flash/dtbs/$dtb"
    echo new >"$root/usr/share/bootloader/device_trees/$dtb"
    cp "$profiles/extlinux.conf.$board" "$tmp/expected"
    sed -i '/APPEND /s/$/ user_choice=1/' "$tmp/expected"
    cp "$tmp/expected" "$root/flash/extlinux/extlinux.conf"
    ARCHR_FLASH_SYNC_ROOT="$root" sh projects/ArchR/packages/archr/sources/scripts/archr-flash-sync >/dev/null
    cmp "$tmp/expected" "$root/flash/extlinux/extlinux.conf"
    [[ $(<"$root/flash/dtbs/$dtb") == new ]]
    echo "ok $board DTB updated, active profile and options preserved"
done
