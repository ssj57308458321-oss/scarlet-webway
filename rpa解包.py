#!/usr/bin/env python3
# Ren'Py RPA 解包：同时支持「文本行索引」和「pickle dict 索引」两种 RPA-3.0
import sys, os, zlib, pickle

def read_header(f):
    h = f.readline()
    if h.startswith(b'RPA-3.0') or h.startswith(b'RPA-3.2'):
        parts = h.split()
        return int(parts[1], 16), int(parts[2], 16)
    if h.startswith(b'RPA-2.0'):
        parts = h.split()
        return int(parts[1], 16), 0
    raise ValueError('unknown RPA header: %r' % h[:20])

def iter_entries(idx, key):
    # 新版 Ren'Py：pickle dict {name: [(offset^k, length^k, clen^k)]}，三个字段都异或
    try:
        obj = pickle.loads(idx)
        if isinstance(obj, dict):
            for name, v in obj.items():
                chunks = v if isinstance(v, (list, tuple)) and v and isinstance(v[0], (list, tuple, bytes)) and len(v[0]) >= 3 else [v]
                for ch in chunks:
                    if not isinstance(ch, (list, tuple)) or len(ch) < 3:
                        continue
                    o, l, c = ch[0], ch[1], ch[2]
                    clen = (int(c) ^ key) if isinstance(c, int) else 0
                    yield name, int(o) ^ key, int(l) ^ key, clen
            return
    except Exception:
        pass
    # 退回文本行
    for line in idx.split(b'\n'):
        line = line.strip()
        if not line:
            continue
        parts = line.split(b' ', 3)
        if len(parts) < 4:
            continue
        off_s, len_s, clen_s, name = parts
        yield name.decode('utf-8', 'replace'), int(off_s, 16) ^ key, int(len_s, 16), int(clen_s, 16)

def unpack(path, outdir, only=None):
    with open(path, 'rb') as f:
        offset, key = read_header(f)
        f.seek(offset)
        raw = f.read()
    try:
        idx = zlib.decompress(raw)
    except Exception:
        idx = raw
    entries = 0
    skipped = 0
    for name, off, length, clen in iter_entries(idx, key):
        if isinstance(name, bytes):
            name = name.decode('utf-8', 'replace')
        if only and not name.lower().endswith(tuple(only)):
            continue
        rel = name.replace('/', os.sep)
        dst = os.path.join(outdir, rel)
        d = os.path.dirname(dst)
        if d:
            os.makedirs(d, exist_ok=True)
        with open(path, 'rb') as f:
            f.seek(off)
            data = f.read(clen if clen else length)
        if clen:
            try:
                data = zlib.decompress(data)
            except Exception:
                skipped += 1
                continue
        try:
            with open(dst, 'wb') as o:
                o.write(data)
            entries += 1
        except Exception:
            skipped += 1
    return entries, skipped

if __name__ == '__main__':
    src, dst = sys.argv[1], sys.argv[2]
    only = sys.argv[3].split(',') if len(sys.argv) > 3 else None
    os.makedirs(dst, exist_ok=True)
    e, s = unpack(src, dst, only)
    print('已解出 %d 个，跳过 %d 个 -> %s' % (e, s, dst))
