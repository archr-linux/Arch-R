#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# port-sdl.so: which SDL a port's program ends up with. The "port" here is a
# program that carries a jump table as SDL does (src/dynapi/SDL_dynapi.c) and
# the "system SDL" a library that fills it with 7s. Runs on the build host.
set -u
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d) || exit 1
trap 'rm -rf "${t:?}"' EXIT
fails=0 n=0
check() { # name, wanted, got
  n=$((n + 1))
  if [ "$2" = "$3" ]; then echo "ok $n - $1"; else echo "not ok $n - $1: wanted '$2', got '$3'"; fails=$((fails + 1)); fi
}
mkdir -p "$t/usr/lib/archr" "$t/port"
cc=${CC:-gcc}
$cc -shared -fPIC -O2 -Wall -Werror -o "$t/usr/lib/archr/port-sdl.so" "$here/../sources/port-sdl.c" -ldl || exit 1

cat >"$t/sys.c" <<'C'
#include <string.h>
int SDL_DYNAPI_entry(unsigned v, void *table, unsigned size) {
  if (v != VERSION || size > 64) return -1;
  memset(table, 7, size);
  return 0;
}
C
$cc -shared -fPIC -DVERSION=1 -o "$t/usr/lib/libSDL2-2.0.so.0" "$t/sys.c" || exit 1
$cc -shared -fPIC -DVERSION=2 -o "$t/usr/lib/libSDL3.so.0" "$t/sys.c" || exit 1

# The port's SDL: inside the program (-DINSIDE), or a library beside it that
# exports its own SDL_DYNAPI_entry, as SDL does.
cat >"$t/sdl.c" <<'C'
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static unsigned char table[256];
#ifdef WAYLAND
const char *const driver = "SDL Wayland video driver";
#else
const char *const driver = "SDL X11 video driver";
#endif
int SDL_DYNAPI_entry(unsigned v, void *out, unsigned size) {
  memset(table, 1, sizeof(table));
  if (out != table) memcpy(out, table, size);
  return 0;
}
void start(unsigned version, unsigned size) {
  void *lib = dlopen(getenv("SDL_DYNAMIC_API"), RTLD_NOW | RTLD_LOCAL);
  int (*entry)(unsigned, void *, unsigned) = lib ? dlsym(lib, "SDL_DYNAPI_entry") : 0;
  if (!entry) { puts("no library"); return; }
  int rc = entry(version, table, size);
  printf("%s %s\n", rc < 0 ? "refused" : "taken", table[0] == 7 ? "system" : table[0] == 1 ? "own" : "empty");
}
C
cat >"$t/main.c" <<'C'
#include <stdlib.h>
void start(unsigned version, unsigned size);
int main(int c, char **v) { start(atoi(v[1]), atoi(v[2])); return 0; }
C
for w in "" -DWAYLAND; do
  $cc $w -o "$t/port/inside$w" "$t/main.c" "$t/sdl.c" -ldl || exit 1
  mkdir -p "$t/port/lib$w"
  $cc $w -shared -fPIC -o "$t/port/lib$w/libown.so" "$t/sdl.c" -ldl || exit 1
  $cc -o "$t/port/beside$w" "$t/main.c" -L"$t/port/lib$w" -lown -Wl,-rpath,"$t/port/lib$w" || exit 1
done
strip "$t/port/inside"

export SDL_DYNAMIC_API=$t/usr/lib/archr/port-sdl.so
unset SDL_VIDEO_DRIVER
run() { (cd "$t/port" && "./$1" "${2:-1}" "${3:-32}" 2>&1); }

export SDL_VIDEODRIVER=wayland
check "SDL inside the program, no Wayland: the system's" "taken system" "$(run inside)"
check "SDL beside the program, no Wayland: the system's" "taken system" "$(run beside)"
check "SDL 3 without Wayland: the system's SDL 3" "taken system" "$(run inside 2)"
check "SDL beside the program with Wayland: its own, without a warning" "taken own" "$(run beside-DWAYLAND)"
check "SDL inside the program with Wayland: left alone" "refused empty" "$(run inside-DWAYLAND)"
check "SDL newer than the system's, inside: left alone" "refused empty" "$(run inside 1 128)"
check "SDL newer than the system's, beside: its own" "taken own" "$(run beside 1 128)"
check "an SDL of an unknown version: left alone" "refused empty" "$(run inside 9)"
SDL_VIDEODRIVER=x11; check "the port asked for x11: its own" "taken own" "$(run beside)"
SDL_VIDEODRIVER=wayland,x11; check "the port gave a list: its own" "taken own" "$(run beside)"
SDL_VIDEODRIVER=; check "no driver asked for: its own" "taken own" "$(run beside)"
unset SDL_VIDEODRIVER; check "no variable at all: its own" "taken own" "$(run beside)"
export SDL_VIDEO_DRIVER=x11 SDL_VIDEODRIVER=wayland
check "SDL 3's own variable says x11: its own" "taken own" "$(run beside 2)"
check "SDL 2 does not read SDL 3's variable" "taken system" "$(run beside 1)"
unset SDL_VIDEO_DRIVER

# The x86 one under box64: the system's SDL has a name of its own there.
$cc -shared -fPIC -O2 -Wall -Werror -DSDL_BY_NAME -o "$t/x86.so" "$here/../sources/port-sdl.c" -ldl || exit 1
mkdir "$t/box"
cp "$t/usr/lib/libSDL2-2.0.so.0" "$t/box/libSDL2-2.0.so.1"
by_name() { LD_LIBRARY_PATH="$t/box" SDL_DYNAMIC_API="$t/x86.so" run "$@"; }
check "x86, no Wayland: the system's" "taken system" "$(by_name beside)"
check "x86 with Wayland: its own" "taken own" "$(by_name beside-DWAYLAND)"

mv "$t/usr/lib/libSDL2-2.0.so.0" "$t/usr/lib/gone"
check "no system SDL: its own" "taken own" "$(run beside)"
echo "1..$n"
[ "$fails" = 0 ]
