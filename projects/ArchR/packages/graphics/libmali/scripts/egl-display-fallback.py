#!/usr/bin/env python3
# Make the blob's own eglGetDisplay accept a Wayland or GBM display.
#
# g29p1 only takes those through eglGetPlatformDisplay. libmali-hook adds the
# fallback for what loads our libEGL.so.1, but ports that point their own
# libEGL.so.1 at the blob (to have EGL and GLES in one file) bypass the hook.
# The SDL 3.4.10 many of them carry asks with eglGetDisplay on Wayland and
# stops with "Could not get EGL display".
#
# The dynamic symbol eglGetDisplay is pointed at new code in the empty space
# after the executable segment: the original eglGetDisplay first, then, when
# it refuses a display that is not the default one, eglGetPlatformDisplay with
# EGL_PLATFORM_WAYLAND_KHR and EGL_PLATFORM_GBM_KHR, the order of the hook.
# No instruction of the blob is touched. A second run changes nothing.
import struct
import sys

PT_LOAD = 1
PF_X = 1
SHT_DYNSYM = 11

# bti c; stp x29,x30,[sp,#-32]!; mov x29,sp; str x19,[sp,#16]; mov x19,x0
# bl eglGetDisplay; cbnz x0,out; cbz x19,out
# mov w0,#0x31d8; mov x1,x19; mov x2,#0; bl eglGetPlatformDisplay; cbnz x0,out
# mov w0,#0x31d7; mov x1,x19; mov x2,#0; bl eglGetPlatformDisplay
# out: ldr x19,[sp,#16]; ldp x29,x30,[sp],#32; ret
CODE64 = [0xd503245f, 0xa9be7bfd, 0x910003fd, 0xf9000bf3, 0xaa0003f3,
          0x94000000, 0xb5000160, 0xb4000153,
          0x52863b00, 0xaa1303e1, 0xd2800002, 0x94000000, 0xb50000a0,
          0x52863ae0, 0xaa1303e1, 0xd2800002, 0x94000000,
          0xf9400bf3, 0xa8c27bfd, 0xd65f03c0]
BL64 = {5: 'eglGetDisplay', 11: 'eglGetPlatformDisplay', 16: 'eglGetPlatformDisplay'}

# push {r4,lr}; mov r4,r0; call eglGetDisplay; cmp r0,#0; cmpeq r4,#0; beq out
# cmp r0,#0; popne {r4,pc}
# movw r0,#0x31d8; mov r1,r4; mov r2,#0; call eglGetPlatformDisplay
# cmp r0,#0; popne {r4,pc}
# movw r0,#0x31d7; mov r1,r4; mov r2,#0; call eglGetPlatformDisplay
# out: pop {r4,pc}; the three targets
# A call is ldr ip,target; add ip,pc,ip; blx ip: the blob's functions are
# Thumb and out of the reach of a plain blx.
CODE32 = [0xe92d4010, 0xe1a04000, 0xe59fc054, 0xe08fc00c, 0xe12fff3c,
          0xe3500000, 0x03540000, 0x0a00000f, 0xe3500000, 0x18bd8010,
          0xe30301d8, 0xe1a01004, 0xe3a02000, 0xe59fc02c, 0xe08fc00c, 0xe12fff3c,
          0xe3500000, 0x18bd8010,
          0xe30301d7, 0xe1a01004, 0xe3a02000, 0xe59fc010, 0xe08fc00c, 0xe12fff3c,
          0xe8bd8010, 0, 0, 0]
# word of the target: (word of its add, function)
TARGET32 = {25: (3, 'eglGetDisplay'), 26: (14, 'eglGetPlatformDisplay'), 27: (22, 'eglGetPlatformDisplay')}


