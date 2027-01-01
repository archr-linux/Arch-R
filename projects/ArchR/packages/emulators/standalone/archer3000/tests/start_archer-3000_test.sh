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
# Saves from the first betas move to the shared card, once and whole.
card="$tmp/storage/roms/psp/PSP" beta="$tmp/storage/.config/archer-3000/PSP"
[[ -d "$card/SAVEDATA" && -d "$tmp/storage/roms/savestates/psp/ppsspp-sa" ]]
mkdir -p "$beta/SAVEDATA/"{ONLY,NEWER,OLDER} "$card/SAVEDATA/"{NEWER,OLDER,STOCK} "$beta/GAME/DLC 1"
for d in ONLY NEWER OLDER; do echo beta > "$beta/SAVEDATA/$d/DATA.BIN"; done
for d in NEWER OLDER STOCK; do echo stock > "$card/SAVEDATA/$d/DATA.BIN"; done
echo dlc > "$beta/GAME/DLC 1/EBOOT.PBP"
touch -d '2026-12-01' "$card/SAVEDATA/NEWER/DATA.BIN" "$beta/SAVEDATA/OLDER/DATA.BIN"
touch -d '2026-12-20' "$beta/SAVEDATA/NEWER/DATA.BIN" "$card/SAVEDATA/OLDER/DATA.BIN"
mkdir -p "$tmp/storage/.config/ppsspp/PSP/"{Cheats,TEXTURES} "$beta/TEXTURES" "$beta/Cheats"
echo own > "$beta/TEXTURES/own.ini"
launch; launch
[[ "$(cat "$card/SAVEDATA/ONLY/DATA.BIN")" = beta && "$(cat "$card/SAVEDATA/STOCK/DATA.BIN")" = stock ]]
[[ "$(cat "$card/SAVEDATA/NEWER/DATA.BIN")" = beta && "$(cat "$card/SAVEDATA.antes/NEWER/DATA.BIN")" = stock ]]
[[ "$(cat "$card/SAVEDATA/OLDER/DATA.BIN")" = stock && "$(cat "$card/SAVEDATA.antes/OLDER/DATA.BIN")" = beta ]]
[[ "$(cat "$card/GAME/DLC 1/EBOOT.PBP")" = dlc && ! -e "$beta/SAVEDATA" && ! -e "$beta/GAME" ]]
[[ -L "$beta/Cheats" && ! -L "$beta/TEXTURES" && ! -e "$beta/PLUGINS" ]]
rm -rf "$tmp/storage/.config/ppsspp"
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
# Select+Start quits at any time: PPSSPP's question after 300 seconds without
# a save (its default) goes away once, in the per-game configs too; a time
# the player chose stays.
ask() { sed -n 's/^AskForExitConfirmationAfterSeconds = //p' "${1:-$sys/ppsspp.ini}"; }
[[ "$(ask)" = 0 ]] || { echo "new install still asks: '$(ask)'" >&2; exit 1; }
rm -f "$sys/.archr-exit-ask-v1"
printf '[General]\nAskForExitConfirmationAfterSeconds = 300\n' > "$sys/ULUS10000_ppsspp.ini"
sed -i 's/^\(AskForExitConfirmationAfterSeconds\) = .*/\1 = 300/' "$sys/ppsspp.ini"; launch
[[ "$(ask)" = 0 && "$(ask "$sys/ULUS10000_ppsspp.ini")" = 0 ]]
sed -i 's/^\(AskForExitConfirmationAfterSeconds\) = .*/\1 = 300/' "$sys/ppsspp.ini"; launch; [[ "$(ask)" = 300 ]]
rm -f "$sys/.archr-exit-ask-v1" "$sys/ULUS10000_ppsspp.ini"
sed -i 's/^\(AskForExitConfirmationAfterSeconds\) = .*/\1 = 600/' "$sys/ppsspp.ini"; launch; [[ "$(ask)" = 600 ]]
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
