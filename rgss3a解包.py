#!/usr/bin/env python3
# RGSSAD 归档解包：支持标准 v1/v3 与 "seed*9+3" 变体（A5638/A5658 那种）
# 用法: python rgss3a解包.py <归档文件> <输出目录>
import sys, os, struct

MAGIC = b"RGSSAD\x00"
try:
    import numpy as _np
except Exception:
    _np = None


def xor_cyc(buf, key):
    """key 的 4 字节循环 XOR，key 不变"""
    n = len(buf)
    if n == 0:
        return b""
    p = bytes([(key >> (8 * i)) & 0xFF for i in range(4)])
    if _np is not None:
        arr = _np.frombuffer(buf, dtype=_np.uint8)
        mask = _np.frombuffer((p * ((n // 4) + 1))[:n], dtype=_np.uint8)
        return _np.bitwise_xor(arr, mask).tobytes()
    out = bytearray(buf)
    for j in range(4):
        for i in range(j, n, 4):
            out[i] ^= p[j]
    return bytes(out)


def xor_evo(buf, key):
    """标准算法：逐字节演化 key = key*7+3"""
    out = bytearray(len(buf))
    k = key
    for i, b in enumerate(buf):
        out[i] = b ^ (k & 0xFF)
        k = (k * 7 + 3) & 0xFFFFFFFF
    return bytes(out)


def is_marshal(b):
    return len(b) >= 2 and b[0] == 0x04 and 0x08 <= b[1] <= 0x09


def printable(nm):
    return all(32 <= c < 127 for c in nm)


def probe_variant(f, fs):
    """变体：u32@8 = seed, key = seed*9+3, 条目从 12 起，key 不递推"""
    f.seek(8)
    seed = struct.unpack("<I", f.read(4))[0]
    if not (0 < seed < fs):
        return None
    key = (seed * 9 + 3) & 0xFFFFFFFF
    pos = 12
    for _ in range(3):
        if pos + 16 > seed:
            return None
        f.seek(pos)
        off, size, akey, nlen = struct.unpack("<IIII", xor_cyc(f.read(16), key))
        if not (0 < nlen <= 512 and seed <= off < fs and 0 < size <= fs):
            return None
        f.seek(pos + 16)
        nm = xor_cyc(f.read(nlen), key)
        if not printable(nm) or b"/" not in nm and b"\\" not in nm:
            return None
        pos += 16 + nlen
    return seed, key


def probe_standard(f, fs, version):
    """标准：key 从 3 起，字段整值 XOR，每条目后 key*7+3"""
    key = 3
    pos = 8
    for _ in range(3):
        f.seek(pos)
        hdr = f.read(16)
        if len(hdr) < 16:
            return None
        off = struct.unpack("<I", hdr[0:4])[0] ^ key
        size = struct.unpack("<I", hdr[4:8])[0] ^ key
        if version >= 3:
            nlen = struct.unpack("<I", hdr[12:16])[0] ^ key
        else:
            nlen = struct.unpack("<I", hdr[8:12])[0] ^ key
        if not (0 < nlen <= 512 and 8 < off <= fs and 0 < size <= fs):
            return None
        name_off = pos + (16 if version >= 3 else 12)
        f.seek(name_off)
        nm = xor_evo(f.read(nlen), key)
        if not printable(nm):
            return None
        pos = name_off + nlen
        key = (key * 7 + 3) & 0xFFFFFFFF
    return 3


def unpack(archive, outdir):
    fs = os.path.getsize(archive)
    with open(archive, "rb") as f:
        head = f.read(8)
        if not head.startswith(MAGIC):
            raise SystemExit("不是 RGSSAD 归档：头 = %r" % (head,))
        version = head[7]
        v = probe_variant(f, fs)
        if v:
            seed, key = v
            print("变体格式（seed*9+3）  seed=%d  key=0x%08X" % (seed, key))
            mode = "variant"
        else:
            k0 = probe_standard(f, fs, version)
            if k0 is None:
                raise SystemExit("两种格式都探测失败：%s" % archive)
            print("标准 RGSSAD v%d  初始 key=%d" % (version, k0))
            mode = "std"
        n_entries = n_marshal = total = 0
        cur_key = 3
        pos = 12 if mode == "variant" else 8
        while True:
            if mode == "variant":
                if pos + 16 > seed:
                    break
                f.seek(pos)
                off, size, akey, nlen = struct.unpack("<IIII", xor_cyc(f.read(16), key))
                f.seek(pos + 16)
                nm = xor_cyc(f.read(nlen), key)
                pos += 16 + nlen
                datakey, dec = akey, xor_cyc
            else:
                f.seek(pos)
                hdr = f.read(16 if version >= 3 else 12)
                if len(hdr) < (16 if version >= 3 else 12):
                    break
                off = struct.unpack("<I", hdr[0:4])[0] ^ cur_key
                size = struct.unpack("<I", hdr[4:8])[0] ^ cur_key
                if version >= 3:
                    datakey = struct.unpack("<I", hdr[8:12])[0] ^ cur_key
                    nlen = struct.unpack("<I", hdr[12:16])[0] ^ cur_key
                else:
                    datakey = cur_key
                    nlen = struct.unpack("<I", hdr[8:12])[0] ^ cur_key
                nm = xor_evo(f.read(nlen), cur_key)
                pos = f.tell()
                cur_key = (cur_key * 7 + 3) & 0xFFFFFFFF
                dec = xor_evo
            if not (0 < nlen <= 4096):
                print("条目长度异常 %d，解析中止" % nlen)
                break
            try:
                name = nm.decode("utf-8")
            except UnicodeDecodeError:
                name = nm.decode("gbk", "replace")
            cur = f.tell()
            f.seek(off)
            data = dec(f.read(size), datakey)
            f.seek(cur)
            n_entries += 1
            total += len(data)
            safe = os.path.normpath(name).replace("\\", "/").lstrip("/")
            if safe.startswith("../") or ":" in safe:
                continue
            dst = os.path.join(outdir, safe)
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            with open(dst, "wb") as g:
                g.write(data)
            if name.lower().endswith(".rvdata2"):
                n_marshal += 1
                if not is_marshal(data):
                    print("  [非Marshal] %s 头=%r" % (safe, data[:6]))
        print("解出 %d 个文件，共 %.1f MB，rvdata2 %d 个" % (n_entries, total / 1048576.0, n_marshal))


if __name__ == "__main__":
    if len(sys.argv) < 3:
        raise SystemExit("用法: python rgss3a解包.py <归档文件> <输出目录>")
    unpack(sys.argv[1], sys.argv[2])
