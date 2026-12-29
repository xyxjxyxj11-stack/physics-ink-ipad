"""WOFF 1 wrapper for intact, reviewed TrueType files. No glyph edits,
subsetting, WOFF metadata or private data. Refuse any non-exact roundtrip.
Usage: python3 tools/font_wrap.py input.ttf output.woff (or the reverse).
"""
from pathlib import Path
import struct
import sys
import zlib

HEADER = struct.Struct('>4s4sIHHIHHIIIII')
RECORD = struct.Struct('>4sIIII')
SFNT = struct.Struct('>4sHHHH')
TABLE = struct.Struct('>4sIII')


def padded(part):
    return part + bytes((-len(part)) % 4)


def unpack(data):
    signature, flavor, length, count, reserved, size, _, _, *extra = HEADER.unpack_from(data)
    if (signature != b'wOFF' or flavor != b'\x00\x01\x00\x00' or length != len(data)
        or not 0 < count <= 256 or any(extra) or reserved or size > 36_000_000):
        raise ValueError('Unexpected WOFF header')
    records = [RECORD.unpack_from(data, HEADER.size + i * RECORD.size) for i in range(count)]
    body = bytearray()
    base = SFNT.size + count * TABLE.size
    directory = {}
    current = HEADER.size + count * RECORD.size
    for tag, offset, stored, raw, checksum in sorted(records, key=lambda x: x[1]):
        if tag in directory or offset != current or stored > raw or raw > size - len(body) or offset + stored > length:
            raise ValueError('Invalid table range')
        block = data[offset:offset+stored]
        if stored != raw:
            decoder = zlib.decompressobj()
            block = decoder.decompress(block, raw+1)
            if not decoder.eof or decoder.unused_data or len(block) != raw:
                raise ValueError('Unexpected compressed size')
        directory[tag] = TABLE.pack(tag,checksum,base+len(body),raw)
        body.extend(padded(block))
        current = offset + stored + (-stored) % 4
    exp = count.bit_length()-1
    header = SFNT.pack(flavor,count,16 << exp,exp,(count-(1 << exp))*16)
    ttf = header + b''.join(directory[k] for k in sorted(directory)) + body
    if len(ttf) != size or current != length:
        raise ValueError('Incomplete reconstruction')
    return ttf


def pack(data):
    flavor,count,_,_,_ = SFNT.unpack_from(data)
    tables = [TABLE.unpack_from(data,SFNT.size+i*TABLE.size) for i in range(count)]
    start = HEADER.size + count*RECORD.size
    body, directory = bytearray(), {}
    for tag, checksum, offset, length in sorted(tables, key=lambda x: x[2]):
        raw = data[offset:offset+length]
        block = min([raw,zlib.compress(raw,9)],key=len)
        directory[tag] = RECORD.pack(tag,start+len(body),len(block),length,checksum)
        body.extend(padded(block))
    header = HEADER.pack(b'wOFF',flavor,start+len(body),count,0,len(data),1,0,0,0,0,0,0)
    result = header + b''.join(directory[k] for k in sorted(directory)) + body
    if unpack(result) != data:
        raise ValueError('The exact original file cannot be reproduced')
    return result


if __name__=='__main__':
    source, target = map(Path,sys.argv[1:])
    data = source.read_bytes()
    result = {('.ttf','.woff'):pack,('.woff','.ttf'):unpack}[source.suffix,target.suffix](data)
    with target.open('xb') as output:
        output.write(result)
    print(source.name,len(data),len(result))
