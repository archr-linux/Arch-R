#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Exercise the same driver checks run before the game changes system state.
set -eu
script=$(dirname "$0")/../sources/scripts/runemu.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export AZAHAR_MALI_DEV=$tmp/mali0 AZAHAR_MALI_ICD=$tmp/mali.json AZAHAR_PANFROST=$tmp/panfrost
export PATH="$tmp:$PATH" PROBE="$tmp/vk"
cat >"$tmp/vulkaninfo" <<'END'
#!/bin/sh
test "$1" = --summary || exit 2
cat "$PROBE"
exit "${RESULT:-0}"
END
chmod +x "$tmp/vulkaninfo"
get_setting() { echo "$lang"; }
archr-toast() { echo "$*" >>"$tmp/toast"; }
eval "$(sed -n '/^function azahar_.*() {/,/^}/p' "$script")"
type azahar_vulkan >/dev/null
type azahar_driver_notice >/dev/null
type azahar_check_exit >/dev/null
missing() {
    if azahar_vulkan; then echo 'unexpected Vulkan support'; exit 1; fi
}
missing
touch "$AZAHAR_MALI_DEV" "$AZAHAR_MALI_ICD"
missing
echo '{}' >"$AZAHAR_MALI_ICD"
azahar_vulkan
echo 'ok libmali on the device with its ICD'
mkdir "$AZAHAR_PANFROST"
echo 'Vulkan Instance Version: 1.4.354' >"$PROBE"
missing
echo 'driverName = llvmpipe' >>"$PROBE"
missing
echo 'ok no software renderer or stale libmali files on panfrost'
printf 'GPU0:\n  apiVersion = 1.0.354\n  driverName = panvk\n' >"$PROBE"
azahar_vulkan
RESULT=1 missing
echo 'ok PanVK device required, including successful exit'
rm "$AZAHAR_MALI_DEV"
printf '  driverID = DRIVER_ID_MESA_PANVK\n' >"$PROBE"
azahar_vulkan
for lang in pt_BR en es ru de zh_CN; do
    azahar_driver_notice
    tail -1 "$tmp/toast" | grep -q 'error errors .*3DS.*libmali'
done
test "$(sort -u "$tmp/toast" | wc -l)" = 6
echo 'ok all six languages point to libmali'
grep -q 'azahar.*azahar_vulkan' "$script"
grep -q '^azahar_check_exit "${ret_error}"' "$script"
: >"$tmp/toast"
CORE=azahar
azahar_check_exit 0 1
azahar_check_exit 139 40
CORE=mgba azahar_check_exit 1 1
test ! -s "$tmp/toast"
azahar_check_exit 139 1
grep -q libmali "$tmp/toast"
echo 'ok only an early failure of Azahar on PanVK suggests switching the driver'
grep -q 'video_max_swapchain_images = "4"' "$script"
grep -q 'audio_rate_control_delta = "0.030000"' "$script"
