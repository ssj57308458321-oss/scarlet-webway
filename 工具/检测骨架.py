# -*- coding: utf-8 -*-
"""用 ControlNet 扩展自带的 openpose body 检测器，把立绘抽成原生 openpose 骨架图。
只依赖 body_pose_model.pth（不需要 hand/face 权重）。
用法: python 检测骨架.py 输入图.png 输出骨架.png

说明：这里不走 `import annotator.openpose`，因为它的 __init__.py 会 import webui 的 modules。
改为手工把 openpose 目录注册成一个包，再按相对导入加载 body/util。
"""
import sys, os, types, importlib.util
import cv2
import numpy as np

EXT = r'D:\SD\sd-webui-aki\sd-webui-aki-v4.7\sd-webui-aki-v4.7\extensions\sd-webui-controlnet'
OP_DIR = os.path.join(EXT, 'annotator', 'openpose')

pkg = types.ModuleType('op')
pkg.__path__ = [OP_DIR]
sys.modules['op'] = pkg


def load(name):
    spec = importlib.util.spec_from_file_location('op.' + name, os.path.join(OP_DIR, name + '.py'))
    mod = importlib.util.module_from_spec(spec)
    sys.modules['op.' + name] = mod
    spec.loader.exec_module(mod)
    return mod


load('util')
load('model')
load('types')
body_mod = load('body')
Body = body_mod.Body
draw_bodypose = sys.modules['op.util'].draw_bodypose

src = sys.argv[1]
out = sys.argv[2]
model_pth = os.path.join(EXT, 'annotator', 'downloads', 'openpose', 'body_pose_model.pth')

est = Body(model_pth)
import torch
dev = torch.device('cuda' if torch.cuda.is_available() else 'cpu')
est.cn_device = dev
est.model.to(dev)
img = cv2.imdecode(np.fromfile(src, dtype=np.uint8), cv2.IMREAD_COLOR)
img = img[:, :, ::-1].copy()   # BGR -> RGB（与扩展内一致）
H, W = img.shape[:2]
cand, subset = est(img)
bodies = est.format_body_result(cand, subset)
print('detected bodies:', len(bodies))

canvas = np.zeros((H, W, 3), dtype=np.uint8)
for b in bodies:
    canvas = draw_bodypose(canvas, b.keypoints)
cv2.imencode('.png', canvas)[1].tofile(out)
print('saved', out, W, H)
