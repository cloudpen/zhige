#!/usr/bin/env python3
"""生成枝格的应用图标：深墨底板上一株向右上生长的枝格。

构图取「枝生枝，格连格」之意：左下雅白根格稳住重心，
主枝斜向右上托起晴蓝格，再分出一枝落到陶土格，
三枚方格构成稳固的三角，简约而有生长动势。
"""

import os
import subprocess
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.abspath(__file__))
S = 2048  # 超采样画布


def L(v):
    return int(S * v)


def bezier(p0, p1, p2, p3, n=160):
    pts = []
    for i in range(n + 1):
        t = i / n
        u = 1 - t
        x = u**3 * p0[0] + 3 * u**2 * t * p1[0] + 3 * u * t**2 * p2[0] + t**3 * p3[0]
        y = u**3 * p0[1] + 3 * u**2 * t * p1[1] + 3 * u * t**2 * p2[1] + t**3 * p3[1]
        pts.append((x, y))
    return pts


def at(pts, t):
    return pts[min(len(pts) - 1, max(0, int(round(t * (len(pts) - 1)))))]


# 配色：深墨蓝底板 + 雅白与低饱和晴蓝 / 陶土
SKY = (91, 155, 213)
CLAY = (224, 142, 98)
IVORY = (242, 245, 249)

# 1. 圆角底板：上浅下深的墨蓝渐变，稳重且不抢枝格
mask = Image.new("L", (S, S), 0)
ImageDraw.Draw(mask).rounded_rectangle([0, 0, S - 1, S - 1], radius=L(0.225), fill=255)
bg = Image.new("RGBA", (S, S), (0, 0, 0, 0))
bd = ImageDraw.Draw(bg)
for y in range(S):
    t = y / S
    bd.line([(0, y), (S, y)], fill=(
        int(31 - 13 * t),
        int(40 - 17 * t),
        int(53 - 21 * t),
        255,
    ))
out = Image.new("RGBA", (S, S), (0, 0, 0, 0))
out.paste(bg, (0, 0), mask)

# 极轻的顶缘高光，保留通透感
sheen = Image.new("RGBA", (S, S), (0, 0, 0, 0))
ImageDraw.Draw(sheen).rounded_rectangle(
    [L(0.012), L(0.012), L(0.988), L(0.988)],
    radius=L(0.214), outline=(255, 255, 255, 16), width=L(0.004)
)
out = Image.alpha_composite(out, sheen)

# 2. 枝干：两枚底格托底，主枝上扬至顶端晴蓝格，分枝顺势落到右侧陶土格
root_center = (L(0.22), L(0.72))
sky_center = (L(0.50), L(0.26))
clay_center = (L(0.78), L(0.72))

main = bezier(root_center, (L(0.40), L(0.72)), (L(0.36), L(0.28)), sky_center)
split = at(main, 0.46)
sub = bezier(split, (L(0.53), L(0.48)), (L(0.60), L(0.72)), clay_center)

branch_layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
ld = ImageDraw.Draw(branch_layer)


def draw_branch(pts, color, width):
    """沿曲线连续压印实心圆，得到完全平滑、圆头的枝条"""
    r = width / 2
    for p in pts:
        ld.ellipse([p[0] - r, p[1] - r, p[0] + r, p[1] + r], fill=color + (255,))


draw_branch(main, SKY, L(0.028))
draw_branch(sub, CLAY, L(0.020))
# 分叉节点上的小圆点，强调「枝生枝」
ld.ellipse([split[0] - L(0.011), split[1] - L(0.011),
            split[0] + L(0.011), split[1] + L(0.011)], fill=SKY + (255,))
out = Image.alpha_composite(out, branch_layer)

# 3. 方格：柔和投影 + 纯色圆角格 + 内缘微光；三格构成稳固三角
cards = [
    (0.22, 0.72, 0.160, IVORY),
    (0.50, 0.26, 0.190, SKY),
    (0.78, 0.72, 0.160, CLAY),
]

shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
sd = ImageDraw.Draw(shadow)
for cx, cy, size, _ in cards:
    half = size / 2
    r = [L(cx - half + 0.010), L(cy - half + 0.018),
         L(cx + half + 0.010), L(cy + half + 0.018)]
    sd.rounded_rectangle(r, radius=L(size * 0.20), fill=(0, 0, 0, 105))
shadow = shadow.filter(ImageFilter.GaussianBlur(L(0.016)))
out = Image.alpha_composite(out, shadow)

card_layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
cd = ImageDraw.Draw(card_layer)
for cx, cy, size, color in cards:
    half = size / 2
    r = [L(cx - half), L(cy - half), L(cx + half), L(cy + half)]
    radius = L(size * 0.20)
    cd.rounded_rectangle(r, radius=radius, fill=color + (255,))
    edge = tuple(min(255, int(c * 0.72 + 70)) for c in color) + (110,)
    cd.rounded_rectangle(r, radius=radius, outline=edge, width=L(0.0035))
out = Image.alpha_composite(out, card_layer)

final = out.resize((1024, 1024), Image.Resampling.LANCZOS)
preview = os.path.join("/tmp", "zhige_icon_preview.png")
final.resize((256, 256), Image.Resampling.LANCZOS).save(preview)

iconset = os.path.join(ROOT, "AppIcon.iconset")
os.makedirs(iconset, exist_ok=True)
for size in [16, 32, 64, 128, 256, 512]:
    final.resize((size, size), Image.Resampling.LANCZOS).save(os.path.join(iconset, f"icon_{size}x{size}.png"))
    final.resize((size * 2, size * 2), Image.Resampling.LANCZOS).save(os.path.join(iconset, f"icon_{size}x{size}@2x.png"))
subprocess.run(["iconutil", "-c", "icns", iconset, "-o", os.path.join(ROOT, "AppIcon.icns")], check=True)
print("ICON:", os.path.join(ROOT, "AppIcon.icns"))
