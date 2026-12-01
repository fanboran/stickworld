# -*- coding: utf-8 -*-
"""hand_stone.py —— 手绘平涂石材贴图生成器（乱石琢石族，创始人 2026-12-01 裁决的画风）。

为什么要新写一份（不走 `pbr_stone.js`）：
    样例贴图（`pbr.html`）的乱石布局是环绕错缝的——石块可以跨过贴图 u=0/1，贴图边界落在
    石块中间；街景里卡片/开间的两端对齐到贴图边界时石块就被从中间切开（创始人指出的「截断
    不在缝隙上」）。`pbr_stone.js` 是样例的逐字抽取、规矩不许改，所以另立本文件：每一层的
    左右两端强制是石缝（贴图边界 = 竖缝），块的两端天然落在缝上。

    贴图按**块宽档**生成（3/4/…/21 米）：每张图正好铺满一个块宽（UV 0→1），所以贴图里
    没有周期性的通高竖缝（那会读成一格一格的预制板），只在块的两端各有一条缝。

画风（`code_artifact.html` 的手绘语言）：
    平涂色块（每石一色，取自 `pbr_stone.js` 调色板）+ 深色描边 + 手绘抖动 + 圆角/咬缺 +
    稀疏风化裂纹；不生成法线/粗糙度（材质端 `MASONRY_FLAT` 只接 albedo + 轻 AO）。

产物（`out/`，gitignored）：
    limestone_w<W>_albedo.png / _ao.png    主墙（暖米白，5 层）
    bluestone_w<W>_albedo.png / _ao.png    腰线（蓝灰，9 层）
跑法：``python tools/blender_buildings/masonry_bake/hand_stone.py``
"""

from __future__ import annotations

import math
import os
import random

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "out")

#: 块宽档（米）：块在这几个宽度里取最近的一档贴图，UV 正好铺满块宽
WIDTH_CLASSES = (3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 14, 16, 18, 21)

#: 材质参数（母题照 pbr_stone.js 的 DEFAULT_MATS：调色板 / 层数；尺寸走本文件）
MATS = {
    "limestone": dict(
        prefix="limestone", seed=1024, rows=5,
        palette=["#dfd3be", "#d2c3aa", "#c7b59a", "#e6dcc8", "#d7c8b0", "#ccbc9f"],
        crevice="#241d16",
    ),
    "bluestone": dict(
        prefix="bluestone", seed=2048, rows=9,
        palette=["#677282", "#555e6d", "#798494", "#5d6776", "#6e7989", "#4f5866"],
        crevice="#14171e",
    ),
}

#: 像素密度（px/m）：卡面 1:1 约 150 px/m，300 足够；宽度档最大 21 m → 6300 px
PX_PER_M = 300.0
#: 贴图纵向一张铺多少米（5 层 × 49 cm / 9 层 × 27 cm，同样例）
TILE_V_M = 2.45
#: 石缝宽（px）；贴图左右边界各留一半，平铺后合成一条整缝
JOINT = 3


def _hex(c: str) -> tuple[int, int, int]:
    n = int(c.lstrip("#"), 16)
    return (n >> 16) & 255, (n >> 8) & 255, n & 255


def _shade(c: tuple[int, int, int], k: float) -> tuple[int, int, int]:
    return tuple(max(0, min(255, int(v * k))) for v in c)


def _rng(seed: int, salt: str) -> random.Random:
    import hashlib
    h = hashlib.sha1(("%d:%s" % (seed, salt)).encode("utf-8")).hexdigest()
    return random.Random(int(h[:12], 16))


def _course_widths(rng: random.Random, inner_px: int) -> list[int]:
    """一层里的石块宽度序列：0.34~0.83 米，最后一并；石块数与块宽成正比。"""
    lo = int(0.34 * PX_PER_M)
    hi = int(0.83 * PX_PER_M)
    widths: list[int] = []
    left = inner_px
    while left > 0:
        w = rng.randint(lo, hi)
        if left - w < lo:
            w = left
        widths.append(w)
        left -= w
    return widths


def _wobbly_rect(rng: random.Random, x0: int, y0: int, x1: int, y1: int,
                 r: int, amp: float) -> list[tuple[float, float]]:
    """圆角矩形 + 手绘抖动：按一条闭合环路取样（边 → 角弧 → 边 …）。"""
    pts: list[tuple[float, float]] = []
    steps = 6
    corner_steps = 3

    def edge(ax, ay, bx, by, nx, ny):
        for i in range(steps):
            t = i / float(steps)
            px = ax + (bx - ax) * t
            py = ay + (by - ay) * t
            j = math.sin((t * 6.0 + rng.random() * 6.28) * 1.7) * amp
            j += rng.uniform(-amp * 0.6, amp * 0.6)
            pts.append((px + nx * j, py + ny * j))

    def arc(cx, cy, a0):
        rr = r * (0.85 + rng.random() * 0.3)
        for k in range(corner_steps):
            a = a0 + (k + 0.5) * (math.pi / 2.0) / corner_steps
            pts.append((cx + math.cos(a) * rr, cy + math.sin(a) * rr))

    edge(x0 + r, y0, x1 - r, y0, 0, -1)
    arc(x1 - r, y0 + r, -math.pi / 2.0)
    edge(x1, y0 + r, x1, y1 - r, 1, 0)
    arc(x1 - r, y1 - r, 0.0)
    edge(x1 - r, y1, x0 + r, y1, 0, 1)
    arc(x0 + r, y1 - r, math.pi / 2.0)
    edge(x0, y1 - r, x0, y0 + r, -1, 0)
    arc(x0 + r, y0 + r, math.pi)
    return pts


