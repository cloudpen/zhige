#!/usr/bin/env python3
"""生成枝格的莫兰迪风格应用图标。"""
import math
import os
import subprocess
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.abspath(__file__))
S = 2048  # 超采样
out = Image.new("RGBA", (S, S), (0, 0, 0, 0))

# 圆角底板
mask = Image.new("L", (S, S), 0)
ImageDraw.Draw(mask).rounded_rectangle([0, 0, S - 1, S - 1], radius=int(S * 0.225), fill=255)
bg = Image.new("RGBA", (S, S), (0, 0, 0, 0))
d = ImageDraw.Draw(bg)
for y in range(S):
    t = y / S
    r = int(40 - 14 * t)
    g = int(43 - 14 * t)
    b = int(48 - 14 * t)
    d.line([(0, y), (S, y)], fill=(r, g, b, 255))
out.paste(bg, (0, 0), mask)

# 画布点阵
dot_layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
dd = ImageDraw.Draw(dot_layer)
step = int(S * 0.062)
for x in range(step, S - step // 2, step):
    for y in range(step, S - step // 2, step):
        rr = S * 0.0026
        dd.ellipse([x - rr, y - rr, x + rr, y + rr], fill=(255, 255, 255, 22))
out = Image.alpha_composite(out, dot_layer)

# 树枝连线（三次贝塞尔）
def bezier(p0, p1, p2, p3, n=120):
    pts = []
    for i in range(n + 1):
        t = i / n
        u = 1 - t
        x = u**3 * p0[0] + 3 * u**2 * t * p1[0] + 3 * u * t**2 * p2[0] + t**3 * p3[0]
        y = u**3 * p0[1] + 3 * u**2 * t * p1[1] + 3 * u * t**2 * p2[1] + t**3 * p3[1]
        pts.append((x, y))
    return pts

def L(v):
    return int(S * v)

root = (L(0.22), L(0.52))
branches = [
    ((L(0.44), L(0.28)), (L(0.60), L(0.28)), (L(0.62), L(0.28)), (126, 158, 178, 235), (0.62, 0.28), "雾蓝"),
    ((L(0.44), L(0.52)), (L(0.60), L(0.52)), (L(0.62), L(0.52)), (128, 158, 136, 235), (0.62, 0.52), "苔绿"),
    ((L(0.44), L(0.76)), (L(0.60), L(0.76)), (L(0.62), L(0.76)), (186, 130, 114, 235), (0.62, 0.76), "陶土"),
]

line_layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
ld = ImageDraw.Draw(line_layer)
for c1, c2, end, color, pos, _ in branches:
    pts = bezier(root, c1, c2, end)
    ld.line(pts, fill=color, width=int(S * 0.011), joint="curve")
    r = S * 0.011
    ld.ellipse([root[0] - r, root[1] - r, root[0] + r, root[1] + r], fill=(220, 210, 198, 240))
# 主干左侧圆角根卡片
ld.rounded_rectangle([L(0.13), L(0.44), L(0.24), L(0.60)], radius=int(S * 0.022),
                     fill=(52, 56, 62, 245), outline=(220, 210, 198, 150), width=int(S * 0.004))
out = Image.alpha_composite(out, line_layer)

# 三个节点卡片
card_layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
cd = ImageDraw.Draw(card_layer)
for c1, c2, end, color, (px, py), _ in branches:
    x0, y0 = L(px), L(py - 0.085)
    x1, y1 = L(px + 0.24), L(py + 0.085)
    # 阴影
    cd.rounded_rectangle([x0 + 8, y0 + 18, x1 + 8, y1 + 18], radius=int(S * 0.024), fill=(0, 0, 0, 70))
    cd.rounded_rectangle([x0, y0, x1, y1], radius=int(S * 0.024),
                         fill=(56, 59, 65, 255), outline=(color[0], color[1], color[2], 180), width=int(S * 0.004))
    # 色条与圆点
    cd.rounded_rectangle([x0, y0, x0 + L(0.010), y1], radius=int(S * 0.004), fill=color)
    r = L(0.011)
    cd.ellipse([x0 + L(0.028) - r, y0 + L(0.032) - r, x0 + L(0.028) + r, y0 + L(0.032) + r], fill=color)
    # 两行内容条
    cd.rounded_rectangle([x0 + L(0.032), y0 + L(0.062), x0 + L(0.18), y0 + L(0.076)],
                         radius=int(S * 0.004), fill=(224, 218, 210, 175))
    cd.rounded_rectangle([x0 + L(0.032), y0 + L(0.104), x0 + L(0.14), y0 + L(0.116)],
                         radius=int(S * 0.004), fill=(224, 218, 210, 95))
# 根卡片内容条
cd.rounded_rectangle([L(0.156), L(0.49), L(0.216), L(0.504)], radius=int(S * 0.004), fill=(224, 218, 210, 175))
cd.rounded_rectangle([L(0.156), L(0.532), L(0.202), L(0.544)], radius=int(S * 0.004), fill=(224, 218, 210, 95))
out = Image.alpha_composite(out, card_layer)

final = out.resize((1024, 1024), Image.Resampling.LANCZOS)

iconset = os.path.join(ROOT, "AppIcon.iconset")
os.makedirs(iconset, exist_ok=True)
for size in [16, 32, 64, 128, 256, 512]:
    final.resize((size, size), Image.Resampling.LANCZOS).save(os.path.join(iconset, f"icon_{size}x{size}.png"))
    final.resize((size * 2, size * 2), Image.Resampling.LANCZOS).save(os.path.join(iconset, f"icon_{size}x{size}@2x.png"))
subprocess.run(["iconutil", "-c", "icns", iconset, "-o", os.path.join(ROOT, "AppIcon.icns")], check=True)
print("ICON:", os.path.join(ROOT, "AppIcon.icns"))
