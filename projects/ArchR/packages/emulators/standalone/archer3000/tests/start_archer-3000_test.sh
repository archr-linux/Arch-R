#!/usr/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Host regression test. Run with bash, without a console or game files.
set -eu
pkg=$(cd "$(dirname "$0")/.." && pwd)
archr="$pkg/../../../archr"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/usr/config/archer-3000/PSP/SYSTEM" "$tmp/usr/bin" "$tmp/usr/lib" "$tmp/sys/module/panfrost"
cp "$pkg/sources/RK3326/"*.ini "$tmp/usr/config/archer-3000/PSP/SYSTEM/"
echo VK_KHR_wayland_surface > "$tmp/usr/lib/libSDL3.so.0"
export tmp
cat > "$tmp/profile" <<PROFILE
. "$archr/profile.d/001-functions"
J_CONF="$tmp/system.cfg"
set_kill() { echo "\$*" > "$tmp/kill"; }
PROFILE
cat > "$tmp/usr/bin/archer-3000" <<'STUB'
#!/usr/bin/bash
set -eu
[[ -z "${PPSSPP_ARM64_PGO:-}" && "$PPSSPP_VULKAN_DRIVER_CACHE" = 1 ]]
printf '%s\n' "$@" > "$tmp/args"
STUB
chmod +x "$tmp/usr/bin/archer-3000"
sed -e "s#^\\. /etc/profile#. $tmp/profile#" -e "s#/storage/#$tmp/storage/#g" \
    -e "s#/usr/#$tmp/usr/#g" -e "s#/sys/module/#$tmp/sys/module/#g" \
    "$pkg/scripts/start_archer-3000.sh" > "$tmp/start"

# Exercise the dispatch used by EmulationStation, including the stock core.
sed -n '/^case ${EMULATOR} in$/,/^esac$/p' "$archr/sources/scripts/runemu.sh" > "$tmp/dispatch"
GAME_FILE="/roms/psp/A Game (USA).iso"
PLATFORM=psp
RUN_SHELL=echo
dispatch() {
  local EMULATOR=$1 CORE=$2 RUNTHIS=
  . "$tmp/dispatch"
  eval "$RUNTHIS"
}
[[ "$(dispatch archer-3000 archer-3000)" = "/usr/bin/start_archer-3000.sh $GAME_FILE psp" ]]
[[ "$(dispatch ppsspp ppsspp-arch)" = "/usr/bin/start_ppsspp.sh $GAME_FILE psp" ]]

launch() {
  printf '%s\n' "$@" > "$tmp/system.cfg"
  PPSSPP_ARM64_PGO=1 bash "$tmp/start" "$GAME_FILE" "$PLATFORM"
  grep -Fxq -- "$GAME_FILE" "$tmp/args"
}
has() { grep -Fxq -- "$1" "$tmp/args" || { echo "Missing $1" >&2; exit 1; }; }
sys="$tmp/storage/.config/archer-3000/PSP/SYSTEM"
launch
has "--memstick=$tmp/storage/.config/archer-3000"
has --pause-menu-exit
[[ "$(cat "$tmp/kill")" = "set -9 archer-3000" ]]
[[ ! -e "$tmp/storage/.config/ppsspp" ]]
grep -Fxq 'Exit App = 10-196:10-197' "$sys/controls.ini"
grep -Fxq 'GraphicsBackend = 3 (VULKAN)' "$sys/ppsspp.ini"
grep -Fxq 'AutoPGO = False' "$sys/ppsspp.ini"
grep -Fxq 'AutoWarmup = True' "$sys/ppsspp.ini"
grep -Fxq 'FrameSkip = 0' "$sys/ppsspp.ini"
grep -Fxq 'SkipBufferEffects = False' "$sys/ppsspp.ini"
grep -Fxq 'UIScaleFactor = -4' "$sys/ppsspp.ini"
cp "$tmp/args" "$tmp/default"
# The menu's scale on a config from before it: PPSSPP's own (-1) or none
# becomes -4 once; one the player chose stays.
scale() { sed -n 's/^UIScaleFactor = //p' "$sys/ppsspp.ini"; }
rm -f "$sys/.archr-ui-scale-v1"
sed -i 's/^UIScaleFactor = .*/UIScaleFactor = -1/' "$sys/ppsspp.ini"; launch; [[ "$(scale)" = -4 ]]
sed -i 's/^UIScaleFactor = .*/UIScaleFactor = -1/' "$sys/ppsspp.ini"; launch; [[ "$(scale)" = -1 ]]
rm -f "$sys/.archr-ui-scale-v1"
# PPSSPP saves it with a byte order mark.
sed -i -e '/^UIScaleFactor/d' -e '1s/^/\xef\xbb\xbf/' "$sys/ppsspp.ini"; launch; [[ "$(scale)" = -4 ]]
rm -f "$sys/.archr-ui-scale-v1"
sed -i 's/^UIScaleFactor = .*/UIScaleFactor = 2/' "$sys/ppsspp.ini"; launch; [[ "$(scale)" = 2 ]]
sed -i 's/^UIScaleFactor = .*/UIScaleFactor = -4/' "$sys/ppsspp.ini"
echo '# user control' >> "$sys/controls.ini"
echo '# user setting' >> "$sys/ppsspp.ini"
cp "$sys/ppsspp.ini" "$tmp/saved"
launch psp.graphics_backend=opengl 'psp["A Game (USA).iso"].graphics_backend=vulkan' \
    psp.internal_resolution=2 psp.show_fps=1 psp.auto_frame_skip=1 psp.frame_skip=5 \
    psp.skip_buffer_effects=1 psp.vsync=0
for arg in --graphics=vulkan --resolution-scale=2 --show-fps=1 --frame-skip=2 \
  --enable-config-bool=AutoFrameSkip --disable-config-bool=SkipBufferEffects --disable-config-bool=VerticalSync; do
  has "$arg"
done
launch
cmp "$tmp/default" "$tmp/args"
cmp "$tmp/saved" "$sys/ppsspp.ini"
grep -Fxq '# user control' "$sys/controls.ini"
launch global.retroachievements=1 global.retroachievements.username=Test_User \
  global.retroachievements.token=dummy global.retroachievements.hardcore=1
has --enable-config-bool=AchievementsEnable
has --enable-config-bool=AchievementsChallengeMode
grep -Fxq 'AchievementsUserName = Test_User' "$sys/ppsspp.ini"
[[ "$(stat -c %a "$sys/ppsspp_retroachievements.dat")" = 600 ]]
[[ "$(cat "$sys/ppsspp_retroachievements.dat")" = dummy ]]
launch global.retroachievements=1
has --disable-config-bool=AchievementsEnable
: > "$tmp/usr/lib/libSDL3.so.0"
launch psp.graphics_backend=vulkan
has --graphics=opengl
grep -Fxq 'GraphicsBackend = 3 (VULKAN)' "$sys/ppsspp.ini"
echo 'Archer-3000 launcher checks passed'
