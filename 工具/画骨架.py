# -*- coding: utf-8 -*-
"""按 COCO-18 关键点手绘 openpose 骨架图（画完即可直接喂 ControlNet，不需要检测模型）。
用法： python 画骨架.py 输出.png [宽 高]
姿势：正面站立 + 双手叉腰（Q 版比例，头大身短）
"""
import sys, json, math
from PIL import Image, ImageDraw

W = int(sys.argv[2]) if len(sys.argv) > 2 else 512
H = int(sys.argv[3]) if len(sys.argv) > 3 else 768
out = sys.argv[1] if len(sys.argv) > 1 else 'pose.png'

# 关键点（按 512x768 设计，再按比例缩放）
pts = {
    'nose':        (256, 158),
    'neck':        (256, 246),
    'r_shoulder':  (206, 258),
    'r_elbow':     (150, 316),
    'r_wrist':     (200, 366),   # 手落在髋外侧（叉腰）
    'l_shoulder':  (306, 258),
    'l_elbow':     (362, 316),
    'l_wrist':     (312, 366),
    'r_hip':       (234, 372),
    'r_knee':      (238, 512),
    'r_ankle':     (240, 636),
    'l_hip':       (278, 372),
    'l_knee':      (274, 512),
    'l_ankle':     (272, 636),
    'r_eye':       (238, 150),
    'l_eye':       (274, 150),
    'r_ear':       (206, 158),
    'l_ear':       (306, 158),
}
sx, sy = W / 512.0, H / 768.0
for k, (x, y) in pts.items():
    pts[k] = (x * sx, y * sy)

img = Image.new('RGB', (W, H), (0, 0, 0))
d = ImageDraw.Draw(img)

STICK = (255, 255, 255)
JOINT = (255, 255, 255)
R_COL = (255, 0, 0)
L_COL = (0, 170, 255)
FACE = (255, 255, 0)

LW = max(3, int(min(W, H) / 110))       # 线宽
JR = max(3, int(min(W, H) / 120))       # 关节半径


def limb(a, b, color):
    d.line([pts[a], pts[b]], fill=color, width=LW)


# 躯干
limb('neck', 'r_shoulder', STICK)
limb('neck', 'l_shoulder', STICK)
limb('neck', 'r_hip', STICK)
limb('neck', 'l_hip', STICK)
limb('r_shoulder', 'r_hip', STICK)
limb('l_shoulder', 'l_hip', STICK)
limb('r_hip', 'l_hip', STICK)

# 左臂（观察者右）
limb('l_shoulder', 'l_elbow', L_COL)
limb('l_elbow', 'l_wrist', L_COL)
# 右臂
limb('r_shoulder', 'r_elbow', R_COL)
limb('r_elbow', 'r_wrist', R_COL)
# 腿
limb('r_hip', 'r_knee', R_COL)
limb('r_knee', 'r_ankle', R_COL)
limb('l_hip', 'l_knee', L_COL)
limb('l_knee', 'l_ankle', L_COL)

# 头
head_c = pts['neck']
head_r = 0.115 * H
d.ellipse([head_c[0] - head_r, head_c[1] - head_r * 2.1,
           head_c[0] + head_r, head_c[1] - head_r * 0.15], outline=FACE, width=LW)
d.line([pts['neck'], (head_c[0], head_c[1] - head_r * 1.9)], fill=FACE, width=LW)
# 眼睛 / 耳朵
for k in ('r_eye', 'l_eye'):
    d.ellipse([pts[k][0] - JR, pts[k][1] - JR, pts[k][0] + JR, pts[k][1] + JR], fill=FACE)
for k in ('r_ear', 'l_ear'):
    d.ellipse([pts[k][0] - JR, pts[k][1] - JR, pts[k][0] + JR, pts[k][1] + JR], fill=FACE)
# 鼻子
d.ellipse([pts['nose'][0] - JR, pts['nose'][1] - JR, pts['nose'][0] + JR, pts['nose'][1] + JR], fill=FACE)

# 关节圆点
for k in ('neck', 'r_shoulder', 'l_shoulder', 'r_elbow', 'l_elbow', 'r_wrist', 'l_wrist',
          'r_hip', 'l_hip', 'r_knee', 'l_knee', 'r_ankle', 'l_ankle'):
    d.ellipse([pts[k][0] - JR, pts[k][1] - JR, pts[k][0] + JR, pts[k][1] + JR], fill=JOINT)

img.save(out)
print(json.dumps(pts))
print('saved', out, W, H)
