"""
把设备原始截图（19.5:9 全面屏）转为 AppGallery 要求的 9:16、1080x1920。

做法：
1. 裁掉状态栏（y 0-108）和底部手势条（y 2300-2340），去掉系统界面；
2. 左右各补 ~77px，颜色取同一行截图边缘的页面背景色（渐变逐行采样），
   不产生白边/黑边/透明边；
3. 等比缩放到 1080x1920。

源图必须为 1080x2340；如换设备采集，先改 CROP_TOP/CROP_BOTTOM 并保证
剩余高度能被 16 整除（9:16 才能得到整数宽度）。

用法：python make_store_shots.py
"""
import os
from PIL import Image

SRC_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "drafts")
DST_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "final")

FILES = [
    "02-正在播放.png",
    "03-AI推荐.png",
    "05-我的.png",
]

W, H = 1080, 2340
CROP_TOP = 108          # 状态栏文字在 y<=70
CROP_BOTTOM = 40        # 手势条在 y=2310-2324，其余内容止于 y<=2290
CROP_SIDE = 3           # 源图 x=1 与 x=W-2 各有一条 1px 亮线（设备渲染伪影），裁掉
EDGE_SAMPLES = 16       # 每行取边缘 16px 求均值，避免复制 1px 噪点


def row_color(px, y, x0):
    r = g = b = 0
    for x in range(x0, x0 + EDGE_SAMPLES):
        c = px[x, y]
        r += c[0]; g += c[1]; b += c[2]
    n = EDGE_SAMPLES
    return (r // n, g // n, b // n)


def convert(name):
    src = os.path.join(SRC_DIR, name)
    im = Image.open(src).convert("RGB")
    assert im.size == (W, H), f"{name} 尺寸 {im.size}，本脚本只处理 {W}x{H}"
    core_h = H - CROP_TOP - CROP_BOTTOM
    core_w = W - CROP_SIDE * 2
    assert core_h % 16 == 0, "裁剪后高度必须能被 16 整除"
    out_w = core_h * 9 // 16
    pad_l = (out_w - core_w) // 2
    pad_r = out_w - core_w - pad_l

    core = im.crop((CROP_SIDE, CROP_TOP, W - CROP_SIDE, H - CROP_BOTTOM))
    canvas = Image.new("RGB", (out_w, core_h))
    canvas.paste(core, (pad_l, 0))

    spx, cpx = core.load(), canvas.load()
    for y in range(core_h):
        left = row_color(spx, y, 2)
        right = row_color(spx, y, core_w - 2 - EDGE_SAMPLES)
        for x in range(pad_l):
            cpx[x, y] = left
        for x in range(pad_l + core_w, out_w):
            cpx[x, y] = right

    out = canvas.resize((1080, 1920), Image.LANCZOS)
    dst = os.path.join(DST_DIR, name)
    out.save(dst, optimize=True)
    print(f"{name}: {im.size} -> 1080x1920  {os.path.getsize(dst)/1024:.0f} KB")


def main():
    os.makedirs(DST_DIR, exist_ok=True)
    for name in FILES:
        convert(name)


if __name__ == "__main__":
    main()
