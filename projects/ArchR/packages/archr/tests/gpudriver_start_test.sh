#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Exercise 003 and gpudriver --start with a private PATH and fake devices.
set -eu
gpu=$(cd "$(dirname "$0")/../../graphics/gpudriver" && pwd)
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
export root
conf=$root/storage/.config
cache=$root/storage/.cache
status=$root/sys/class/drm/card0-DSI-1/status
pan=$root/sys/bus/platform/drivers/panfrost
log=$conf/gpudriver.log
events=$root/events
mkdir -p "$root"/{bin,etc/profile.d,dev,usr/bin,usr/{lib,lib32}/{mali,glesonly},usr/share/vulkan/icd.d} \
    "$cache" "$pan" "${status%/*}"
echo connected >"$status"
echo libmali >"$root/driver"
echo libmali >"$cache/ld.so.cache.driver"
touch "$cache/ld.so.cache" "$root/dev/mali0" "$root/usr/share/vulkan/icd.d/panfrost_icd.aarch64.json"
touch "$root"/usr/{lib,lib32}/mali/{libEGL,libGLESv2}.so "$root"/usr/{lib,lib32}/glesonly/libSDL2.so
ln -s libEGL.so "$root/usr/lib/mali/alias.so"
mkdir -p "$root"/usr/{lib,lib32}/mali-mesa
touch "$root"/usr/{lib,lib32}/{libmali.so.1,mali-mesa/libmali.so.1}
sed "s|/usr/bin/gpudriver|$root/usr/bin/gpudriver|" "$gpu/autostart/003-gpudriver" >"$root/start"
sed -E -e "s@/(storage|etc|sys|usr|flash)/@$root/\\1/@g" -e "s@/dev/mali0@$root/dev/mali0@g" \
    -e 's/@DEFAULT_DRIVER@/libmali/g;s/@PAN@/panfrost/g;s/@DTB_OVERLAY_GPU@//g' \
    "$gpu/sources/bin/gpudriver" >"$root/usr/bin/gpudriver"
# The target uses Bash as /bin/sh, including when the helper has a sh shebang.
sed -i '1s|^#!/bin/sh$|#!/bin/bash --posix|' "$root/usr/bin/gpudriver"
chmod +x "$root/usr/bin/gpudriver"
cat >"$root/etc/profile.d/001-functions" <<'EOF'
get_setting() { [[ $1 == gpu.driver ]] && cat "$root/driver"; }
set_setting() { [[ $1 == gpu.driver ]] && echo "$2" >"$root/driver"; }
EOF
for cmd in cat rm grep find tail head ls seq wc sleep; do
    ln -s "/usr/bin/$cmd" "$root/bin/$cmd"
