#!/usr/bin/env python3
# 从 Ren'Py .rpyc 的 pickle 流里抽取字符串常量（不构造对象，避免依赖 renpy 模块）
import sys, os, pickletools, json, re

STR_OPS = {
    'SHORT_BINUNICODE', 'BINUNICODE', 'UNICODE', 'BINSTRING', 'SHORT_BINSTRING',
    'STRING', 'BINUNICODE8', 'BINBYTES', 'SHORT_BINBYTES', 'BINBYTES8'
}

def slot1_payload(data):
    """RENPY RPC2：头 10 字节 + 每个槽 12 字节(slot,start,len)"""
    if not data.startswith(b'RENPY RPC2'):
        return data
    p = 10
    while p + 12 <= len(data):
        slot, start, length = struct_unpack(data, p)
        if slot == 0:
            break
        if slot == 1:
            return data[start:start+length]
        p += 12
    return data

def struct_unpack(data, p):
    import struct
    return struct.unpack('<III', data[p:p+12])

def collect_strings(payload):
    out = []
    try:
        for op, arg, pos in pickletools.genops(payload):
            if op.name in STR_OPS and arg is not None:
                if isinstance(arg, str):
                    out.append(arg)
                elif isinstance(arg, (bytes, bytearray)):
                    try:
                        out.append(arg.decode('utf-8'))
                    except Exception:
                        pass
    except Exception:
        pass
    return out

PATH_RX = re.compile(r'(\\|/|\\.rpy|\\.rpyc|\\.png|\\.jpg|\\.ogg|\\.mp3|\\.wav|\\.ttf|\\.otf|\\.webp|\\.mp4|\\.webm)', re.I)
SPEAK_RX = re.compile(r"[ \u00a0]")

def is_text(s):
    if not s or len(s) < 4:
        return False
    if PATH_RX.search(s):
        return False
    if s.startswith('_') or s.isidentifier():
        return False
    return bool(SPEAK_RX.search(s) or any(c in s for c in ',.!?;:'))

def main(path, out_json=None, dump_n=30):
    data = open(path, 'rb').read()
    payload = slot1_payload(data)
    raw = collect_strings(payload)
    texts = [s for s in raw if is_text(s)]
    uniq = list(dict.fromkeys(texts))
    print('文件: %s' % os.path.basename(path))
    print('  pickle 字符串总数: %d  通过过滤: %d  去重: %d' % (len(raw), len(texts), len(uniq)))
    for s in uniq[:dump_n]:
        print('   -', s[:110].replace('\n', ' '))
    if out_json:
        json.dump(uniq, open(out_json, 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
        print('  已写: %s' % out_json)
    return uniq

if __name__ == '__main__':
    main(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else None,
         int(sys.argv[3]) if len(sys.argv) > 3 else 30)