def fix(path):
    with open(path, 'rb') as f:
        d = bytearray(f.read())
    if d[:4] != b'\x7fELF' or d[5] != 1:
        sys.exit(f'{path}: not a little-endian ELF file')
    is64 = d[4] == 2
    if is64:
        phoff, shoff = struct.unpack_from('<QQ', d, 32)
        phentsize, phnum, shentsize, shnum = struct.unpack_from('<HHHH', d, 54)
    else:
        phoff, shoff = struct.unpack_from('<II', d, 28)
        phentsize, phnum, shentsize, shnum = struct.unpack_from('<HHHH', d, 42)

    def section(i):
        return struct.unpack_from('<IIQQQQI' if is64 else '<IIIIIII', d, shoff + i * shentsize)

    symbols = {}
    for i in range(shnum):
        _, typ, _, _, off, size, link = section(i)
        if typ != SHT_DYNSYM:
            continue
        strtab = section(link)[4]
        for o in range(off, off + size, 24 if is64 else 16):
            name = strtab + struct.unpack_from('<I', d, o)[0]
            name = bytes(d[name:d.index(0, name)]).decode()
            value = struct.unpack_from('<Q', d, o + 8)[0] if is64 else struct.unpack_from('<I', d, o + 4)[0]
            symbols[name] = (o, value)
    for name in ('eglGetDisplay', 'eglGetPlatformDisplay'):
        if not symbols.get(name, (0, 0))[1]:
            sys.exit(f'{path}: no {name}')

    loads = []
    for i in range(phnum):
        o = phoff + i * phentsize
        if struct.unpack_from('<I', d, o)[0] != PT_LOAD:
            continue
        if is64:
            flags = struct.unpack_from('<I', d, o + 4)[0]
            off, vaddr, _, filesz, memsz = struct.unpack_from('<QQQQQ', d, o + 8)
        else:
            off, vaddr, _, filesz, memsz, flags = struct.unpack_from('<IIIIII', d, o + 4)
        loads.append((off, vaddr, filesz, memsz, flags, o))
    text = [p for p in loads if p[4] & PF_X]
    if len(text) != 1 or text[0][2] != text[0][3]:
        sys.exit(f'{path}: unexpected executable segment')
    off, vaddr, filesz, _, _, header = text[0]

    code = list(CODE64 if is64 else CODE32)
    symbol, old = symbols['eglGetDisplay']
    at = old & ~1
    if vaddr <= at and at + 4 * len(code) <= vaddr + filesz:
        now = struct.unpack_from(f'<{len(code)}I', d, off + at - vaddr)
        fixed = range(5) if is64 else range(25)
        if all(now[i] == code[i] for i in fixed):
            print(f'{path}: eglGetDisplay already falls back')
            return

    start = (filesz + 15) & ~15
    size = 4 * len(code)
    limit = min((p[0] for p in loads if p[0] > off), default=len(d))
    after = min((p[1] for p in loads if p[1] > vaddr), default=1 << 62)
    if off + start + size > limit or vaddr + start + size > after & ~0xfff:
        sys.exit(f'{path}: no room after the executable segment')
    if any(d[off + filesz:off + start + size]):
        sys.exit(f'{path}: the space after the executable segment is in use')
    new = vaddr + start
    if is64:
        for i, name in BL64.items():
            delta = (symbols[name][1] - (new + 4 * i)) >> 2
            if not -(1 << 25) <= delta < 1 << 25:
                sys.exit(f'{path}: {name} is out of reach')
            code[i] |= delta & 0x3ffffff
    else:
        for i, (add, name) in TARGET32.items():
            code[i] = (symbols[name][1] - (new + 4 * add + 8)) & 0xffffffff
    struct.pack_into(f'<{len(code)}I', d, off + start, *code)
    if is64:
        struct.pack_into('<QQ', d, header + 32, start + size, start + size)
        struct.pack_into('<QQ', d, symbol + 8, new, size)
    else:
        struct.pack_into('<II', d, header + 16, start + size, start + size)
        struct.pack_into('<II', d, symbol + 4, new, size)
    with open(path, 'r+b') as f:
        f.write(d)
    print(f'{path}: eglGetDisplay {old:#x} -> {new:#x}')


for p in sys.argv[1:]:
    fix(p)