done
cat >"$root/bin/stub" <<'EOF'
#!/bin/bash
cmd=${0##*/}
echo "$cmd $*" >>"$root/events"
case "$cmd" in
    mkdir|dirname|date|bash) exec "/usr/bin/$cmd" "$@" ;;
    dd)
        [[ $1 == "of=$root/storage/.config/gpudriver.attempting" && $2 == oflag=sync ]] || exit 1
        cat >"${1#of=}" ;;
    modprobe)
        echo "probe $1 with $(cat "$root/storage/.config/gpudriver.attempting")" >>"$root/events" ;;
    mount)
        if [[ $# == 0 ]]; then
            [[ ! -f $root/mounts ]] || cat "$root/mounts"
        elif [[ $# != 3 || $1 != --bind ]]; then
            echo bad-arguments >>"$root/events"
            exit 1
        elif [[ $2 == "$root/usr/lib/mali/libEGL.so" && -f $root/fail-bind ]]; then
            echo 'bind failed' >&2
            exit 1
        fi ;;
    sync) [[ -e $root/storage/.config/gpudriver.attempting ]] || echo cleared >>"$root/events" ;;
    ldconfig) [[ ! -e $root/fail-cache ]] ;;
    dmesg) echo 'mali diagnostic' ;;
esac
EOF
chmod +x "$root/bin/stub"
for cmd in mkdir dirname date bash dd modprobe lsmod mount umount sync ldconfig dmesg; do
    ln -s stub "$root/bin/$cmd"
done
expect() { grep -Fqx -- "$2" "$1" || { echo "Missing $2 in $1"; cat "$1"; exit 1; }; }
run() {
    : >"$events"
    PATH="$root/bin" /bin/bash "$root/start" 2>"$root/err"
    expect "$events" cleared
    if grep -q '^bad-arguments$' "$events"; then exit 1; fi
    [[ ! -e $conf/gpudriver.attempting ]]
}
run
expect "$events" 'probe mali_kbase with libmali'
for lib in "$root"/usr/{lib,lib32}; do
    for name in libEGL.so libGLESv2.so; do
        expect "$events" "mount --bind $lib/mali/$name $lib/$name"
    done
    expect "$events" "mount --bind $lib/glesonly/libSDL2.so $lib/libSDL2.so"
    expect "$events" "mount --bind /dev/null $lib/libGL.so"
done
expect "$events" "mount --bind /dev/null $root/usr/share/vulkan/icd.d/panfrost_icd.aarch64.json"
[[ $(grep -c '^mount --bind ' "$events") == 9 && $(grep -c '^ldconfig ' "$events") == 0 ]]
[[ $(grep -Ec '^[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2} gpudriver: ' "$log") == 5 ]]
grep -q 'libmali bound OK' "$log"
if grep -E '^(bash|dirname|date) ' "$events" || [[ $(grep -c '^mkdir ' "$events") != 1 ]]; then
    echo 'Unexpected per-file shells or per-record helpers'
    exit 1
fi

# A failed bind still reports the error and allows subsequent mounts.
touch "$root/fail-bind" "$root/usr/lib/mali/libMaliVulkan.so.1" "$root"/usr/{lib,lib32}/mali/libwayland-egl.so
mkdir "$root/usr/lib/mali/sub dir"
touch "$root/usr/lib/mali/sub dir/lib test.so"
run
expect "$root/err" 'bind failed'
expect "$events" "mount --bind $root/usr/lib/mali/sub dir/lib test.so $root/usr/lib/sub dir/lib test.so"
expect "$events" "mount --bind $root/usr/lib32/glesonly/libSDL2.so $root/usr/lib32/libSDL2.so"
[[ ! -e $root/usr/lib/mali/libwayland-egl.so && -e $root/usr/lib32/mali/libwayland-egl.so ]]
rm "$root/fail-bind"
printf 'dev on %s/usr/lib/%s\n' "$root" libEGL.so "$root" libSDL2.so >"$root/mounts"
echo panfrost >"$root/driver"
echo panfrost >"$conf/gpudriver.attempting"
echo panfrost >"$cache/ld.so.cache.driver"
run
expect "$events" 'probe mali_kbase with libmali'
[[ $(grep -c '^mount --bind ' "$events") == 3 ]]
expect "$events" 'ldconfig -X'
expect "$cache/ld.so.cache.driver" libmali
expect "$root/driver" libmali
grep -q 'previous boot crashed while loading panfrost' "$log"

# A missing cache must be rebuilt even if its driver marker matches.
rm "$cache/ld.so.cache"
run
expect "$events" 'ldconfig -X'
touch "$cache/ld.so.cache"

rm "$root/dev/mali0"
touch "$pan/ff400000.gpu"
# libmali's Vulkan manifests, 64-bit and lib32's 32-bit, must be hidden from
# the loader while panfrost drives the GPU.
mkdir -p "$root/usr/share/vulkan/implicit_layer.d"
touch "$root"/usr/share/vulkan/icd.d/mali{,_32}.json \
      "$root"/usr/share/vulkan/implicit_layer.d/VkLayer_window_system_integration{,_32}.json
run
expect "$events" 'probe panfrost with libmali'
for f in icd.d/mali.json icd.d/mali_32.json implicit_layer.d/VkLayer_window_system_integration.json \
         implicit_layer.d/VkLayer_window_system_integration_32.json; do
    expect "$events" "mount --bind /dev/null $root/usr/share/vulkan/$f"
done
# A port that links libEGL.so.1 to the blob gets Mesa through it.
for lib in "$root"/usr/{lib,lib32}; do
    expect "$events" "mount --bind $lib/mali-mesa/libmali.so.1 $lib/libmali.so.1"
done
rm "$root"/usr/share/vulkan/icd.d/mali{,_32}.json "$root"/usr/share/vulkan/implicit_layer.d/*.json
expect "$events" 'ldconfig -X'
expect "$cache/ld.so.cache.driver" panfrost
expect "$root/driver" panfrost
grep -q 'fallback to panfrost succeeded' "$log"

# A failed panfrost probe must still recover via libmali.
rm "$pan/ff400000.gpu"
touch "$root/dev/mali0"
printf 'dev on %s/usr/%s/libmali.so.1.10.0\n' "$root" lib "$root" lib32 >>"$root/mounts"
run
# The blob comes back before libmali uses it.
expect "$events" "umount $root/usr/lib/libmali.so.1 $root/usr/lib32/libmali.so.1"
expect "$events" 'probe mali_kbase with panfrost'
expect "$root/driver" libmali
expect "$cache/ld.so.cache.driver" libmali
grep -q 'fallback to libmali succeeded' "$log"

echo panfrost >"$cache/ld.so.cache.driver"
echo disconnected >"$status"
echo libmali >"$root/driver"
touch "$root/fail-cache"
run
grep -q 'fallback to panfrost ALSO FAILED' "$log"
expect "$log" 'mali diagnostic'
expect "$root/driver" libmali
expect "$events" 'ldconfig -X'
expect "$cache/ld.so.cache.driver" panfrost
echo 'PASS gpudriver binds, logging, crash detection, fallback and cache'