def _crack(draw: ImageDraw.ImageDraw, rng: random.Random, box, color):
    x0, y0, x1, y1 = box
    side = rng.randint(0, 3)
    if side == 0:
        x, y = rng.uniform(x0 + 8, x1 - 8), y0 + 2
    elif side == 1:
        x, y = x1 - 2, rng.uniform(y0 + 8, y1 - 8)
    elif side == 2:
        x, y = rng.uniform(x0 + 8, x1 - 8), y1 - 2
    else:
        x, y = x0 + 2, rng.uniform(y0 + 8, y1 - 8)
    pts = [(x, y)]
    ang = math.atan2((y0 + y1) / 2.0 - y, (x0 + x1) / 2.0 - x)
    for _ in range(rng.randint(3, 6)):
        ang += rng.uniform(-0.7, 0.7)
        ln = rng.uniform(8, 26)
        x += math.cos(ang) * ln
        y += math.sin(ang) * ln
        pts.append((x, y))
    draw.line(pts, fill=color, width=2, joint="curve")


def build(key: str, width_m: int) -> str:
    cfg = MATS[key]
    W = int(round(width_m * PX_PER_M))
    H = int(round(TILE_V_M * PX_PER_M))
    rng = _rng(cfg["seed"], "%s:%d" % (key, width_m))
    base = Image.new("RGB", (W, H), _hex(cfg["crevice"]))
    draw = ImageDraw.Draw(base)
    palette = [_hex(c) for c in cfg["palette"]]
    crev = _hex(cfg["crevice"])

    # 1) 楼层高度：±10% 抖动，归一化到画布
    raw = [1.0 + rng.uniform(-0.10, 0.10) for _ in range(cfg["rows"])]
    total = sum(raw)
    heights = [int(round((H - JOINT) * r / total)) for r in raw]
    heights[-1] += (H - JOINT) - sum(heights)

    # 2) 逐层排石：左右两端强制石缝（贴图边界），内部错缝
    y = JOINT // 2
    prev_cum: list[int] = []
    for row, h in enumerate(heights):
        inner_w = W - JOINT
        widths = _course_widths(rng, inner_w)
        shift = int(inner_w * rng.uniform(0.18, 0.42)) if prev_cum else 0
        cum = [0]
        for w in widths:
            cum.append(cum[-1] + w)
        starts = [c - shift for c in cum[:-1]]
        ends = [c - shift for c in cum[1:]]
        stones: list[tuple[int, int]] = []
        for s, e in zip(starts, ends):
            for k in range(-1, 2):
                a, b = s + k * cum[-1], e + k * cum[-1]
                if b > 0 and a < inner_w:
                    stones.append((max(0, a), min(inner_w, b)))
        stones.sort()
        prev_cum = cum[:-1]

        for (sx, ex) in stones:
            if ex - sx < 40:
                continue
            box = (sx + JOINT // 2, y, ex + JOINT // 2, y + h)
            r = rng.randint(12, 28)
            poly = _wobbly_rect(rng, box[0], box[1], box[2], box[3], r, rng.uniform(1.2, 2.8))
            col = _shade(palette[rng.randrange(len(palette))], rng.uniform(0.96, 1.03))
            draw.polygon(poly, fill=col)
            draw.line(poly, fill=_shade(col, 0.80), width=3, joint="curve")
            draw.line([(box[0] + r, box[1] + 2), (box[2] - r, box[1] + 2)],
                      fill=_shade(col, 1.06), width=2)
            draw.line(poly + poly[:1], fill=crev, width=2, joint="curve")
            if rng.random() < 0.30:
                cx = rng.choice([box[0] + rng.randint(0, 12), box[2] - rng.randint(0, 12)])
                cy = rng.choice([box[1] + rng.randint(0, 10), box[3] - rng.randint(0, 10)])
                rr = rng.randint(6, 14)
                draw.ellipse((cx - rr, cy - rr, cx + rr, cy + rr), fill=crev)
            if rng.random() < 0.22:
                _crack(draw, rng, box, _shade(crev, 1.4))
            for _ in range(rng.randint(0, 5)):
                px = rng.randint(box[0] + 8, box[2] - 8)
                py = rng.randint(box[1] + 8, box[3] - 8)
                draw.point((px, py), fill=_shade(col, 0.90))
        y += h

    name = "%s_w%d" % (cfg["prefix"], width_m)
    base.save(os.path.join(OUT, name + "_albedo.png"))

    # 3) AO：贴图深缝附近一圈轻轻的暗（材质端按 0.30 混进基色），numpy 一次算完
    arr = np.asarray(base, dtype=np.int16).sum(axis=2)
    jam = (arr < 150).astype(np.uint8) * 255
    soft = Image.fromarray(jam, "L").filter(ImageFilter.GaussianBlur(radius=5))
    ao = (150 + np.asarray(soft, dtype=np.float32) * 0.41).clip(0, 255).astype(np.uint8)
    Image.fromarray(ao, "L").save(os.path.join(OUT, name + "_ao.png"))
    return name


def main() -> None:
    os.makedirs(OUT, exist_ok=True)
    for key in ("limestone", "bluestone"):
        for w in WIDTH_CLASSES:
            print("[hand_stone]", build(key, w))


if __name__ == "__main__":
    main()
