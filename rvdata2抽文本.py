#!/usr/bin/env python3
# 从 RPG Maker VX Ace 的 rvdata2（Ruby Marshal 4.8）里抽对话文本
# 用法: python rvdata2抽文本.py <Data目录> [输出tsv]
import sys, os, json

TALK_CODES = {401, 405, 102}  # 对话行 / 选项文本 / 选项


class Unpacker:
    def __init__(self, data):
        self.d = data
        self.p = 0
        self.refs = []

    def u8(self):
        b = self.d[self.p]
        self.p += 1
        return b

    def take(self, n):
        v = self.d[self.p:self.p + n]
        self.p += n
        return v

    def long(self):
        b = self.u8()
        if b == 0:
            return 0
        if 1 <= b <= 127:
            return b
        if b >= 252:
            return int.from_bytes(self.take(256 - b), "little")
        return b - 256

    def sym(self):
        b = self.u8()
        if b == 58:
            ln = self.long()
            s = self.take(ln).decode("utf-8", "replace")
            self.refs.append(s)
            return s
        if b == 59:
            return self.refs[self.long()]
        raise ValueError("sym 起点异常 %d" % b)

    def value(self):
        t = self.u8()
        c = chr(t)
        if c == "0":
            return None
        if c == "T":
            return True
        if c == "F":
            return False
        if c == "i":
            return self.long()
        if c == '"':
            ln = self.long()
            s = self.take(ln).decode("utf-8", "replace")
            self.refs.append(s)
            return s
        if c == "[":
            n = self.long()
            lst = []
            self.refs.append(lst)
            for _ in range(n):
                lst.append(self.value())
            return lst
        if c == "{":
            n = self.long()
            h = {}
            self.refs.append(h)
            for _ in range(n):
                k = self.value()
                h[k] = self.value()
            return h
        if c == "o":
            cls = self.sym()
            n = self.long()
            d = {"__class__": cls}
            self.refs.append(d)
            for _ in range(n):
                k = self.sym()
                d[k] = self.value()
            return d
        if c == "I":
            obj = self.value()
            n = self.long()
            for _ in range(n):
                self.sym()
                self.value()
            return obj
        if c == "@":
            i = self.long()
            return self.refs[i] if 0 <= i < len(self.refs) else None
        if c in "luf":
            raise ValueError("不支持的类型 %s" % c)
        raise ValueError("未知类型 %r 位置 %d" % (c, self.p))


def load(path):
    with open(path, "rb") as f:
        data = f.read()
    assert data[:2] == b"\x04\x08", "不是 Marshal 4.8: %r" % data[:2]
    u = Unpacker(data)
    u.p = 2
    return u.value()


def collect(node, out):
    """递归找 RPG::EventCommand，收 401/405/102 的文本"""
    if isinstance(node, dict):
        if node.get("__class__") == "RPG::EventCommand":
            code = node.get("@code")
            params = node.get("@parameters") or []
            if code in TALK_CODES and params and isinstance(params[0], str):
                out.append((code, params[0]))
        for v in node.values():
            collect(v, out)
    elif isinstance(node, list):
        for v in node:
            collect(v, out)


def main():
    src = sys.argv[1]
    files = [f for f in sorted(os.listdir(src)) if f.lower().endswith(".rvdata2")]
    total = 0
    rows = []
    for fn in files:
        path = os.path.join(src, fn)
        try:
            tree = load(path)
        except Exception as e:
            print("  [跳过] %s: %s" % (fn, e))
            continue
        out = []
        collect(tree, out)
        if not out:
            continue
        total += len(out)
        rows.append((fn, len(out)))
        for code, text in out:
            rows_text = None
    print("扫描 %d 个 rvdata2，命中 %d 条对话/选项文本" % (len(files), total))
    print("有文本的文件（前 15 个）：")
    for fn, n in sorted(rows, key=lambda x: -x[1])[:15]:
        print("  %-28s %d 条" % (fn, n))


if __name__ == "__main__":
    main()
