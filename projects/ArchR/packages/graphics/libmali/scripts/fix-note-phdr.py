#!/usr/bin/env python3
# Point a PT_NOTE that lies over the program header table back at
# .note.gnu.build-id.
#
# The libmali mirrors run patchelf on the Arm blobs. patchelf grew the
# program header table over the build-id note and moved the note to the end
# of the file, but left PT_NOTE at the old offset. Whatever reads the build id
# through dl_iterate_phdr then parses a program header as a note. In the
# 32-bit g29p1 that header gives a descsz of ~40 MB, and the read runs off the
# mapping: vkCreateInstance and the GLSL linker crash. In the 64-bit blob the
# same bytes happen to form a short, valid note.
#
# The driver also keeps the note's address in a GOT slot (a RELATIVE
# relocation, 0x26630cc in the 32-bit g29p1) and hashes the build id from
# there; that slot still holds the old address. Relocations whose value is the
# old note address are pointed at the moved note as well.
#
# Only that program header entry and those relocated values change; no
# instruction is touched. A file whose PT_NOTE is sound is left byte for byte.
import struct
import sys

PT_LOAD = 1
PT_NOTE = 4
SHT_RELA = 4
SHT_NOTE = 7
SHT_REL = 9
R_ARM_RELATIVE = 23
R_AARCH64_RELATIVE = 1027


def fix(path):
    with open(path, 'rb') as f:
        d = bytearray(f.read())
    if d[:4] != b'\x7fELF':
        sys.exit(f'{path}: not an ELF file')
    if d[5] != 1:
        sys.exit(f'{path}: not little-endian')
    is64 = d[4] == 2
    if is64:
        phoff, shoff = struct.unpack_from('<QQ', d, 32)
        phentsize, phnum, shentsize, shnum, shstrndx = struct.unpack_from('<HHHHH', d, 54)
    else:
        phoff, shoff = struct.unpack_from('<II', d, 28)
        phentsize, phnum, shentsize, shnum, shstrndx = struct.unpack_from('<HHHHH', d, 42)
    phend = phoff + phentsize * phnum

    def section(i):
        o = shoff + i * shentsize
        if is64:
            name, typ, _, addr, off, size = struct.unpack_from('<IIQQQQ', d, o)
        else:
            name, typ, _, addr, off, size = struct.unpack_from('<IIIIII', d, o)
        return name, typ, addr, off, size

    loads = []
    for i in range(phnum):
        o = phoff + i * phentsize
        if struct.unpack_from('<I', d, o)[0] != PT_LOAD:
            continue
        if is64:
            off, vaddr, _, filesz = struct.unpack_from('<QQQQ', d, o + 8)
        else:
            off, vaddr, _, filesz = struct.unpack_from('<IIII', d, o + 4)
        loads.append((vaddr, filesz, off))

    def file_offset(vaddr, n):
        for v, size, off in loads:
            if v <= vaddr and vaddr + n <= v + size:
                return off + vaddr - v
        return None

    def move_relocations(old, new):
        for i in range(shnum):
            _, typ, _, off, size = section(i)
            if typ == SHT_REL and not is64:
                for e in range(off, off + size, 8):
                    r_offset, info = struct.unpack_from('<II', d, e)
                    at = file_offset(r_offset, 4) if info & 0xff == R_ARM_RELATIVE else None
                    if at is not None and struct.unpack_from('<I', d, at)[0] == old:
                        struct.pack_into('<I', d, at, new)
                        print(f'{path}: relocation at {r_offset:#x}: {old:#x} -> {new:#x}')
            elif typ == SHT_RELA and is64:
                for e in range(off, off + size, 24):
                    r_offset, info, addend = struct.unpack_from('<QQq', d, e)
                    if info & 0xffffffff == R_AARCH64_RELATIVE and addend == old:
                        struct.pack_into('<q', d, e + 16, new)
                        print(f'{path}: relocation at {r_offset:#x}: {old:#x} -> {new:#x}')

    strtab = section(shstrndx)[3]

    def name_of(n):
        return bytes(d[strtab + n:d.index(0, strtab + n)]).decode()

    note = None
    for i in range(shnum):
        name, typ, addr, off, size = section(i)
        if typ == SHT_NOTE and name_of(name) == '.note.gnu.build-id':
            note = (addr, off, size)
    changed = False
    for i in range(phnum):
        o = phoff + i * phentsize
        if struct.unpack_from('<I', d, o)[0] != PT_NOTE:
            continue
        if is64:
            off, vaddr = struct.unpack_from('<QQ', d, o + 8)
            filesz = struct.unpack_from('<Q', d, o + 32)[0]
        else:
            off, vaddr = struct.unpack_from('<II', d, o + 4)
            filesz = struct.unpack_from('<I', d, o + 16)[0]
        if off >= phend or off + filesz <= phoff:
            continue  # not over the program headers
        if note is None:
            sys.exit(f'{path}: PT_NOTE over the program headers and no .note.gnu.build-id')
        addr, noff, size = note
        if is64:
            struct.pack_into('<QQQQQ', d, o + 8, noff, addr, addr, size, size)
        else:
            struct.pack_into('<IIIII', d, o + 4, noff, addr, addr, size, size)
        changed = True
        print(f'{path}: PT_NOTE {off:#x} -> {noff:#x}')
        move_relocations(vaddr, addr)
    if changed:
        with open(path, 'r+b') as f:
            f.write(d)


for p in sys.argv[1:]:
    fix(p)
