# -*- coding: utf-8 -*-
"""本地 inpainting 做闭眼：只重绘眼睛区域，其余像素保持不变。
用法: python 本地闭眼.py [--model anything-v5-PrtRE.safetensors] [--denoise 0.7]
"""
import argparse, base64, io, json, urllib.request
from PIL import Image, ImageDraw

API = "http://127.0.0.1:7870"
SRC = r"D:\cs复盘文件\整理脚本\界面素材\芙兰朵露_立绘.png"
OUT = r"D:\cs复盘文件\整理脚本\界面素材\芙兰朵露_立绘_闭眼_本地.png"

EYES = [(174, 100, 204, 132), (216, 98, 246, 130)]   # x0,y0,x1,y1


def b64(img):
    buf = io.BytesIO(); img.save(buf, format="PNG"); return base64.b64encode(buf.getvalue()).decode()


def post(path, payload):
    req = urllib.request.Request(API + path, data=json.dumps(payload).encode(),
                                 headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=600) as r:
        return json.loads(r.read().decode())


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--model", default="anything-v5-PrtRE.safetensors")
    ap.add_argument("--denoise", type=float, default=0.7)
    ap.add_argument("--steps", type=int, default=30)
    ap.add_argument("--cfg", type=float, default=7.0)
    ap.add_argument("--seed", type=int, default=1234567)
    a = ap.parse_args()

    base = Image.open(SRC).convert("RGBA")
    W, H = base.size

    # 初始化图：透明处铺白，SD 只认 RGB
    flat = Image.new("RGB", (W, H), (255, 255, 255))
    flat.paste(base, (0, 0), base)

    # mask：白=重绘区域（眼睛椭圆，外扩 4px）
    mask = Image.new("RGB", (W, H), (0, 0, 0))
    d = ImageDraw.Draw(mask)
    for (x0, y0, x1, y1) in EYES:
        d.ellipse([x0 - 3, y0 - 2, x1 + 3, y1 + 2], fill=(255, 255, 255))

    post("/sdapi/v1/options", {"sd_model_checkpoint": a.model})

    payload = {
        "init_images": [b64(flat)],
        "mask": b64(mask),
        "prompt": ("eyes closed, eyelids down, calm sleeping expression, 1girl, chibi, blonde hair, "
                   "red eyes hidden, masterpiece, best quality"),
        "negative_prompt": ("open eyes, iris visible, red eyes, squinting, half-closed eyes, extra eyes, "
                            "deformed face, text, watermark"),
        "steps": a.steps, "cfg_scale": a.cfg, "seed": a.seed,
        "denoising_strength": a.denoise,
        "sampler_name": "DPM++ 2M Karras",
        "width": W, "height": H,
        "mask_blur": 6, "inpainting_fill": 0, "inpaint_full_res": True,
        "inpaint_full_res_padding": 32, "inpainting_mask_invert": False,
        "resize_mode": 0,
    }
    res = post("/sdapi/v1/img2img", payload)
    out = Image.open(io.BytesIO(base64.b64decode(res["images"][0].split(",")[-1]))).convert("RGB")

    # 把原图的 alpha 贴回来
    rgba = out.convert("RGBA")
    rgba.putalpha(base.getchannel("A"))
    rgba.save(OUT)
    print("saved", OUT, rgba.size)


if __name__ == "__main__":
    main()
