"""Build a tiny CFF OpenType test fixture from scratch using only geometry.

Each printable ASCII code maps to a different rectangle. No installed or
third-party font bytes are copied into the fixture or the app resources.
"""
from pathlib import Path
from struct import pack, iter_unpack
import sys


def u16(*values):
    return pack(">" + str(len(values)) + "H", *(v & 0xffff for v in values))


def u32(*values):
    return pack(">" + str(len(values)) + "I", *(v & 0xffffffff for v in values))


def index(items):
    if not items:
        return u16(0)
    offsets = [1]
    for item in items:
        offsets.append(offsets[-1] + len(item))
    return u16(len(items)) + b"\x02" + u16(*offsets) + b"".join(items)


def number(value):
    return b"\x1c" + u16(value)


def top(offset):
    # Full name, family, bounding box, absolute offset of the CharStrings.
    return index([number(391) + b"\x02" + number(392) + b"\x03" +
                  number(0) + number(0) + number(560) + number(705) + b"\x05" +
                  number(offset) + b"\x11"])


def charstring(i):
    if i < 2:  # .notdef and space
        return number(600) + b"\x0e"
    width, height = 290 + (i % 11) * 21, 465 + (i % 9) * 29
    return (number(600) + number(60) + number(0) + b"\x15" +
            number(width) + number(height) + number(-width) + number(-height) + b"\x06\x0e")


def checksum(data):
    return sum(v for v, in iter_unpack(">I", data)) & 0xffffffff


def fixture():
    family = "InkGeometry"
    ps = family + "-Regular"
    cff = b"\x01\x00\x04\x04" + index([ps.encode()])
    strings = index([(family + " Regular").encode(), family.encode()]) + index([])
    cff += top(len(cff) + len(top(0)) + len(strings)) + strings + index([charstring(i) for i in range(96)])
    tables = {
        "CFF ": cff,
        "head": u32(65536, 65536, 0, 0x5f0f3cf5) + u16(3, 1000) +
                u32(0, 3599999999, 0, 3599999999) + u16(0, 0, 560, 705, 0, 8, 2, 0, 0),
        "hhea": u32(65536) + u16(800, -200, 0, 600, 0, 0, 560, 1, 0, 0, 0, 0, 0, 0, 0, 96),
        "maxp": u32(0x5000) + u16(96),
        "hmtx": b"".join(u16(600, 60 if i >= 2 else 0) for i in range(96)),
        "OS/2": u16(0, 600, 400, 5, 0, 650, 600, 0, 75, 650, 600, 0, 350, 60, 250, 0) +
                bytes(10) + u32(1, 0, 0, 0) + b"TEST" + u16(0x40, 32, 126, 800, -200, 0, 800, 200),
        "post": u32(0x30000, 0) + u16(-100, 50) + u32(0, 0, 0, 0),
        "cmap": u16(0, 1, 3, 1) + u32(12) + u16(4, 32, 0, 4, 4, 1, 0, 126, 65535, 0, 32, 65535, -31, 1, 0, 0),
    }
    names = {1: family, 2: "Regular", 3: ps + "-1", 4: family + " Regular", 5: "Version 1.000", 6: ps}
    records = u16(0, len(names), 6 + 12 * len(names))
    data = b""
    for key, value in names.items():
        value = value.encode("utf-16-be")
        records += u16(3, 1, 1033, key, len(value), len(data))
        data += value
    tables["name"] = records + data

    out = b"OTTO" + u16(len(tables), 128, 3, len(tables) * 16 - 128)
    data = b""
    for key, value in sorted(tables.items()):
        offset = 12 + 16 * len(tables) + len(data)
        if key == "head":
            adjustment = offset + 8
        padded = value + bytes((-len(value)) % 4)
        out += key.encode() + u32(checksum(padded), offset, len(value))
        data += padded
    out += data
    return out[:adjustment] + u32(0xb1b0afba - checksum(out)) + out[adjustment + 4:]


if __name__ == "__main__":
    with Path(sys.argv[1]).open("xb") as output:
        output.write(fixture())
