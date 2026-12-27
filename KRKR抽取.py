#!/usr/bin/env python3
# 从 KiriKiri (KAG3) 的 .ks/.scn 明文脚本抽台词
# 用法: python KRKR抽取.py <脚本目录> <槽位> [输出目录]
import sys, os, re, csv, json

# KAG 台词通常包在「」里；也有 『』 与 全角引号
TALK_RX = re.compile(r"[「『]([^「」『』\r\n]{2,2000})[」』]")
# KAG 命令行的说话人名：名字「台词」或 @ 标签行
NAME_RX = re.compile(r"^([^\s@#;*][^「『\r\n]{0,20})[「『]")


def decode(b):
    for enc in ("utf-8-sig", "utf-8", "cp932", "gb18030"):
        try:
            return b.decode(enc), enc
        except UnicodeDecodeError:
            continue
    return b.decode("utf-8", "replace"), "utf-8/replace"


def main():
    src = sys.argv[1]
    slot = sys.argv[2]
    outdir = sys.argv[3] if len(sys.argv) > 3 else os.path.dirname(os.path.abspath(src))
    rows = []
    files = []
    for root, _, names in os.walk(src):
        for n in names:
            if n.lower().endswith((".ks", ".scn", ".txt.scn")):
                files.append(os.path.join(root, n))
    stats = []
    for path in sorted(files):
        with open(path, "rb") as f:
            b = f.read()
        text, enc = decode(b)
        hits = TALK_RX.findall(text)
        stats.append((os.path.relpath(path, src), enc, len(hits)))
        for m in TALK_RX.finditer(text):
            prefix = text[:m.start()]
            line_no = prefix.count("\n") + 1
            ls = prefix.rfind("\n")
            line_head = text[ls + 1:m.start()]
            nm = NAME_RX.match(line_head)
            who = nm.group(1).strip() if nm else ""
            who = re.sub(r"[|#@]", "", who)[:24]
            rows.append({
                "槽位": slot,
                "文件": os.path.relpath(path, src),
                "行": line_no,
                "说话人": who,
                "原文": m.group(1),
            })
    out_tsv = os.path.join(outdir, "%s_KRKR原文.tsv" % slot)
    with open(out_tsv, "w", encoding="utf-8-sig", newline="") as f:
        w = csv.DictWriter(f, fieldnames=["槽位", "文件", "行", "说话人", "原文"], delimiter="\t")
        w.writeheader()
        w.writerows(rows)
    print("扫描 %d 个脚本，抽出 %d 条台词" % (len(files), len(rows)))
    print("有台词的脚本（前 12 个）：")
    for name, enc, n in sorted(stats, key=lambda x: -x[2])[:12]:
        print("  %-40s %-10s %d 条" % (name[:40], enc, n))
    print("输出:", out_tsv)


if __name__ == "__main__":
    main()
