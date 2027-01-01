#!/bin/bash
# egl-display-fallback: eglGetDisplay of the Arm blob must lead to new code
# at the end of the executable segment that calls the original first and then
# eglGetPlatformDisplay, and nothing else in the file may change.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
fix="$here/../scripts/egl-display-fallback.py"
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
fail=0

printf 'int f(void){return 1;}\n' > "$t/a.c"
gcc -shared -fPIC -o "$t/a.so" "$t/a.c"
cp "$t/a.so" "$t/a.orig"
if python3 "$fix" "$t/a.so" 2>/dev/null; then echo "FAIL no EGL: accepted"; fail=1
elif cmp -s "$t/a.so" "$t/a.orig"; then echo "ok no EGL is an error and the file stays"
else echo "FAIL no EGL: file changed"; fail=1; fi

zip=$(ls "$here"/../../../../../../sources/libmali/libmali-bf621d15f009509557d6b28f81427651695cac20.zip \
         /media/disco-local/ArchR/distribution/sources/libmali/libmali-bf621d15f009509557d6b28f81427651695cac20.zip 2>/dev/null | head -1 || true)
if [ -z "$zip" ]; then echo "skip blobs: source zip not found"; exit $fail; fi
for lib in aarch64-linux-gnu/libmali-bifrost-g31-g29p1 aarch64-linux-gnu/libmali-bifrost-g52-g29p1 \
           arm-linux-gnueabihf/libmali-bifrost-g31-g29p1 arm-linux-gnueabihf/libmali-bifrost-g52-g29p1; do
  n=${lib//\//-}
  mkdir "$t/$n"; unzip -qj "$zip" "*/lib/$lib.so" -d "$t/$n"
  f=$t/$n/$(basename "$lib").so
  cp "$f" "$f.orig"
  python3 "$fix" "$f" >/dev/null
  if python3 - "$f.orig" "$f" <<'PY'
import struct, sys
a = open(sys.argv[1], 'rb').read(); b = open(sys.argv[2], 'rb').read()
is64 = a[4] == 2
def die(m): sys.exit(f'  {m}')
def loads(d):
    off, n, ent = (struct.unpack_from('<Q', d, 32)[0], struct.unpack_from('<H', d, 56)[0], 56) if is64 else \
                  (struct.unpack_from('<I', d, 28)[0], struct.unpack_from('<H', d, 44)[0], 32)
    r = []
    for i in range(n):
        p = off + i * ent
        if struct.unpack_from('<I', d, p)[0] == 1:
            r.append((p,) + struct.unpack_from('<QQQQQ' if is64 else '<IIIII', d, p + (8 if is64 else 4)))
    return r
def symbols(d):
    sh = struct.unpack_from('<Q' if is64 else '<I', d, 40 if is64 else 32)[0]
    ent, n = struct.unpack_from('<HH', d, 58 if is64 else 46)
    def sec(i):
        o = sh + i * ent
        return struct.unpack_from('<IIQQQQI' if is64 else '<IIIIIII', d, o)
    r = {}
    for i in range(n):
        s = sec(i)
        if s[1] != 11: continue
        st = sec(s[6])[4]
        for o in range(s[4], s[4] + s[5], 24 if is64 else 16):
            if is64: name, _, _, _, value, size = struct.unpack_from('<IBBHQQ', d, o)
            else: name, value, size, _, _, _ = struct.unpack_from('<IIIBBH', d, o)
            r[d[st + name:d.index(0, st + name)].decode()] = (o, value, size)
    return r
if len(a) != len(b): die('size changed')
la, lb = loads(a), loads(b)
sa, sb = symbols(a), symbols(b)
end = la[0][1] + la[0][4]; old = sa['eglGetDisplay'][1]; plat = sa['eglGetPlatformDisplay'][1]
at, size = sb['eglGetDisplay'][1:]
if at < la[0][2] + la[0][4] or at + size > lb[0][2] + lb[0][4]: die('new code outside the executable segment')
if lb[0][1] + lb[0][4] > la[1][1]: die('segment runs into the next one')
if any(a[end:la[1][1]]): die('the gap was not empty')
code = at - lb[0][2] + lb[0][1]
calls = []
if is64:
    for o in range(code, code + size, 4):
        w = struct.unpack_from('<I', b, o)[0]
        if w >> 26 == 0x25:
            d = w & 0x3ffffff
            calls.append(at + o - code + 4 * (d - (1 << 26) if d >> 25 else d))
else:
    if at & 3: die('not ARM code')
    for o in range(code, code + size, 4):  # ldr ip,[pc,#n]; add ip,pc,ip; blx ip
        w = struct.unpack_from('<I', b, o)[0]
        if w & 0xfffff000 == 0xe59fc000:
            lit = struct.unpack_from('<I', b, o + 8 + (w & 0xfff))[0]
            calls.append((at + o - code + 4 + 8 + lit) & 0xffffffff)
if calls != [old, plat, plat]: die(f'calls {[hex(c) for c in calls]}, want {hex(old)} and twice {hex(plat)}')
ok = set(range(end, lb[0][1] + lb[0][4]))
ok |= set(range(la[0][0], la[0][0] + (56 if is64 else 32)))
ok |= set(range(sa['eglGetDisplay'][0], sa['eglGetDisplay'][0] + (24 if is64 else 16)))
bad = [i for i in range(len(a)) if a[i] != b[i] and i not in ok] if a != b else []
if bad: die(f'other bytes changed, first at {bad[0]:#x}')
PY
  then echo "ok $n"; else echo "FAIL $n"; fail=1; fi
  cp "$f" "$f.again"; python3 "$fix" "$f.again" >/dev/null
  if cmp -s "$f" "$f.again"; then echo "ok $n second run changes nothing"; else echo "FAIL $n: second run"; fail=1; fi
done
exit $fail
