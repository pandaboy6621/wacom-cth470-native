import struct, sys, subprocess, re
path = sys.argv[1]
data = open(path,'rb').read()
# parse segments
ncmds = struct.unpack_from('<I', data, 16)[0]
off = 32; segs=[]
for _ in range(ncmds):
    cmd, size = struct.unpack_from('<II', data, off)
    if cmd == 0x19:
        name = data[off+8:off+24].rstrip(b'\0').decode()
        vmaddr, vmsize, fileoff, filesize = struct.unpack_from('<QQQQ', data, off+24)
        segs.append((name, vmaddr, vmsize, fileoff, filesize))
    off += size
def v2f(a):
    a &= 0xFFFFFFFFFFF  # strip chained-fixup high bits
    for n,va,vs,fo,fs in segs:
        if va <= a < va+vs: return fo + (a-va)
    return None
def cstr(a):
    f = v2f(a)
    if f is None or a == 0: return None
    e = data.index(b'\0', f); return data[f:e].decode('latin1')
base = int(sys.argv[2],16); n = int(sys.argv[3])
for i in range(n):
    f = v2f(base + i*0x70); e = data[f:f+0x70]
    sid, typ, f8, partner = struct.unpack_from('<IIII', e, 0)
    pen, touch = struct.unpack_from('<II', e, 0x38)
    flags, ifs = struct.unpack_from('<II', e, 0x50)
    p58, p60 = struct.unpack_from('<QQ', e, 0x58)
    # chained fixups: low 36 bits are target offset from image base (0x100000000)
    def ptr(p):
        t = p & 0xFFFFFFFFF
        return 0x100000000 + t if t < 0x100000000 else t
    n1 = cstr(ptr(p58)); n2 = cstr(ptr(p60))
    print(f"{i:2d} SID={sid>>16:04x}:{sid&0xffff:04x} type={typ:#x} f8={f8:#x} partner={partner:#010x} pen={pen:#010x} touch={touch:#010x} flags={flags:#x} if={ifs:#x} name={n1!r} disp={n2!r}")
