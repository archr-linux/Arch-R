#!/bin/bash
# fix-note-phdr: the PT_NOTE that patchelf left over the program headers must
# point at .note.gnu.build-id again, and nothing else in the file may change.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
fix="$here/../scripts/fix-note-phdr.py"
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
fail=0

note_of() { # prints "offset vaddr filesz" of the PT_NOTE as readelf sees it
  LANG=C readelf -lW "$1" | awk '$1=="NOTE"{print $2, $3, $5}'
}
section_of() { # prints "offset addr size" of .note.gnu.build-id
  LANG=C readelf -SW "$1" | sed 's/^ *\[ *[0-9]*\] *//' |
    awk '$1==".note.gnu.build-id"{printf "0x%06x 0x%s 0x%05x\n", strtonum("0x"$4), $3, strtonum("0x"$5)}'
}
same_but_phdr() { # $1 $2 files; bytes outside the program header table must match
  python3 - "$1" "$2" <<'PY'
import sys, struct
a = open(sys.argv[1], 'rb').read(); b = open(sys.argv[2], 'rb').read()
c = a[4]
if c == 1: phoff, phentsize, phnum = struct.unpack_from('<I', a, 28)[0], *struct.unpack_from('<HH', a, 42)
else:      phoff, phentsize, phnum = struct.unpack_from('<Q', a, 32)[0], *struct.unpack_from('<HH', a, 54)
end = phoff + phentsize * phnum
sys.exit(0 if len(a) == len(b) and a[:phoff] == b[:phoff] and a[end:] == b[end:] else 1)
PY
}

check() { # $1 name, $2 file that has the broken PT_NOTE
  local f=$2 out=$t/$1.fixed
  cp "$f" "$out"
  python3 "$fix" "$out"
  local got want
  got=$(note_of "$out"); want=$(section_of "$out")
  if ! awk '{print $1}' <<< "$got" | grep -qxF "$(awk '{print $1}' <<< "$want")"; then
    echo "FAIL $1: PT_NOTE at $got, .note.gnu.build-id at $want"; fail=1; return
  fi
  if ! LANG=C readelf -nW "$out" 2>&1 | grep -q 'Build ID'; then
    echo "FAIL $1: no build id note after the fix"; fail=1; return
  fi
  if [ "$1" = elf64 ] && ! same_but_phdr "$f" "$out"; then
    echo "FAIL $1: bytes outside the program headers changed"; fail=1; return
  fi
  cp "$out" "$out.again"; python3 "$fix" "$out.again"
  if ! cmp -s "$out" "$out.again"; then echo "FAIL $1: second run changed the file"; fail=1; return; fi
  echo "ok $1"
}

# 64-bit library of our own, with its PT_NOTE moved over the program headers
# the way patchelf leaves it.
printf 'int f(void){return 1;}\n' > "$t/a.c"
gcc -shared -fPIC -Wl,--build-id -o "$t/a.so" "$t/a.c"
python3 - "$t/a.so" <<'PY'
import sys, struct
p = sys.argv[1]; d = bytearray(open(p, 'rb').read())
phoff = struct.unpack_from('<Q', d, 32)[0]; ent, num = struct.unpack_from('<HH', d, 54)
shoff = struct.unpack_from('<Q', d, 40)[0]; sent, snum, sstr = struct.unpack_from('<HHH', d, 58)
stab = struct.unpack_from('<Q', d, shoff + sstr * sent + 24)[0]
bid = None
for i in range(snum):
    o = shoff + i * sent
    n = struct.unpack_from('<I', d, o)[0]
    if d[stab + n:d.index(0, stab + n)] == b'.note.gnu.build-id':
        bid = struct.unpack_from('<Q', d, o + 24)[0]
for i in range(num):
    o = phoff + i * ent
    if struct.unpack_from('<I', d, o)[0] == 4 and struct.unpack_from('<Q', d, o + 8)[0] == bid:
        bad = phoff + ent * (num - 1)  # over the last program header
        struct.pack_into('<QQQ', d, o + 8, bad, bad, bad)
open(p, 'wb').write(d)
PY
check elf64 "$t/a.so"

# A library whose PT_NOTE already points at its note is left alone.
gcc -shared -fPIC -Wl,--build-id -o "$t/b.so" "$t/a.c"
cp "$t/b.so" "$t/b.orig"; python3 "$fix" "$t/b.so"
if cmp -s "$t/b.so" "$t/b.orig"; then echo "ok untouched"; else echo "FAIL untouched: a sound library changed"; fail=1; fi

# The real 32-bit g29p1 blob, when the source zip is around.
zip=$(ls "$here"/../../../../../../sources/libmali/libmali-bf621d15f009509557d6b28f81427651695cac20.zip \
         /media/disco-local/ArchR/distribution/sources/libmali/libmali-bf621d15f009509557d6b28f81427651695cac20.zip 2>/dev/null | head -1 || true)
if [ -n "$zip" ]; then
  unzip -qj "$zip" '*/lib/arm-linux-gnueabihf/libmali-bifrost-g31-g29p1.so' -d "$t/arm"
  check g29p1-arm "$t/arm/libmali-bifrost-g31-g29p1.so"
  # The driver finds its build id through a GOT slot (R_ARM_RELATIVE at
  # 0x26630cc, file offset 0x26530cc) that still holds the old note address.
  got=$(python3 -c "import struct,sys; print(hex(struct.unpack_from('<I', open(sys.argv[1],'rb').read(), 0x26530cc)[0]))" "$t/g29p1-arm.fixed")
  if [ "$got" = 0x271c464 ]; then echo "ok g29p1-arm got"; else echo "FAIL g29p1-arm got: slot holds $got, want 0x271c464"; fail=1; fi
  n=$(cmp -l "$t/arm/libmali-bifrost-g31-g29p1.so" "$t/g29p1-arm.fixed" | awk '$1 < 53 || $1 > 52 + 9*32 {print}' | wc -l)
  if [ "$n" -le 4 ]; then echo "ok g29p1-arm only the slot outside the headers"; else echo "FAIL g29p1-arm: $n bytes changed outside the program headers"; fail=1; fi
else
  echo "skip g29p1-arm: source zip not found"
fi
exit $fail
