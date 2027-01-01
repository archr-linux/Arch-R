#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Archer Ultra 64: when it can open, when the standalone takes over, and the
# arguments the game is opened again with.
set -eu
src=$(dirname "$0")/../sources/scripts/runemu.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
eval "$(sed -n '/^function ultra64_.*() {/,/^}/p' "$src")"
no() { if "$@"; then echo "should fail: $*"; exit 1; fi; }
get_setting() { echo pt_BR; }
archr-toast() { echo "$*" >"$tmp/toast"; }

ROMNAME="$tmp/Banjo [v1.1] (USA).z64"
LIBRETRO_DIR=$tmp ULTRA64_MALI_DEV=$tmp/mali0 ULTRA64_MALI_ICD=$tmp/mali.json
ULTRA64_REFUSED=$tmp/config/refused ULTRA64_FALLBACK=$tmp/start.sh OUTPUT_LOG=$tmp/exec.log
touch "$tmp/mali0"; echo '{}' >"$tmp/mali.json"
no ultra64_usable
echo core >"$tmp/archer_ultra64_libretro.so"
ultra64_usable
rm "$tmp/mali0"; no ultra64_usable; touch "$tmp/mali0"
: >"$tmp/mali.json"; no ultra64_usable; echo '{}' >"$tmp/mali.json"

CORE=archer_ultra64 NETPLAY_SESSION_MODE="" PLATFORM=n64
echo "Archer Ultra 64: failed at 9: another run (0)" >"$OUTPUT_LOG"
RUN_OFFSET=$(stat -c %s "$OUTPUT_LOG")
no ultra64_retry 139 2
printf '#!/bin/sh\n' >"$ULTRA64_FALLBACK"; chmod +x "$ULTRA64_FALLBACK"
ultra64_retry 139 2
ultra64_retry 134 29
no ultra64_retry 0 2
no ultra64_retry 1 2
no ultra64_retry 143 2
no ultra64_retry 139 30
echo "Archer Ultra 64: failed at 599: shader (0)" >>"$OUTPUT_LOG"
ultra64_retry 134 700
no ultra64_retry 0 700
(CORE=mupen64plus_next; no ultra64_retry 134 2)
(NETPLAY_SESSION_MODE=client; no ultra64_retry 134 2)

cat >"$tmp/runemu.sh" <<'SH'
#!/bin/sh
printf '%s\n' "$@"
SH
chmod +x "$tmp/runemu.sh"
CONTROLLERCONFIG="two pads" GOVERNOR_OVERRIDE=performance CPU_MAX_OVERRIDE=1200000 MEASURE=1
(ultra64_reopen "$tmp/runemu.sh") >"$tmp/args"
printf '%s\n' "$ROMNAME" -Pn64 --emulator=mupen64plus --core=mupen64plus-arch "--controllers=two pads" --governor=performance --cpu-max=1200000 --measure | diff -u - "$tmp/args"
grep -q 'Ultra 64.*Mupen64Plus' "$tmp/toast"
# Refused from now on, this game only, until the core changes.
no ultra64_usable
(ROMNAME="$tmp/Other.z64"; ultra64_usable)
echo "newer core" >"$tmp/archer_ultra64_libretro.so"
ultra64_usable
# Its save goes along: every part byte for byte, a newer one stays.
PATH="$(cd "$(dirname "$src")" && pwd):$PATH" ULTRA64_CACHE=$tmp/cache ULTRA64_SAVES=$tmp/n64
mkdir -p "$tmp/cache" "$tmp/n64"; ultra64_saves
python3 - "$tmp" <<'PY'
import os, sys
t = sys.argv[1]
pak = bytearray(0x8000); pak[0x300] = 0x4E
srm = b"\1" * 512 + b"\xff" * 1536 + bytes(pak) + bytes(0x18000) + b"\xff" * 0x8000 + b"\7" * 0x20000
open(t + "/Banjo [v1.1] (USA).srm", "wb").write(srm)
open(t + "/n64/Banjo-12345678.eep", "wb").write(b"\2" * 512)
open(t + "/n64/Banjo-12345678.fla", "wb").write(b"\3" * 0x20000)
os.utime(t + "/n64/Banjo-12345678.eep", (1, 1))
os.utime(t + "/n64/Banjo-12345678.fla", (4e9, 4e9))
PY
echo Banjo-12345678 >"$tmp/cache/Banjo [v1.1] (USA).name"
ultra64_saves >/dev/null; ultra64_saves
python3 - "$tmp/n64" <<'PY'
import os, sys
r = lambda n: open(os.path.join(sys.argv[1], n), "rb").read()
assert r("Banjo-12345678.eep") == b"\1" * 512 and r(".antes-ultra64/Banjo-12345678.eep") == b"\2" * 512
assert len(r("Banjo-12345678.mpk")) == 0x20000 and r("Banjo-12345678.mpk")[0x300] == 0x4E
assert r("Banjo-12345678.fla") == b"\3" * 0x20000
assert not os.path.exists(os.path.join(sys.argv[1], "Banjo-12345678.sra"))
PY
# The script uses them: before the run, and one retry after it.
grep -q '^elif ultra64_retry "\$ret_error"' "$src"
grep -q 'mupen64plus) ultra64_reopen /usr/bin/runemu.sh' "$src"
no grep -q RETRY_MGBA "$src"
echo 'ok Archer Ultra 64 readiness, refused games, failures and the standalone instead'
