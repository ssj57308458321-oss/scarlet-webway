#!/usr/bin/env python3
# KiriKiri XP3 解包（索引自动探测：明文 / zlib）
# 用法: python xp3解包.py <x.xp3> <输出目录> [后缀过滤,逗号分隔]
import sys, os, struct, zlib

MAGIC = b"XP3\r\n \n\x1a\x8b\x67\x01"


def u32(b, o):
    return struct.unpack("<I", b[o:o + 4])[0]


def u64(b, o):
    return struct.unpack("<Q", b[o:o + 8])[0]


def parse_index(d):
    pos = 0
    entries = []
    n = len(d)
    while pos + 12 <= n:
        tag = d[pos:pos + 4]
        size = u64(d, pos + 4)
        pos += 12
        if tag != b"File":
            pos += size
            continue
        end = pos + size
        name = None
        segs = []
        info_size = 0
        flags = 0
        while pos + 12 <= end:
            t = d[pos:pos + 4]
            sz = u64(d, pos + 4)
            body = pos + 12
            if t == b"info":
                flags = u32(d, body)
                orig = u64(d, body + 4)
                comp = u64(d, body + 12)
                nlen = struct.unpack("<H", d[body + 20:body + 22])[0]
                name = d[body + 22:body + 22 + nlen * 2].decode("utf-16-le", "replace")
                info_size = comp
            elif t == b"segm":
                cnt = u32(d, body)
                p2 = body + 4
                got = []
                for _ in range(cnt):
                    if p2 + 16 > body + sz:
                        break
                    got.append((u64(d, p2), u64(d, p2 + 8)))
                    p2 += 16
                if got:
                    segs = got
            pos = body + sz
        pos = end
        entries.append((name, segs, info_size, flags))
    return entries


def scan_index(path, fs):
    """index_offset 被篡改（指向诱饵图）时，全文件扫描能解出多条目索引的 zlib 流"""
    import mmap
    with open(path, "rb") as fh:
        mm = mmap.mmap(fh.fileno(), 0, access=mmap.ACCESS_READ)
        try:
            pos = 0
            while True:
                pos = mm.find(b"\x78\xda", pos)
                if pos < 0:
                    return None, None
                try:
                    probe = zlib.decompressobj().decompress(mm[pos:pos + 6000])
                except Exception:
                    pos += 1
                    continue
                if probe.count(b"File") >= 2 and b"info" in probe:
                    out = zlib.decompressobj().decompress(mm[pos:fs])
                    return out, "zlib@%d(scan)" % pos
                pos += 1
        finally:
            mm.close()


def read_index(f, fs, path=None):
    f.seek(11)
    off = struct.unpack("<Q", f.read(8))[0]
    if not (8 <= off < fs):
        return None, None
    f.seek(off)
    head = f.read(16)
    candidates = []
    if head[:4] == b"File" or b"File" in head[:12]:
        candidates.append((off, "raw"))
    f.seek(off)
    probe = f.read(64)
    for i in range(0, max(1, len(probe) - 1)):
        if probe[i:i + 2] in (b"\x78\x9c", b"\x78\xda", b"\x78\x01"):
            candidates.append((off + i, "zlib"))
            break
    for start, kind in candidates:
        f.seek(start)
        raw = f.read(fs - start)
        if kind == "zlib":
            try:
                d = zlib.decompressobj()
                out = d.decompress(raw)
                if len(out) > 1024 and out.count(b"File") >= 1:
                    return out, "zlib@%d" % start
            except Exception:
                continue
        else:
            return raw, "raw@%d" % start
    if path:
        return scan_index(path, fs)
    return None, None


SCRIPT_EXT = {".ks", ".scn", ".tjs", ".txt", ".asd", ".csv"}


def score_utf16(b):
    try:
        s = b.decode("utf-16", "strict")
    except UnicodeDecodeError:
        return -1.0
    if not s:
        return -1.0
    good = sum(1 for c in s if c.isprintable() or c in "\r\n\t")
    jp = sum(1 for c in s if "\u3040" <= c <= "\u30ff" or "\u4e00" <= c <= "\u9fff")
    return (good / len(s)) + (1.0 if jp > 5 else 0.0)


def text_score(s):
    jp = sum(1 for c in s if 0x3040 <= ord(c) <= 0x30ff)
    asc = sum(1 for c in s if c in "\r\n\t" or 0x20 <= ord(c) < 0x7f)
    pua = sum(1 for c in s if 0xe000 <= ord(c) <= 0xf8ff)
    ctrl = sum(1 for c in s if ord(c) < 0x20 and c not in "\r\n\t")
    return jp * 2 + asc - pua * 3 - ctrl * 3


