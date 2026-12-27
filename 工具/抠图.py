# -*- coding: utf-8 -*-
"""本地抠图 + 木箱合成。
用法：
  python 抠图.py 输入.png 输出_透明.png [模型名]
模型默认 isnet-anime（动漫/二次元效果最好），首次会下载约 170 MB 到 %U2NET_HOME%。
"""
import sys, os
os.environ.setdefault('U2NET_HOME', r'D:\SD\_u2net')
from rembg import remove, new_session
from PIL import Image

src, dst = sys.argv[1], sys.argv[2]
model = sys.argv[3] if len(sys.argv) > 3 else 'isnet-anime'

sess = new_session(model)
img = Image.open(src)
out = remove(img, session=sess, alpha_matting=False)
out.save(dst)
print('saved', dst, out.size, out.mode)
