"""MM8 text LODs (revamp.T.lod, mmmerge.T.lod: "LOD\\0MMVIII", directory entries of 76 bytes): list,
extract and replace files.

usage: tlod.py list file.lod
       tlod.py get file.lod NAME out.txt
       tlod.py put file.lod NAME new.txt out.lod      (NAME replaced, or added in name order)
"""
import struct, sys, zlib

DIR = 0x120
ENTRY = 76

def read(b):
    cnt = struct.unpack_from('<I', b, 0x11c)[0]
    out = []
    for i in range(cnt):
        o = DIR + i * ENTRY
        name = b[o:o + 64].split(b'\0')[0].decode('latin1')
        off, size, unk = struct.unpack_from('<III', b, o + 64)
        out.append([name, b[DIR + off:DIR + off + size], unk])
    return out

def unpack(data):
    packed, = struct.unpack_from('<I', data, 0x44)
    unpacked, = struct.unpack_from('<I', data, 0x58)
    body = data[0x60:0x60 + packed]
    return zlib.decompress(body) if packed and unpacked else body

def pack(name, text, template=None):
    z = zlib.compress(text, 9)
    head = bytearray(template[:0x60]) if template else bytearray(0x60)
    head[:64] = name.encode('latin1').ljust(64, b'\0')[:64]
    struct.pack_into('<I', head, 0x44, len(z))
    struct.pack_into('<I', head, 0x58, len(text))
    return bytes(head) + z

def write(template, entries):
    head = bytearray(template[:DIR])
    dirsize = ENTRY * len(entries)
    table = bytearray(); blob = bytearray()
    for name, data, unk in entries:
        table += name.encode('latin1').ljust(64, b'\0')[:64] + struct.pack('<III', dirsize + len(blob), len(data), unk)
        blob += data
    struct.pack_into('<I', head, 0x114, len(table) + len(blob))
    struct.pack_into('<I', head, 0x11c, len(entries))
    return bytes(head) + bytes(table) + bytes(blob)

def put(b, name, text):
    ent = read(b)
    for e in ent:
        if e[0].lower() == name.lower():
            e[1] = pack(e[0], text, e[1]); break
    else:
        tmpl = next((e[1] for e in ent if e[0].lower().endswith('.txt')), None)
        ent.append([name, pack(name, text, tmpl), 0])
        ent.sort(key=lambda e: e[0].lower())
    return write(b, ent)

if __name__ == '__main__':
    cmd, path = sys.argv[1], sys.argv[2]
    b = open(path, 'rb').read()
    if cmd == 'list':
        for n, d, u in read(b):
            print(n, len(d), u)
    elif cmd == 'get':
        d = next(d for n, d, u in read(b) if n.lower() == sys.argv[3].lower())
        open(sys.argv[4], 'wb').write(unpack(d))
    elif cmd == 'put':
        open(sys.argv[5], 'wb').write(put(b, sys.argv[3], open(sys.argv[4], 'rb').read()))