def guess_key(data, sample=2048):
    """先按 BOM 直推 key；不行再用 256 key 特征评分兜底"""
    if len(data) >= 2:
        k0 = data[0] ^ 0xFF
        if (data[1] ^ k0) == 0xFE:
            return k0, 10 ** 9
    s0 = data[:sample]
    if len(s0) % 2:
        s0 = s0[:-1]
    best_k, best_sc = None, -10 ** 9
    for k in range(256):
        d = bytes(c ^ k for c in s0)
        s = d.decode("utf-16", "replace")
        sc = text_score(s)
        if sc > best_sc:
            best_k, best_sc = k, sc
    return best_k, best_sc


def looks_plain(data):
    """判断解压后是否本来就是明文脚本（utf-8 或 cp932），返回编码名或 None"""
    try:
        s = data.decode("utf-8")
        jp = sum(1 for c in s if 0x3040 <= ord(c) <= 0x30ff)
        pr = sum(1 for c in s if c.isprintable() or c in "\r\n\t") / max(1, len(s))
        if jp >= 10 or pr > 0.95:
            return "utf-8"
    except UnicodeDecodeError:
        pass
    try:
        s = data.decode("cp932")
        jp = sum(1 for c in s if 0x3040 <= ord(c) <= 0x30ff)
        if jp >= 20:
            return "cp932"
    except UnicodeDecodeError:
        pass
    return None


def extract_one(f, segs, size_hint):
    """返回 (bytes, 解码方式)；段首是 zlib 头则解压，再尝试 XOR 0x95 的 UTF-16 解密"""
    f.seek(segs[0][0])
    blob = f.read(min(size_hint + 4096, 200 << 20))
    if blob[:1] == b"\x78":
        d = zlib.decompressobj()
        out = d.decompress(blob)
    else:
        out = blob[:segs[0][1]]
    if out[:2] == b"\xff\xfe":
        return out, "utf16"
    de = bytes(c ^ 0x95 for c in out)
    if de[:2] == b"\xff\xfe":
        return de, "xor95-utf16"
    return out, "raw"


def main():
    src, outdir = sys.argv[1], sys.argv[2]
    filt = set()
    if len(sys.argv) > 3:
        filt = {("." + x.strip().lstrip(".")).lower() for x in sys.argv[3].split(",") if x.strip()}
    fs = os.path.getsize(src)
    with open(src, "rb") as f:
        head = f.read(11)
        if head != MAGIC:
            print("警告：magic 不标准 %r" % head)
        idx, how = read_index(f, fs, src)
        if idx is None:
            raise SystemExit("索引解析失败")
        print("索引解析方式: %s，解出 %d 字节" % (how, len(idx)))
        entries = parse_index(idx)
        print("条目 %d 个" % len(entries))
        n_out = n_skip = 0
        total = 0
        k_dec = {}
        for name, segs, comp, flags in entries:
            if not name or not segs:
                continue
            ext = os.path.splitext(name)[1].lower()
            if filt and ext not in filt:
                n_skip += 1
                continue
            data, how2 = extract_one(f, segs, comp)
            if not data:
                n_skip += 1
                continue
            if ext in SCRIPT_EXT:
                if flags & 0x80000000:
                    k, sc = guess_key(data)
                    need = min(len(data) // 2, 2048) * 0.3
                    if k is not None and sc > need:
                        data, how2 = bytes(c ^ k for c in data), "xor-0x%02x" % k
                elif data[:2] == b"\xff\xfe" or data[:2] == b"\xfe\xff":
                    how2 = "plain-utf16"
                else:
                    try:
                        data = data.decode("cp932").encode("utf-8")
                        how2 = "plain-cp932"
                    except UnicodeDecodeError:
                        how2 = "plain"
            k_dec[how2] = k_dec.get(how2, 0) + 1
            if how2 in ("utf16", "xor95-utf16", "xor95") or how2.startswith("xor-0x"):
                try:
                    data = data.decode("utf-16").encode("utf-8")
                except UnicodeDecodeError:
                    pass
            safe = os.path.normpath(name.replace("\\", "/")).lstrip("/")
            dst = os.path.join(outdir, safe)
            os.makedirs(os.path.dirname(dst) or outdir, exist_ok=True)
            with open(dst, "wb") as g:
                g.write(data)
            n_out += 1
            total += len(data)
        print("导出 %d 个（跳过 %d），共 %.1f MB" % (n_out, n_skip, total / 1048576.0))
        print("解码方式分布:", k_dec)


if __name__ == "__main__":
    main()
