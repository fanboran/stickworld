# -*- coding: utf-8 -*-
"""hand_stone.py —— 手绘平涂石材贴图生成器（乱石琢石族，创始人 2026-12-01 裁决的画风）。

为什么要新写一份（不走 `pbr_stone.js`）：
    样例贴图（`pbr.html`）的乱石布局是环绕错缝的——石块可以跨过贴图 u=0/1，贴图边界落在
    石块中间；街景里卡片/开间的两端对齐到贴图边界时石块就被从中间切开（创始人指出的「截断
    不在缝隙上」）。`pbr_stone.js` 是样例的逐字抽取、规矩不许改，所以另立本文件：每一层的
    左右两端强制是石缝（贴图边界 = 竖缝），块的两端天然落在缝上。

    贴图按**块宽档**生成（3/4/…/21 米）：每张图正好铺满一个块宽（UV 0→1），所以贴图里
    没有周期性的通高竖缝（那会读成一格一格的预制板），只在块的两端各有一条缝。

画风（`code_artifact.html` 的手绘语言，量化口径见《写实PBR规范》§5.1「乱石手绘平涂口径」）：
    平涂色块（每石一色，取自 `pbr_stone.js` 调色板）+ 深色描边 + 手绘抖动 + 圆角/咬缺 +
    稀疏风化裂纹；逐块「凸出 / 平 / 凹进」三档（各 20% / 60% / 20%）用平涂的亮唇 / 暗带
    表达厚度，不生成法线/粗糙度（材质端 `MASONRY_FLAT` 只接 albedo + 轻 AO）。

层高为什么统一：贴图纵向 5 层正好铺 2.45 米（每层 49 cm）。层高统一 + 层缝落在
`k·H/rows` 上，块生成器才能把墙顶 / 墙底 / 腰线底沿拟合到**整数层**（`course_fit.py`）——
层高带 ±10% 抖动时横向层缝自身就不是等距的，墙带顶对到哪一条缝都不稳定。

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
JOINT = 4

#: 逐块深度档（凸出 / 凹进的比例；其余为平）。凸石亮唇、凹石顶上压暗带——
#: 手绘平涂里表达「两成凸、两成凹」靠这两条平涂亮/暗带，不靠法线。
DEPTH_OUT = 0.20
DEPTH_IN = 0.20
#: 逐石基色明度抖动（σ 内的均匀档；再乘调色板本身的明度差）
TONE_JITTER = (0.97, 1.03)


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
    """一层里的石块宽度序列：0.34~0.83 米，收尾并把不足下限的余量并给前一石。

    余量不能留成碎条再跳过——那会在层中段出现一条宽裂隙（13 cm 的「空缝」）。
    """
    lo = int(0.34 * PX_PER_M)
    hi = int(0.83 * PX_PER_M)
    widths: list[int] = []
    left = inner_px
    while left > hi:
        w = rng.randint(lo, hi)
        widths.append(w)
        left -= w
    if left > 0:
        if widths and left < lo:
            widths[-1] += left
        else:
            widths.append(left)
    return widths or [inner_px]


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


def _relief(draw: ImageDraw.ImageDraw, box, col, depth: str):
    """逐石平涂厚度：凸石顶部亮唇 + 底部暗带；凹石顶部暗带（上沿投影）+ 底部微亮。"""
    x0, y0, x1, y1 = box
    r = min(18, max(6, (x1 - x0) // 6))
    if depth == "out":
        draw.line([(x0 + r, y0 + 3), (x1 - r, y0 + 3)],
                  fill=_shade(col, 1.16), width=3)
        draw.line([(x0 + r, y1 - 4), (x1 - r, y1 - 4)],
                  fill=_shade(col, 0.82), width=4)
    elif depth == "in":
        draw.line([(x0 + r, y0 + 4), (x1 - r, y0 + 4)],
                  fill=_shade(col, 0.74), width=5)
        draw.line([(x0 + r, y1 - 3), (x1 - r, y1 - 3)],
                  fill=_shade(col, 1.02), width=2)
    else:
        draw.line([(x0 + r, y0 + 2), (x1 - r, y0 + 2)],
                  fill=_shade(col, 1.08), width=2)
        draw.line([(x0 + r, y1 - 3), (x1 - r, y1 - 3)],
                  fill=_shade(col, 0.90), width=3)


def build(key: str, width_m: int) -> str:
    cfg = MATS[key]
    W = int(round(width_m * PX_PER_M))
    H = int(round(TILE_V_M * PX_PER_M))
    rows = int(cfg["rows"])
    rng = _rng(cfg["seed"], "%s:%d" % (key, width_m))
    base = Image.new("RGB", (W, H), _hex(cfg["crevice"]))
    draw = ImageDraw.Draw(base)
    palette = [_hex(c) for c in cfg["palette"]]
    crev = _hex(cfg["crevice"])

    # 1) 层高统一：层缝落在 k·H/rows（贴图 V=0 / 1 也在缝上，纵向可平铺）；
    #    每层石块在缝内再各收 JOINT/2，缝宽正好 JOINT 像素
    y_edges = [int(round(H * r / float(rows))) for r in range(rows + 1)]
    inner_w = W - JOINT

    # 2) 逐层排石：左右两端强制石缝（贴图边界），内部错缝
    prev_cum: list[int] = []
    for i, _ in enumerate(range(rows)):
        y = y_edges[i] + JOINT // 2
        h = y_edges[i + 1] - y_edges[i] - JOINT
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
            box = (sx + JOINT // 2, y, ex + JOINT // 2, y + h)
            if box[2] - box[0] < 8 or box[3] - box[1] < 8:
                continue
            r = rng.randint(12, 28)
            poly = _wobbly_rect(rng, box[0], box[1], box[2], box[3], r,
                                rng.uniform(1.2, 2.8))
            tone = rng.uniform(*TONE_JITTER)
            roll = rng.random()
            if roll < DEPTH_OUT:
                depth, tone = "out", tone * 1.05
            elif roll < DEPTH_OUT + DEPTH_IN:
                depth, tone = "in", tone * 0.90
            else:
                depth = "flat"
            col = _shade(palette[rng.randrange(len(palette))], tone)
            draw.polygon(poly, fill=col)
            _relief(draw, box, col, depth)
            # 凿痕：短而直的暗划痕（手绘平涂的「石材面」，1x 下读成细纹理）
            for _ in range(rng.randint(0, 3)):
                x1 = rng.randint(box[0] + 8, max(box[0] + 9, box[2] - 22))
                yy = rng.randint(box[1] + 8, max(box[1] + 9, box[3] - 10))
                draw.line([(x1, yy), (x1 + rng.randint(6, 18), yy + rng.randint(-2, 2))],
                          fill=_shade(col, 0.88), width=1)
            draw.line(poly, fill=_shade(col, 0.72), width=3, joint="curve")
            draw.line(poly + poly[:1], fill=crev, width=2, joint="curve")
            if rng.random() < 0.28:
                cx = rng.choice([box[0] + rng.randint(0, 12), box[2] - rng.randint(0, 12)])
                cy = rng.choice([box[1] + rng.randint(0, 10), box[3] - rng.randint(0, 10)])
                rr = rng.randint(6, 14)
                draw.ellipse((cx - rr, cy - rr, cx + rr, cy + rr), fill=crev)
            if rng.random() < 0.22:
                _crack(draw, rng, box, _shade(crev, 1.4))
            for _ in range(rng.randint(0, 6)):
                px = rng.randint(box[0] + 8, max(box[0] + 9, box[2] - 8))
                py = rng.randint(box[1] + 8, max(box[1] + 9, box[3] - 8))
                draw.point((px, py), fill=_shade(col, 0.90))

    name = "%s_w%d" % (cfg["prefix"], width_m)
    base.save(os.path.join(OUT, name + "_albedo.png"))

    # 3) AO：缝底压暗、石面保持 1.0（材质端按 MASONRY_FLAT_AO_MIX 混进基色）。
    #    注意方向：`jam` 里 255 = 深缝，AO 要「缝暗面亮」，所以是 255 − soft，
    #    反过来写会把缝提亮、把石面压灰——正是「整墙发平」的来源。
    arr = np.asarray(base, dtype=np.int16).sum(axis=2)
    jam = (arr < 170).astype(np.uint8) * 255
    soft = Image.fromarray(jam, "L").filter(ImageFilter.GaussianBlur(radius=4))
    ao = (255.0 - np.asarray(soft, dtype=np.float32) * 0.61).clip(0, 255).astype(np.uint8)
    Image.fromarray(ao, "L").save(os.path.join(OUT, name + "_ao.png"))
    return name


def main() -> None:
    os.makedirs(OUT, exist_ok=True)
    for key in ("limestone", "bluestone"):
        for w in WIDTH_CLASSES:
            print("[hand_stone]", build(key, w))


if __name__ == "__main__":
    main()
