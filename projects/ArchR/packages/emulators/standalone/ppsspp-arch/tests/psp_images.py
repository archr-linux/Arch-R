# SPDX-License-Identifier: GPL-2.0
"""Tiny ISO9660 fixtures, with only the sectors needed by the disc ID reader."""
import struct
import sys
import zlib
from pathlib import Path

out = Path(sys.argv[1])
sector = 2048


def record(name, block, size, folder=False):
    entry = bytearray(33 + len(name) + (len(name) % 2 == 0))
    entry[0] = len(entry)
    struct.pack_into("<I", entry, 2, block)
    struct.pack_into("<I", entry, 10, size)
    entry[25] = 2 if folder else 0
    entry[32] = len(name)
    entry[33:33 + len(name)] = name
    return entry


def iso(disc, sfo=False):
    image = bytearray(32 * sector)

    def write(block, data):
        image[block * sector:block * sector + len(data)] = data

    write(16, b"\x01CD001\x01".ljust(156, b"\0") + record(b"\0", 20, sector, True))
    root = record(b"\0", 20, sector, True)
    if sfo:
        # DISC_ID is the second key, with nonzero string and value offsets.
        data = struct.pack("<4s4I", b"\0PSF", 0x101, 52, 68, 2)
        data += struct.pack("<HHIII", 0, 0x204, 4, 4, 0)
        data += struct.pack("<HHIII", 6, 0x204, 10, 12, 4)
        data += b"TITLE\0DISC_ID\0\0\0abc\0" + disc + b"\0\0\0"
        write(20, root + record(b"PSP_GAME", 21, sector, True))
        write(21, record(b"PARAM.SFO;1", 25, len(data)))
    else:
        data = disc[:4] + b"-" + disc[4:] + b"|0001|G"
        write(20, root + record(b"UMD_DATA.BIN;1", 25, len(data)))
    write(25, data)
    return image


def cso(image):
    header = struct.pack("<4sIQIBBH", b"CISO", 24, len(image), sector, 1, 1, 0)
    index = bytearray()
    payload = bytearray()
    start = len(header) + 4 * (len(image) // sector + 1)
    for i in range(0, len(image), sector):
        raw = i == 16 * sector
        index += struct.pack("<I", ((start + len(payload)) >> 1) | (raw << 31))
        block = image[i:i + sector]
        payload += block if raw else zlib.compress(block, wbits=-15)
        if len(payload) % 2:
            payload.append(0)
    return header + index + struct.pack("<I", (start + len(payload)) >> 1) + payload


(out / "gow.iso").write_bytes(iso(b"UCUS98653"))
(out / "other.iso").write_bytes(iso(b"ULUS10540"))
(out / "ghost.iso").write_bytes(iso(b"UCES01473", True))
(out / "ghost.cso").write_bytes(cso(iso(b"UCUS98737", True)))
(out / "broken.cso").write_bytes(b"CISO" + b"\xff" * 32)
