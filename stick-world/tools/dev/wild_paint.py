#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""wild_paint.py —— 野外分层 matte 的程序化笔触绘制工装。

目标视觉见 docs/设计/参考/野外与街景/01_森林_雨.png：暖调秋林、白桦树干、
锈金花坡、雾化远景、雨丝与光斑。参考图只取构图/色板，不切片、不描摹、不当贴图。

产物（res://modules/hd2d/assets/tex/proto_hd2d/wild/）：
    wild_tree_line.png   3072x1536  树线（back_row_1）：白桦/大褐干/树冠/下层灌草
    wild_far_forest.png  3072x1024  远林（back_row_2）：更小更淡的桦林 + 雾
    wild_ridge.png       3072x640   山脊/远树线（horizon）：低对比剪影
    wild_bank.png        3072x1024  花坡（transition）：锈金草花坡 + 两盏灯
    grass_wild_alb.png    512x512   秋草地皮（无缝平铺，战场/资源图草面）
    grass_tuft.png         96x96    墙脚/路缘草丛（透明底，billboard 点缀）
    outskirts_silhouette.png 2048x384 城外远郊剪影（白色+alpha，引擎按昼夜 tint）
    wall_stone.png        512x512   城墙砌石（无缝错缝块料，三平面投射）

画法：PIL 多边形/椭圆分遍绘制，每遍一张 RGB + L 蒙版，最后合成 RGBA；
横向按环面复制跨界笔触，纹理可无缝重复。所有随机数固定种子，产物可复现。

用法：
    python tools/dev/wild_paint.py            # 全量重画
    python tools/dev/wild_paint.py bank tree  # 只画指定层
"""
import math
import os
import random
import sys

import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFilter

# ── 画布与输出 ───────────────────────────────────────────────────────────
W = 3072
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "modules", "hd2d", "assets", "tex", "proto_hd2d", "wild")
SEED = 20261202

# ── 色板（取自参考图：整体是低对比暖褐，不是高饱和橙）─────────────────
FOG_TOP = (126, 95, 79)
FOG_MID = (185, 137, 105)
FOG_LOW = (224, 184, 146)
BARK_LIGHT = (250, 244, 230)
BARK_BASE = (235, 224, 204)
BARK_SHADOW = (166, 145, 122)
BARK_MARK = (58, 42, 33)
BARK_MARK_SOFT = (92, 66, 50)
BROWN_BASE = (104, 69, 50)
BROWN_DARK = (56, 36, 28)
BROWN_LIGHT = (145, 100, 72)
MOSS = (105, 105, 61)
LEAF_DARK = (112, 60, 39)
LEAF_MID = (163, 88, 47)
LEAF_WARM = (194, 120, 61)
LEAF_GOLD = (216, 159, 88)
LEAF_PALE = (235, 198, 137)
LEAF_OLIVE = (121, 111, 60)
GRASS_DARK = (82, 65, 39)
GRASS_OLIVE = (123, 106, 59)
GRASS_OCHRE = (165, 123, 71)
GRASS_RUST = (178, 105, 64)
SOIL = (86, 58, 43)
FLOWER_CREAM = (244, 230, 199)
FLOWER_YELLOW = (240, 207, 137)
FLOWER_WHITE = (251, 245, 229)
FLOWER_PINK = (228, 176, 148)
FLOWER_BLUE = (191, 199, 216)
LANTERN_WARM = (255, 214, 142)
LANTERN_DARK = (72, 53, 35)

MARGIN = 220  # 跨 seam 笔触复制余量（px）


# ── 基础工具 ─────────────────────────────────────────────────────────────
def hx(s):
    s = s.lstrip("#")
    return tuple(int(s[i:i + 2], 16) for i in (0, 2, 4))


def jit(c, rng, amt=10, warm=0):
    """逐通道抖动；warm>0 时偏红黄，保持秋调。"""
    r = c[0] + rng.uniform(-amt, amt) + warm
    g = c[1] + rng.uniform(-amt, amt) + warm * 0.55
    b = c[2] + rng.uniform(-amt, amt) - warm * 0.25
    return (max(0, min(255, int(r))), max(0, min(255, int(g))),
            max(0, min(255, int(b))))


def lerp(c1, c2, t):
    return (int(c1[0] + (c2[0] - c1[0]) * t),
            int(c1[1] + (c2[1] - c1[1]) * t),
            int(c1[2] + (c2[2] - c1[2]) * t))


def smoothstep(a, b, x):
    t = max(0.0, min(1.0, (x - a) / (b - a)))
    return t * t * (3.0 - 2.0 * t)


def wrap_xs(x, rx):
    """形状跨界时返回环面副本的 x 列表。"""
    xs = [x]
    if x - rx < 0:
        xs.append(x + W)
    if x + rx > W:
        xs.append(x - W)
    return xs


def periodic_noise(x, base=480.0, octaves=4, seed=0):
    """一维周期噪声（x 以 px 计；周期 = W），用于山坡/树顶轮廓。"""
    rng = random.Random(seed)
    v = 0.0
    amp = 1.0
    total = 0.0
    for o in range(octaves):
        k = 2 ** o
        freq = k * 2.0 * math.pi / W
        ph = rng.uniform(0, math.tau)
        v += math.sin(x * freq + ph) * amp
        v += math.cos(x * freq * 1.7 + ph * 1.3) * amp * 0.35
        total += amp
        amp *= 0.52
    return v / max(total, 1e-6)


def vertical_alpha(im, lo, hi, power=1.0):
    """按 y 乘一条 alpha 渐隐（lo..hi 为 y px；上边界之外透明）。"""
    a = np.asarray(im.getchannel("A"), np.float32) / 255.0
    h = a.shape[0]
    ys = np.arange(h, dtype=np.float32)[:, None]
    k = np.clip((ys - lo) / max(hi - lo, 1.0), 0.0, 1.0) ** power
    a *= k
    out = im.copy()
    out.putalpha(Image.fromarray((a * 255).astype(np.uint8), "L"))
    return out


# ── 分遍绘制 ─────────────────────────────────────────────────────────────
class Pass:
    """一遍绘制：RGB 画面 + L 覆盖蒙版。同遍内颜色互相覆盖（不叠色），
    合成时按蒙版一次性 alpha 混合到基层——比逐笔 alpha 合成快一个量级。"""

    def __init__(self, w, h):
        self.w = w
        self.h = h
        self.rgb = Image.new("RGB", (w, h), (0, 0, 0))
        self.mask = Image.new("L", (w, h), 0)
        self.d = ImageDraw.Draw(self.rgb)
        self.m = ImageDraw.Draw(self.mask)

    def poly(self, pts, color, alpha=255, into_mask=True):
        self.d.polygon(pts, fill=color)
        if into_mask:
            self.m.polygon(pts, fill=alpha)

    def ellipse(self, cx, cy, rx, ry, color, alpha=255, into_mask=True):
        box = [cx - rx, cy - ry, cx + rx, cy + ry]
        self.d.ellipse(box, fill=color)
        if into_mask:
            self.m.ellipse(box, fill=alpha)

    def dab(self, cx, cy, rx, ry, ang, color, alpha=255, into_mask=True):
        """旋转椭圆笔触（8 边形近似）。"""
        ca, sa = math.cos(ang), math.sin(ang)
        pts = []
        for i in range(10):
            t = i / 10.0 * math.tau
            px, py = math.cos(t) * rx, math.sin(t) * ry
            pts.append((cx + px * ca - py * sa, cy + px * sa + py * ca))
        self.poly(pts, color, alpha, into_mask)

    def line(self, pts, color, width, alpha=255, into_mask=True):
        self.d.line(pts, fill=color, width=width, joint="curve")
        if into_mask:
            self.m.line(pts, fill=alpha, width=width, joint="curve")

    def composite(self, base, opacity=1.0, blur=0.0):
        mask = self.mask
        if blur > 0:
            mask = mask.filter(ImageFilter.GaussianBlur(blur))
        if opacity < 1.0:
            mask = mask.point(lambda v: int(v * opacity))
        layer = self.rgb.convert("RGBA")
        layer.putalpha(mask)
        return Image.alpha_composite(base, layer)

    def composite_grad(self, base, opacity=1.0, blur=0.0, y_full=1200, y_zero=400):
        """按竖向渐变合成：y >= y_full 全保留，y <= y_zero 全透明。
        树干顶部用它在雾/树冠里收掉，避免出现“平头木桩”。"""
        mask = self.mask
        if blur > 0:
            mask = mask.filter(ImageFilter.GaussianBlur(blur))
        arr = np.asarray(mask, np.float32) / 255.0
        ys = np.arange(arr.shape[0], dtype=np.float32)[:, None]
        arr *= np.clip((ys - y_zero) / max(y_full - y_zero, 1.0), 0.0, 1.0)
        m = Image.fromarray((arr * 255.0 * opacity).astype(np.uint8), "L")
        layer = self.rgb.convert("RGBA")
        layer.putalpha(m)
        return Image.alpha_composite(base, layer)


def new_rgba(w, h):
    return Image.new("RGBA", (w, h), (0, 0, 0, 0))


def soft_overlay(base, draw_fn, blur=0.0, opacity=1.0):
    """半透明软层：draw_fn(Pass) 画在透明层上，高斯模糊后叠加。"""
    p = Pass(base.width, base.height)
    draw_fn(p)
    return p.composite(base, opacity, blur)


# ── 树干 ─────────────────────────────────────────────────────────────────
def trunk_points(x0, y_base, y_top, w_base, w_top, lean, curve, n=14):
    """返回 Loft 中心线：[(x, y, width)]，从底到顶。"""
    pts = []
    for i in range(n + 1):
        t = i / n
        y = y_base + (y_top - y_base) * t
        x = x0 + lean * t * (y_base - y_top) \
            + math.sin(t * math.pi) * curve
        w = w_base + (w_top - w_base) * t
        pts.append((x, y, w))
    return pts


def ribbon(pts, color, off=0.0, width_k=1.0):
    """沿中心线生成左右边多边形；off∈[-1,1] 偏向一侧，width_k 控制条带宽度。"""
    left, right = [], []
    for i, (x, y, w) in enumerate(pts):
        x2, y2 = pts[min(i + 1, len(pts) - 1)][0], pts[min(i + 1, len(pts) - 1)][1]
        x1, y1 = pts[max(i - 1, 0)][0], pts[max(i - 1, 0)][1]
        dx, dy = x2 - x1, y2 - y1
        ln = math.hypot(dx, dy) or 1.0
        nx, ny = -dy / ln, dx / ln
        hw = w * 0.5 * width_k
        cx = x + nx * w * 0.5 * off
        cy = y + ny * w * 0.5 * off
        left.append((cx + nx * hw, cy + ny * hw))
        right.append((cx - nx * hw, cy - ny * hw))
    return left + right[::-1]


def draw_trunk(p, rng, x, y_base, y_top, w_base, w_top, lean, curve,
               birch=True, bark=BARK_BASE, mark_amt=1.0, detail=True):
    pts = trunk_points(x, y_base, y_top, w_base, w_top, lean, curve)
    # 根部外扩：树不是插进地里的木桩，底缘要有根盘
    bx, by, bw = pts[0]
    flare = [(bx - bw * 0.86, by), (bx - bw * 0.52, by - 26),
             (bx - bw * 0.18, by - 44), (bx + bw * 0.18, by - 44),
             (bx + bw * 0.52, by - 26), (bx + bw * 0.86, by)]
    p.poly(flare, jit(bark, rng, 8))
    for _ in range(rng.randint(2, 4)):
        side = rng.choice([-1, 1])
        p.poly([(bx + side * bw * rng.uniform(0.1, 0.4), by - 30),
                (bx + side * bw * rng.uniform(0.55, 0.95), by),
                (bx + side * bw * rng.uniform(0.25, 0.55), by - 8)],
               jit(BARK_SHADOW, rng, 8), into_mask=False)
    # 基色
    p.poly(ribbon(pts, bark), jit(bark, rng, 6))
    # 暗侧 / 亮侧（光从左上）
    p.poly(ribbon(pts, BARK_SHADOW, off=-0.58, width_k=0.40),
           jit(BARK_SHADOW, rng, 8), into_mask=False)
    p.poly(ribbon(pts, BARK_LIGHT, off=0.48, width_k=0.24),
           jit(BARK_LIGHT, rng, 5), into_mask=False)
    if birch:
        # 树皮横纹：成簇分布，不是等距条形码
        n_clusters = int((y_base - y_top) / 85.0 * mark_amt)
        for _ in range(n_clusters):
            t = rng.random() ** 0.72
            i = int(t * (len(pts) - 1))
            cx, cy, cw = pts[i]
            cy += rng.uniform(-22, 22)
            for _ in range(rng.randint(1, 4)):
                mx = cx + rng.uniform(-0.38, 0.38) * cw
                ln = rng.uniform(0.10, 0.34) * cw
                th = rng.uniform(1.4, 4.6)
                ang = rng.uniform(-0.18, 0.18)
                col = jit(BARK_MARK if rng.random() < 0.65 else BARK_MARK_SOFT,
                          rng, 10)
                p.line([(mx - ln, cy + rng.uniform(-2, 2)),
                        (mx + ln, cy + ang * ln)], col, max(1, int(th)),
                       into_mask=False)
        # 大块深色斑 + 节疤
        for _ in range(int((y_base - y_top) / 130.0 * mark_amt)):
            t = rng.random() ** 0.8
            i = int(t * (len(pts) - 1))
            cx, cy, cw = pts[i]
            p.dab(cx + rng.uniform(-0.32, 0.32) * cw, cy,
                  rng.uniform(5, 15), rng.uniform(8, 26),
                  rng.uniform(-0.25, 0.25), jit(BARK_MARK, rng, 10),
                  into_mask=False)
        # 剥皮亮斑
        for _ in range(int((y_base - y_top) / 65.0 * mark_amt)):
            t = rng.random() ** 0.8
            i = int(t * (len(pts) - 1))
            cx, cy, cw = pts[i]
            p.dab(cx + rng.uniform(-0.3, 0.3) * cw, cy, rng.uniform(2.5, 8),
                  rng.uniform(9, 24), rng.uniform(-0.22, 0.22),
                  jit(BARK_LIGHT, rng, 6), into_mask=False)
    else:
        # 褐干：纵向长纹理 + 苔斑 + 裂口
        for _ in range(int((y_base - y_top) / 5.5)):
            t = rng.random()
            i = int(t * (len(pts) - 1))
            cx, cy, cw = pts[i]
            mx = cx + rng.uniform(-0.44, 0.44) * cw
            ln = rng.uniform(14, 100)
            col = jit(rng.choice([BROWN_DARK, BROWN_LIGHT, BROWN_BASE]), rng, 10)
            p.line([(mx, cy - ln * 0.5),
                    (mx + rng.uniform(-5, 5), cy + ln * 0.5)],
                   col, rng.randint(1, 3), into_mask=False)
        for _ in range(int((y_base - y_top) / 45.0)):
            t = rng.random()
            i = int(t * (len(pts) - 1))
            cx, cy, cw = pts[i]
            p.dab(cx + rng.uniform(-0.38, 0.38) * cw, cy, rng.uniform(6, 22),
                  rng.uniform(12, 40), rng.uniform(-0.4, 0.4),
                  jit(MOSS, rng, 14), into_mask=False)
        for _ in range(int((y_base - y_top) / 90.0)):
            t = rng.random()
            i = int(t * (len(pts) - 1))
            cx, cy, cw = pts[i]
            mx = cx + rng.uniform(-0.35, 0.35) * cw
            ln = rng.uniform(30, 110)
            p.line([(mx, cy - ln * 0.5), (mx + rng.uniform(-6, 6), cy + ln * 0.5)],
                   jit((38, 25, 20), rng, 8), rng.randint(2, 5), into_mask=False)
    if detail:
        # 根部苔草/阴影
        for _ in range(10):
            p.dab(x + rng.uniform(-0.75, 0.75) * w_base, y_base - rng.uniform(0, 26),
                  rng.uniform(8, 20), rng.uniform(3, 9), 0,
                  jit(GRASS_DARK, rng, 8), into_mask=False)


def draw_branch(p, rng, x, y, x2, y2, w0, w1, color):
    n = 8
    pts = []
    for i in range(n + 1):
        t = i / n
        cx = x + (x2 - x) * t + math.sin(t * math.pi) * rng.uniform(-12, 12)
        cy = y + (y2 - y) * t
        pts.append((cx, cy, w0 + (w1 - w0) * t))
    p.poly(ribbon(pts, color), jit(color, rng, 8), into_mask=True)


# ── 叶片 / 草 / 花 ───────────────────────────────────────────────────────
def leaf_dab(p, rng, x, y, size, color):
    rx = size * rng.uniform(0.55, 1.25)
    ry = size * rng.uniform(0.34, 0.75)
    ang = rng.uniform(0, math.pi)
    p.dab(x, y, rx, ry, ang, jit(color, rng, 12, warm=rng.uniform(-3, 5)))


def grass_blade(p, rng, x, y, h, color, w=1.6, bend=0.0):
    """一根草叶：底部宽、尖端细，带弯。"""
    lean = rng.uniform(-0.45, 0.45) + bend
    tipx = x + lean * h
    tipy = y - h
    midx = x + lean * h * 0.35 + rng.uniform(-1.5, 1.5)
    midy = y - h * 0.55
    w0 = w * rng.uniform(0.7, 1.35)
    pts = [(x - w0, y), (midx - w0 * 0.55, midy), (tipx, tipy),
           (midx + w0 * 0.55, midy), (x + w0, y)]
    p.poly(pts, jit(color, rng, 10))


def flower(p, rng, x, y, size, color):
    """小花：五瓣或圆点 + 花心。"""
    if size < 2.4 or rng.random() < 0.3:
        p.ellipse(x, y, size * 0.5, size * 0.5, jit(color, rng, 6))
        return
    n = 5 if rng.random() < 0.7 else 4
    for i in range(n):
        a = i / n * math.tau + rng.uniform(-0.15, 0.15)
        px = x + math.cos(a) * size * 0.42
        py = y + math.sin(a) * size * 0.42
        p.ellipse(px, py, size * 0.34, size * 0.30, jit(color, rng, 6))
    p.ellipse(x, y, size * 0.18, size * 0.18, jit(FLOWER_YELLOW, rng, 8))


def fern(p, rng, x, y, h, color):
    """蕨叶：一根弯主轴 + 两侧小叶。"""
    lean = rng.uniform(-0.5, 0.5)
    for i in range(10):
        t = i / 10.0
        cx = x + lean * h * t
        cy = y - h * t
        ln = h * 0.22 * (1.0 - t * 0.75)
        p.line([(cx - ln, cy + rng.uniform(-2, 2)), (cx, cy)],
               jit(color, rng, 10), 2, into_mask=True)
        p.line([(cx, cy), (cx + ln, cy + rng.uniform(-2, 2))],
               jit(color, rng, 10), 2, into_mask=True)


# ── 各层 ─────────────────────────────────────────────────────────────────
def paint_ridge():
    """山脊/远树线：只在可见带下部留一条低对比剪影，上半段融进雾。"""
    rng = random.Random(SEED + 1)
    H = 640
    base = new_rgba(W, H)
    # 远山：一条起伏很缓的暗带
    p = Pass(W, H)
    pts = []
    for x in range(0, W + 8, 8):
        y = 468 + periodic_noise(x, seed=SEED + 10) * 46.0
        pts.append((x, y))
    p.poly(pts + [(W, H), (0, H)], (138, 106, 88), alpha=255)
    base = p.composite(base, opacity=0.62, blur=3.0)
    # 远树线：一排小树冠，越高越淡
    p = Pass(W, H)
    for _ in range(900):
        x = rng.randrange(0, W)
        base_y = 470 + periodic_noise(x, seed=SEED + 10) * 46.0
        h = rng.uniform(26, 95)
        wdt = rng.uniform(3.0, 7.5)
        yy = base_y + rng.uniform(-4, 22)
        col = rng.choice([(122, 91, 74), (132, 99, 80), (112, 83, 68)])
        p.poly([(x - wdt, yy), (x - wdt * 0.55, yy - h * 0.52),
                (x + rng.uniform(-2, 2), yy - h), (x + wdt * 0.55, yy - h * 0.52),
                (x + wdt, yy)], jit(col, rng, 8), alpha=255)
    base = p.composite(base, opacity=0.72, blur=2.0)
    # 底部压实树线（贴地平线）
    p = Pass(W, H)
    pts = []
    for x in range(0, W + 6, 6):
        y = 548 + periodic_noise(x, seed=SEED + 31) * 30.0
        pts.append((x, y))
    p.poly(pts + [(W, H), (0, H)], (104, 77, 62), alpha=255)
    for _ in range(800):
        x = rng.randrange(0, W)
        y = 540 + periodic_noise(x, seed=SEED + 31) * 30.0 + rng.uniform(-12, 40)
        h = rng.uniform(18, 72)
        wdt = rng.uniform(3, 8)
        p.poly([(x - wdt, y), (x + rng.uniform(-2, 2), y - h), (x + wdt, y)],
               jit((100, 74, 60), rng, 9), alpha=255)
    base = p.composite(base, opacity=0.9, blur=2.4)
    # 顶部渐隐：只有贴地平线的下半段保留，上半段交给雾
    base = vertical_alpha(base, 250, 560, power=1.35)
    # 贴地雾带
    soft = Pass(W, H)
    for _ in range(46):
        x = rng.randrange(0, W)
        y = rng.uniform(500, 630)
        soft.ellipse(x, y, rng.uniform(90, 300), rng.uniform(12, 42),
                     jit((226, 192, 158), rng, 8), alpha=64, into_mask=False)
    base = soft.composite(base, opacity=0.5, blur=16)
    return base


def paint_far_forest():
    """远林：比树线更小、更淡、更软；树冠落在可见带上部（贴地平线上 540px 内）。"""
    rng = random.Random(SEED + 2)
    H = 1024
    base = new_rgba(W, H)
    # 贴地暖雾（只在下部，别把整层洗白）
    p = Pass(W, H)
    p.poly([(0, 760), (W, 730), (W, H), (0, H)], (230, 195, 160), alpha=255)
    base = p.composite(base, opacity=0.5, blur=22)
    # 远树冠：大团低对比暖褐，落在 y 480~720（可见带上部）
    p = Pass(W, H)
    for _ in range(110):
        x = rng.randrange(0, W)
        y = rng.uniform(470, 700)
        rx = rng.uniform(40, 130)
        ry = rng.uniform(22, 62)
        p.ellipse(x, y, rx, ry, jit((160, 116, 87), rng, 12, warm=3), alpha=255)
    base = p.composite(base, opacity=0.56, blur=13)
    # 冠层叶团
    p = Pass(W, H)
    for _ in range(4200):
        x = rng.randrange(0, W)
        y = rng.gauss(590, 95)
        if 430 < y < 820:
            leaf_dab(p, rng, x, y, rng.uniform(4, 12),
                     rng.choice([LEAF_DARK, LEAF_MID, LEAF_WARM, LEAF_OLIVE]))
    base = p.composite(base, opacity=0.55, blur=5)
    # 远林暗部：树线缝隙里要透出一层更深的林体，不然白桦后面是一堵亮墙
    p = Pass(W, H)
    for _ in range(150):
        x = rng.randrange(0, W)
        y = rng.gauss(700, 125)
        if 430 < y < 960:
            p.ellipse(x, y, rng.uniform(55, 200), rng.uniform(30, 90),
                      jit(rng.choice([(44, 35, 23), (58, 46, 30),
                                      (38, 32, 21)]), rng, 8), alpha=255)
    base = p.composite(base, opacity=0.72, blur=10)

    # 细桦林：小、淡、软，根部贴底
    p = Pass(W, H)
    for _ in range(40):
        x = rng.randrange(0, W)
        h = rng.uniform(380, 820)
        wb = rng.uniform(8, 24)
        wt = wb * rng.uniform(0.35, 0.7)
        draw_trunk(p, rng, x, H + 6, H - h, wb, wt,
                   rng.uniform(-0.03, 0.03), rng.uniform(-16, 16),
                   birch=True, bark=jit((214, 197, 172), rng, 8),
                   mark_amt=0.4, detail=False)
    base = p.composite(base, opacity=0.86, blur=2.0)
    # 下层暗带：贴地平线的灌木/草，让远林有“站得住”的根
    p = Pass(W, H)
    for _ in range(2600):
        x = rng.randrange(0, W)
        y = rng.uniform(880, H)
        grass_blade(p, rng, x, y, rng.uniform(10, 42),
                    rng.choice([GRASS_DARK, GRASS_OLIVE, LEAF_OLIVE]),
                    rng.uniform(1.0, 2.2))
    base = p.composite(base, opacity=0.72, blur=1.4)
    # 整体薄雾：上浓下淡，远处树顶融进天光
    haze = Pass(W, H)
    haze.poly([(0, 380), (W, 380), (W, H), (0, H)], (226, 188, 154), alpha=255)
    base = haze.composite(base, opacity=0.18, blur=0)
    base = vertical_alpha(base, 330, 640, power=1.0)
    return base


def paint_bank():
    rng = random.Random(SEED + 3)
    H = 1024

    def edge_at(x):
        """坡顶轮廓：低频大起伏 + 高频碎边，范围约 600~930。"""
        return (770.0 + periodic_noise(x, seed=SEED + 30) * 120.0
                + periodic_noise(x, seed=SEED + 37) * 45.0)

    base = new_rgba(W, H)
    # 坡体：底边实、顶边大起伏的土草体块
    p = Pass(W, H)
    top_pts = [(x, edge_at(x)) for x in range(0, W + 6, 6)]
    p.poly(top_pts + [(W, H), (0, H)], SOIL, alpha=255)
    base = p.composite(base, opacity=1.0, blur=0)
    # 底层暗草（贴土，压暗根部）
    p = Pass(W, H)
    for _ in range(9000):
        x = rng.randrange(0, W)
        e = edge_at(x)
        y = e + (H - e) * (rng.random() ** 0.7)
        depth = (y - e) / max(H - e, 1.0)
        h = rng.uniform(14, 46) * (0.55 + depth * 0.9)
        col = rng.choice([GRASS_DARK, GRASS_OLIVE, GRASS_RUST])
        grass_blade(p, rng, x, y, h, lerp(col, SOIL, 0.25),
                    rng.uniform(1.2, 2.6))
    base = p.composite(base, opacity=0.95, blur=0.5)
    # 中层草：ochre/rust 主调
    p = Pass(W, H)
    for _ in range(21000):
        x = rng.randrange(0, W)
        e = edge_at(x)
        y = e + (H - e) * (rng.random() ** 0.62)
        depth = (y - e) / max(H - e, 1.0)
        h = rng.uniform(18, 70) * (0.5 + depth * 1.0)
        col = rng.choices([GRASS_OLIVE, GRASS_OCHRE, GRASS_RUST, LEAF_WARM],
                          weights=[28, 30, 30, 12])[0]
        grass_blade(p, rng, x, y, h, col, rng.uniform(1.2, 2.8))
    base = p.composite(base, opacity=0.9, blur=0.4)
    # 亮草尖：金调
    p = Pass(W, H)
    for _ in range(10500):
        x = rng.randrange(0, W)
        e = edge_at(x)
        y = e + (H - e) * (rng.random() ** 0.55)
        h = rng.uniform(12, 48)
        col = rng.choices([GRASS_OCHRE, LEAF_GOLD, LEAF_PALE, GRASS_RUST],
                          weights=[32, 26, 10, 32])[0]
        grass_blade(p, rng, x, y, h, col, rng.uniform(1.0, 2.2))
    base = p.composite(base, opacity=0.62, blur=0.4)
    # 坡沿乱草：沿起伏顶边长出高草，把轮廓打碎
    p = Pass(W, H)
    for _ in range(3400):
        x = rng.randrange(0, W)
        e = edge_at(x)
        y = e + rng.uniform(-20, 60)
        h = rng.uniform(45, 190) * (1.0 if rng.random() < 0.32 else 0.55)
        col = rng.choices([GRASS_DARK, GRASS_OLIVE, GRASS_RUST, LEAF_OLIVE],
                          weights=[28, 24, 30, 18])[0]
        grass_blade(p, rng, x, y, h, col, rng.uniform(1.4, 3.4))
    base = p.composite(base, opacity=0.88, blur=0.5)
    # 灌木团：骑在坡顶起伏上，压住轮廓
    p = Pass(W, H)
    for i in range(9):
        cx = int((i + rng.uniform(0.2, 0.8)) * W / 9)
        cy = edge_at(cx) + rng.uniform(-6, 26)
        rx = rng.uniform(80, 190)
        for _ in range(rng.randint(30, 75)):
            leaf_dab(p, rng, cx + rng.gauss(0, rx * 0.55),
                     cy + rng.gauss(0, 30), rng.uniform(5, 15),
                     rng.choice([LEAF_OLIVE, LEAF_DARK, GRASS_DARK,
                                 LEAF_MID]))
    base = p.composite(base, opacity=0.8, blur=2.2)
    # 花：成簇分布（沿坡面，不越过坡顶）
    centers = []
    for _ in range(38):
        cx = rng.randrange(0, W)
        ce = edge_at(cx)
        centers.append((cx, ce + (H - ce) * rng.uniform(0.12, 0.9),
                        rng.uniform(16, 70), ce))
    p = Pass(W, H)
    for _ in range(3200):
        if rng.random() < 0.9:
            cx, cy, cr, ce = rng.choice(centers)
            x = int(rng.gauss(cx, cr))
            y = int(rng.gauss(cy, cr * 0.45))
        else:
            x = rng.randrange(0, W)
            e = edge_at(x)
            y = int(e + (H - e) * rng.random())
        if not (0 <= x < W and 0 <= y < H):
            continue
        if y < edge_at(x) + 6:
            continue
        col = rng.choices([FLOWER_CREAM, FLOWER_YELLOW, FLOWER_WHITE,
                           FLOWER_PINK, FLOWER_BLUE],
                          weights=[34, 30, 20, 10, 6])[0]
        flower(p, rng, x, y, rng.uniform(1.6, 4.6), col)
    base = p.composite(base, opacity=0.92, blur=0.25)
    # 高光花：更亮的白/黄小点
    p = Pass(W, H)
    for _ in range(1100):
        cx, cy, cr, ce = rng.choice(centers)
        x = int(rng.gauss(cx, cr))
        y = int(rng.gauss(cy, cr * 0.45))
        if not (0 <= x < W and 0 <= y < H):
            continue
        if y < edge_at(x) + 6:
            continue
        flower(p, rng, x, y, rng.uniform(2.0, 4.2),
               rng.choice([FLOWER_WHITE, FLOWER_CREAM, FLOWER_YELLOW]))
    base = p.composite(base, opacity=0.6, blur=0.2)
    # 蕨叶：沿坡沿成丛
    p = Pass(W, H)
    for _ in range(130):
        x = rng.randrange(0, W)
        e = edge_at(x)
        fern(p, rng, x, e + rng.uniform(10, 110), rng.uniform(30, 95),
             rng.choice([GRASS_DARK, LEAF_OLIVE, (91, 84, 51)]))
    base = p.composite(base, opacity=0.72, blur=1.0)
    # 两盏灯：坡沿上的暖光（夜里靠 shader 暖像素提亮）
    for lx_frac, ly_off in [(0.135, 0), (0.815, 4)]:
        lx = int(W * lx_frac)
        ly = H + 4 + ly_off
        base = draw_lantern(base, rng, lx, ly)
    # 沿坡顶轮廓做局部羽化：轮廓保留大起伏，只在边缘 40px 内渐隐，
    # 不用整层竖向渐变（那会把高坡也一起洗掉，读成一条平带）。
    arr = np.asarray(base.getchannel("A"), np.float32).copy()
    soft = 42.0
    for x in range(W):
        e = edge_at(x)
        ys = np.arange(H, dtype=np.float32)
        arr[:, x] *= np.clip((ys - (e - soft)) / (2.0 * soft), 0.0, 1.0)
    base.putalpha(Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "L"))
    return base


def draw_lantern(base, rng, x, y):
    """绘制一盏石座灯笼：y = 底座底沿。"""
    # 光晕
    halo = Pass(W, base.height)
    halo.ellipse(x, y - 96, 120, 120, (255, 210, 140), alpha=110, into_mask=False)
    halo.ellipse(x, y - 96, 54, 54, (255, 228, 170), alpha=170, into_mask=False)
    base = halo.composite(base, opacity=0.75, blur=26)
    # 灯座/立柱/灯头（剪影级细节，远景读形即可）
    p = Pass(W, base.height)
    stone = (96, 82, 66)
    stone_d = (66, 55, 44)
    p.poly([(x - 22, y), (x + 22, y), (x + 16, y - 20), (x - 16, y - 20)],
           stone_d)
    p.poly([(x - 12, y - 20), (x + 12, y - 20), (x + 9, y - 100),
            (x - 9, y - 100)], stone)
    p.poly([(x - 18, y - 100), (x + 18, y - 100), (x + 13, y - 112),
            (x - 13, y - 112)], stone_d)
    # 灯箱
    p.poly([(x - 17, y - 112), (x + 17, y - 112), (x + 20, y - 168),
            (x - 20, y - 168)], (58, 48, 38))
    p.poly([(x - 13, y - 118), (x + 13, y - 118), (x + 15, y - 160),
            (x - 15, y - 160)], jit(LANTERN_WARM, rng, 5))
    p.poly([(x - 23, y - 168), (x + 23, y - 168), (x, y - 196)],
           (74, 59, 43))
    p.poly([(x - 3, y - 168), (x + 3, y - 168), (x, y - 188)], stone_d)
    base = p.composite(base, opacity=0.95, blur=0.4)
    # 灯芯高光
    glow = Pass(W, base.height)
    glow.ellipse(x, y - 140, 9, 13, (255, 238, 196), alpha=220, into_mask=False)
    base = glow.composite(base, opacity=0.9, blur=4)
    return base


def paint_tree_line():
    rng = random.Random(SEED + 4)
    H = 1536
    base = new_rgba(W, H)

    # 1) 森林内景：白桦背后的暗色纵深块 + 斑驳光，避免树后是一堵亮墙
    p = Pass(W, H)
    for _ in range(72):
        x = rng.randrange(0, W)
        y = rng.uniform(1030, 1290)
        p.ellipse(x, y, rng.uniform(40, 170), rng.uniform(26, 110),
                  jit(rng.choice([(54, 44, 29), (68, 54, 35),
                                  (46, 38, 26), (78, 60, 39)]), rng, 8),
                  alpha=255)
    base = p.composite(base, opacity=0.42, blur=12)
    p = Pass(W, H)
    for _ in range(34):
        x = rng.randrange(0, W)
        y = rng.uniform(980, 1380)
        p.ellipse(x, y, rng.uniform(18, 70), rng.uniform(10, 40),
                  (236, 196, 132), alpha=90, into_mask=False)
    base = p.composite(base, opacity=0.28, blur=12)
    # 远处暗树干剪影（只压一层灰褐，不抢白桦）
    p = Pass(W, H)
    for _ in range(16):
        x = rng.randrange(0, W)
        w = rng.uniform(10, 34)
        p.poly([(x - w, H), (x - w * 0.6, 520), (x + w * 0.6, 520),
                (x + w, H)], jit((72, 55, 40), rng, 8), alpha=255)
    base = p.composite(base, opacity=0.22, blur=5)

    # 2) 下层暗灌草体块（贴地，压住树根）
    p = Pass(W, H)
    pts = []
    for x in range(0, W + 6, 6):
        y = 1330 + periodic_noise(x, seed=SEED + 41) * 50.0
        pts.append((x, y))
    p.poly(pts + [(W, H), (0, H)], (62, 50, 35), alpha=255)
    base = p.composite(base, opacity=0.58, blur=1.5)

    # 3) 后排细桦（远、淡、软）
    p = Pass(W, H)
    for _ in range(7):
        x = rng.randrange(0, W)
        h = rng.uniform(720, 1160)
        wb = rng.uniform(24, 50)
        draw_trunk(p, rng, x, H + 8, H - h, wb, wb * rng.uniform(0.3, 0.55),
                   rng.uniform(-0.025, 0.025), rng.uniform(-24, 24),
                   birch=True, bark=jit((198, 180, 156), rng, 7),
                   mark_amt=0.55, detail=False)
    base = p.composite_grad(base, opacity=0.58, blur=2.0,
                            y_full=1200, y_zero=560)

    # 4) 中排白桦（主体；高度/粗细/色相都拉开）
    mid_trees = []
    for i in range(8):
        x = int((i + rng.uniform(0.15, 0.85)) * W / 8)
        h = rng.uniform(760, 1260)
        wb = rng.uniform(50, 112)
        lean = rng.uniform(-0.022, 0.022)
        curve = rng.uniform(-34, 34)
        bark = jit(rng.choice([BARK_BASE, (226, 215, 196), (213, 202, 183),
                               (205, 193, 174)]), rng, 5)
        mid_trees.append((x, h, wb, lean, curve, bark))
    p = Pass(W, H)
    for x, h, wb, lean, curve, bark in mid_trees:
        draw_trunk(p, rng, x, H + 10, H - h, wb, wb * rng.uniform(0.28, 0.5),
                   lean, curve, birch=True, bark=bark, mark_amt=0.95)
    base = p.composite_grad(base, opacity=0.96, blur=0.6,
                            y_full=1260, y_zero=520)

    # 5) 大褐干（参考图中景那根粗树）
    p = Pass(W, H)
    draw_trunk(p, rng, int(W * 0.485), H + 20, H - 1180, 205, 96,
               -0.008, -46, birch=False, bark=BROWN_BASE, detail=True)
    base = p.composite_grad(base, opacity=0.97, blur=0.5,
                            y_full=1360, y_zero=660)

    # 6) 前景粗桦（画面两侧压框）
    p = Pass(W, H)
    for x, h, wb, bark in [
            (int(W * 0.055), 1320, 150, (232, 221, 201)),
            (int(W * 0.93), 1260, 126, (219, 208, 189))]:
        draw_trunk(p, rng, x, H + 30, H - h, wb, wb * 0.4,
                   rng.uniform(-0.02, 0.02), rng.uniform(-20, 20),
                   birch=True, bark=bark, mark_amt=1.2)
    base = p.composite_grad(base, opacity=0.98, blur=0.7,
                            y_full=1400, y_zero=760)

    # 7) 主枝：深色、带弯，伸进树冠
    p = Pass(W, H)
    for x, h, wb, lean, curve, bark in mid_trees:
        for _ in range(rng.randint(3, 5)):
            y0 = H - h * rng.uniform(0.52, 0.78)
            side = rng.choice([-1, 1])
            x2 = x + side * rng.uniform(70, 300)
            y2 = y0 - rng.uniform(70, 260)
            draw_branch(p, rng, x, y0, x2, y2, wb * 0.16, 2.0,
                        jit((82, 62, 45), rng, 8))
    base = p.composite_grad(base, opacity=0.82, blur=0.6,
                            y_full=1320, y_zero=640)

    # 8) 树冠：近冠（默认缩放可见的少量垂枝）+ 高冠（拉远时才露出的雾中冠层）
    # 默认缩放档不进近冠：树冠留在画框外，只让树干和雾占满上半屏（参考图
    # 的树冠本来就在框外）；拉远时由 high_clusters 填上方，避免“一排圆树球”。
    near_clusters = []
    high_clusters = []
    for i in range(6):
        high_clusters.append((int((i + rng.uniform(0.2, 0.8)) * W / 6),
                              rng.uniform(560, 790), rng.uniform(260, 440),
                              rng.uniform(90, 155)))
    # 高冠：更暗、更糊，拉远时填住上方，不抢近景树干
    p = Pass(W, H)
    for cx, cy, rx, ry in high_clusters:
        for _ in range(rng.randint(3, 6)):
            p.ellipse(cx + rng.gauss(0, rx * 0.25), cy + rng.gauss(0, ry * 0.2),
                      rx * rng.uniform(0.5, 0.9), ry * rng.uniform(0.45, 0.85),
                      jit(rng.choice([(88, 66, 42), (104, 76, 46),
                                      (74, 58, 36)]), rng, 8), alpha=255)
    base = p.composite(base, opacity=0.42, blur=11)
    p = Pass(W, H)
    for cx, cy, rx, ry in high_clusters:
        for _ in range(260):
            a = rng.uniform(0, math.tau)
            r = math.sqrt(rng.random())
            x = cx + math.cos(a) * rx * r * 0.92
            y = cy + math.sin(a) * ry * r * 0.78
            leaf_dab(p, rng, x, y, rng.uniform(7, 18),
                     rng.choice([LEAF_OLIVE, LEAF_DARK, LEAF_MID]))
    base = p.composite(base, opacity=0.5, blur=2.4)

    # 近冠暗底：给叶团体积
    p = Pass(W, H)
    for cx, cy, rx, ry in near_clusters:
        for _ in range(rng.randint(2, 4)):
            p.ellipse(cx + rng.gauss(0, rx * 0.25), cy + rng.gauss(0, ry * 0.2),
                      rx * rng.uniform(0.55, 0.95), ry * rng.uniform(0.5, 0.9),
                      jit(rng.choice([(74, 48, 30), (88, 56, 33),
                                      (64, 52, 30)]), rng, 8), alpha=255)
    base = p.composite(base, opacity=0.5, blur=7)

    def canopy_pass(clusters, n_per, cols, size_lo, size_hi, dx, dy, op, blur):
        p = Pass(W, H)
        for cx, cy, rx, ry in clusters:
            for _ in range(n_per):
                a = rng.uniform(0, math.tau)
                r = math.sqrt(rng.random())
                x = cx + math.cos(a) * rx * r * 0.92 + dx
                y = cy + math.sin(a) * ry * r * 0.78 + dy
                if y < 380 or y > 1360:
                    continue
                leaf_dab(p, rng, x, y, rng.uniform(size_lo, size_hi),
                         rng.choice(cols))
        return p.composite(base, opacity=op, blur=blur)

    base = canopy_pass(near_clusters, 260,
                       [LEAF_OLIVE, LEAF_DARK, LEAF_MID, LEAF_OLIVE], 9, 25,
                       0, 12, 0.9, 1.0)
    base = canopy_pass(near_clusters, 300,
                       [LEAF_MID, LEAF_OLIVE, LEAF_WARM, LEAF_DARK], 8, 22,
                       -8, 0, 0.82, 0.8)
    base = canopy_pass(near_clusters, 180,
                       [LEAF_WARM, LEAF_GOLD, LEAF_OLIVE], 6, 16,
                       -12, -12, 0.66, 0.6)
    base = canopy_pass(near_clusters, 70,
                       [LEAF_GOLD, LEAF_PALE, (246, 222, 172)], 4, 10,
                       -18, -22, 0.5, 0.5)

    # 9) 树冠外的小枝/垂叶，打破冠团下缘
    p = Pass(W, H)
    for _ in range(140):
        x = rng.randrange(0, W)
        y = rng.gauss(1030, 45)
        if 960 < y < 1120:
            leaf_dab(p, rng, x, y, rng.uniform(4, 11),
                     rng.choice([LEAF_MID, LEAF_WARM, LEAF_DARK]))
    base = p.composite(base, opacity=0.5, blur=0.7)

    # 10) 下层草/蕨：成丛，和花坡接边
    p = Pass(W, H)
    for _ in range(5200):
        x = rng.randrange(0, W)
        y = rng.uniform(1300, H)
        grass_blade(p, rng, x, y, rng.uniform(24, 100),
                    rng.choice([GRASS_DARK, GRASS_OLIVE, GRASS_RUST,
                                LEAF_OLIVE]), rng.uniform(1.2, 3.0))
    for _ in range(110):
        fern(p, rng, rng.randrange(0, W), rng.uniform(1310, 1480),
             rng.uniform(45, 120), rng.choice([GRASS_DARK, LEAF_OLIVE]))
    base = p.composite(base, opacity=0.78, blur=0.7)

    # 11) 光斑/光柱（很轻，别把树洗白）
    p = Pass(W, H)
    for _ in range(34):
        x = rng.randrange(0, W)
        y = rng.uniform(780, 1300)
        p.ellipse(x, y, rng.uniform(10, 56), rng.uniform(10, 48),
                  rng.choice([(255, 228, 170), (236, 214, 156),
                              (255, 240, 200)]), alpha=80, into_mask=False)
    base = p.composite(base, opacity=0.2, blur=13)
    p = Pass(W, H)
    for _ in range(5):
        x = rng.uniform(0, W)
        wdt = rng.uniform(24, 80)
        p.poly([(x, 700), (x + wdt, 700), (x + wdt * 3.2, 1320),
                (x + wdt * 2.4, 1320)], (255, 230, 178), alpha=28,
               into_mask=False)
    base = p.composite(base, opacity=0.4, blur=24)
    # 12) 顶部渐隐（远景缩放时树梢融进雾）
    base = vertical_alpha(base, 0, 420, power=0.9)
    return base


def paint_grass_tile():
    """秋草地皮：512 无缝平铺，游戏内铺 16 格/张（WILD_PERIOD=64 的 1/4）。
    细节按 32px/格设计：草叶 10~30px、花 3~8px，缩到 24px/格 仍能读出花点。"""
    rng = random.Random(SEED + 5)
    S = 512
    base = Image.new("RGBA", (S, S), (104, 80, 46, 255))
    # 大尺度色块（无缝：整数频率的正弦叠加）——锈/橄榄交替，破平铺
    arr = np.asarray(base, np.float32)
    yy, xx = np.mgrid[0:S, 0:S]
    n = (np.sin(xx / S * math.tau * 1 + 0.4) * np.cos(yy / S * math.tau * 2 + 1.1)
         + np.sin((xx + yy) / S * math.tau * 2 + 0.3) * 0.7
         + np.cos((xx - yy) / S * math.tau * 3 + 2.0) * 0.45)
    n = np.clip(n / 2.1, -1.0, 1.0)
    arr[..., 0] *= (1.0 + n * 0.10)
    arr[..., 1] *= (1.0 + n * 0.04)
    arr[..., 2] *= (1.0 - n * 0.03)
    base = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGBA")

    def wrap(fn, x, y, r):
        for dx in (-S, 0, S):
            for dy in (-S, 0, S):
                if (dx == 0 or x < r or x > S - r) and (dy == 0 or y < r or y > S - r):
                    fn(x + dx, y + dy)

    # 暗草团：成簇的深色草，给地面起伏
    p = Pass(S, S)
    for _ in range(150):
        cx, cy = rng.randrange(0, S), rng.randrange(0, S)
        r = rng.uniform(12, 34)
        for _ in range(rng.randint(10, 26)):
            bx = int(rng.gauss(cx, r * 0.55))
            by = int(rng.gauss(cy, r * 0.4))
            h = rng.uniform(10, 26)
            col = rng.choice([GRASS_DARK, GRASS_OLIVE, SOIL])
            def one(px, py):
                grass_blade(p, rng, px, py, h, col, rng.uniform(0.9, 1.8))
            wrap(one, bx, by, 30)
    base = p.composite(base, opacity=0.75, blur=0.3)
    # 主草叶
    p = Pass(S, S)
    for _ in range(4300):
        x, y = rng.randrange(0, S), rng.randrange(0, S)
        h = rng.uniform(9, 30)
        col = rng.choices([GRASS_OLIVE, GRASS_OCHRE, GRASS_RUST, GRASS_DARK],
                          weights=[18, 22, 44, 16])[0]
        def one(px, py):
            grass_blade(p, rng, px, py, h, col, rng.uniform(0.9, 2.0))
        wrap(one, x, y, 30)
    base = p.composite(base, opacity=0.9, blur=0.25)
    # 花：成簇（小白/黄为主，少量粉/蓝）
    centers = [(rng.randrange(0, S), rng.randrange(0, S), rng.uniform(18, 60))
               for _ in range(26)]
    p = Pass(S, S)
    for _ in range(900):
        if rng.random() < 0.8:
            cx, cy, cr = rng.choice(centers)
            x = int(rng.gauss(cx, cr))
            y = int(rng.gauss(cy, cr))
        else:
            x, y = rng.randrange(0, S), rng.randrange(0, S)
        col = rng.choices([FLOWER_CREAM, FLOWER_YELLOW, FLOWER_WHITE,
                           FLOWER_PINK, FLOWER_BLUE],
                          weights=[30, 28, 24, 12, 6])[0]
        size = rng.uniform(2.8, 6.5)
        def one(px, py):
            flower(p, rng, px, py, size, col)
        wrap(one, x, y, 14)
    base = p.composite(base, opacity=0.95, blur=0.2)
    # 亮草尖
    p = Pass(S, S)
    for _ in range(1500):
        x, y = rng.randrange(0, S), rng.randrange(0, S)
        h = rng.uniform(7, 22)
        def one(px, py):
            grass_blade(p, rng, px, py, h,
                        rng.choice([GRASS_OCHRE, LEAF_GOLD, GRASS_RUST]),
                        rng.uniform(0.8, 1.6))
        wrap(one, x, y, 24)
    base = p.composite(base, opacity=0.42, blur=0.2)
    # 少量土色斑：不是均匀草坪
    p = Pass(S, S)
    for _ in range(18):
        cx, cy = rng.randrange(0, S), rng.randrange(0, S)
        rx, ry = rng.uniform(6, 22), rng.uniform(3, 10)
        col = jit((104, 78, 48), rng, 10)
        def one(px, py):
            p.ellipse(px, py, rx, ry, col, alpha=255)
        wrap(one, cx, cy, 26)
    base = p.composite(base, opacity=0.35, blur=1.2)
    return base


def paint_grass_tuft():
    """墙脚草丛：96x96 透明底，7~10 根弯叶；引擎 tint 后贴墙根/路缘做点缀。"""
    S = 96
    rng = random.Random(SEED + 7)
    p = Pass(S, S)
    for _ in range(rng.randrange(7, 11)):
        x = S * 0.5 + rng.uniform(-16, 16)
        y = S - rng.uniform(1, 4)
        h = rng.uniform(34, 78)
        # 墙根是苔草/湿草，不用秋草花坡的锈金；压成深绿/橄榄，夜里不发亮
        col = rng.choice([GRASS_DARK, GRASS_OLIVE, (96, 116, 58),
                          (78, 100, 50), (110, 128, 64)])
        grass_blade(p, rng, x, y, h, col, rng.uniform(1.2, 2.4))
    # 根部一小撮暗色土/枯草，避免草叶像浮在空中
    p.ellipse(S * 0.5, S - 3, 12, 4, (52, 44, 30), alpha=180)
    return p.composite(new_rgba(S, S), opacity=1.0, blur=0.35)


def paint_outskirts():
    """城外远郊剪影：低层屋顶/树冠/塔尖，白色 + alpha；引擎按昼夜 tint 成
    青灰/夜蓝，压在城墙与城景之后，填住墙外空白天空。横向绕边绘制，可平铺。"""
    W2, H2 = 2048, 384
    rng = random.Random(SEED + 8)
    p = Pass(W2, H2)
    # 底部连续地带（远郊地平线）
    p.poly([(0, H2), (W2, H2), (W2, 352), (0, 352)], (255, 255, 255))

    def rect(x, w, top, bottom=H2):
        for dx in (-W2, 0, W2):
            p.poly([(x + dx, bottom), (x + dx + w, bottom),
                    (x + dx + w, top), (x + dx, top)], (255, 255, 255))

    def roof(x, w, top, peak):
        for dx in (-W2, 0, W2):
            p.poly([(x + dx, top), (x + dx + w, top),
                    (x + dx + w * 0.5, peak)], (255, 255, 255))

    def tree(cx, cy, r):
        for dx in (-W2, 0, W2):
            p.ellipse(cx + dx, cy, r, r * 0.85, (255, 255, 255))

    # 远层：低矮屋顶群（错落、带烟囱）
    x = 0
    while x < W2:
        w = rng.randrange(50, 130)
        top = rng.randrange(250, 330)
        rect(x, w, top)
        if rng.random() < 0.65:
            roof(x - 6, w + 12, top, top - rng.randrange(18, 40))
        if rng.random() < 0.4:
            rect(x + rng.randrange(8, w - 8), 10,
                 top - rng.randrange(18, 34), top)
        x += w + rng.randrange(-10, 30)
    # 树冠群：压在屋顶之间，读作城外林地
    for _ in range(26):
        tree(rng.randrange(0, W2), rng.randrange(270, 340), rng.randrange(18, 46))
    # 近层：几座塔/尖顶，高出屋顶一截（远郊教堂/钟楼）
    for i in range(5):
        bx = int(W2 * (i + 0.5) / 5 + rng.randrange(-80, 80))
        w = rng.randrange(26, 50)
        top = rng.randrange(150, 230)
        rect(bx, w, top)
        roof(bx - 8, w + 16, top, top - rng.randrange(30, 60))
    return p.composite(new_rgba(W2, H2), opacity=1.0, blur=0.6)


def paint_wall_stone():
    """城墙砌石：512 无缝错缝块料。灰米色石块 + 深灰砂浆 + 上左高光/下右暗边，
    块与行都按环面复制，三平面投射到墙身/门楼不露接缝。"""
    S = 512
    rng = random.Random(SEED + 9)
    img = Image.new("RGB", (S, S), (94, 89, 80))
    d = ImageDraw.Draw(img)

    def stone_col():
        v = rng.randrange(-14, 15)
        return (178 + v, 173 + v, 162 + v)

    y = 0
    while y < S:
        h = rng.randrange(46, 64)
        x = -rng.randrange(0, 80)
        while x < S:
            w = rng.randrange(76, 132)
            col = stone_col()
            for dx in (-S, 0, S):
                for dy in (-S, 0, S):
                    x0, y0 = x + dx, y + dy
                    x1, y1 = x0 + w, y0 + h
                    d.rectangle([x0 + 2, y0 + 2, x1 - 2, y1 - 2], fill=col)
                    # 上/左受光边、下/右背光边（2px，压住块料厚度）
                    d.line([(x0 + 2, y1 - 3), (x0 + 2, y0 + 2), (x1 - 3, y0 + 2)],
                           fill=(col[0] + 16, col[1] + 16, col[2] + 15), width=2)
                    d.line([(x0 + 3, y1 - 2), (x1 - 2, y1 - 2)],
                           fill=(col[0] - 22, col[1] - 21, col[2] - 20), width=2)
                    d.line([(x1 - 2, y0 + 3), (x1 - 2, y1 - 2)],
                           fill=(col[0] - 22, col[1] - 21, col[2] - 20), width=2)
            x += w
        y += h
    # 细颗粒（只压明度，不破坏块料结构）
    arr = np.asarray(img).astype(np.int16)
    noise = np.random.default_rng(SEED + 10).integers(-7, 8, arr.shape, dtype=np.int16)
    arr = np.clip(arr + noise, 0, 255).astype(np.uint8)
    return Image.fromarray(arr, "RGB")


def main():
    os.makedirs(OUT, exist_ok=True)
    want = set(sys.argv[1:]) or {"ridge", "far", "tree", "bank", "grass",
                                 "tuft", "outskirts", "wall"}
    if "ridge" in want:
        print("[wild_paint] ridge ...")
        paint_ridge().save(os.path.join(OUT, "wild_ridge.png"))
    if "far" in want:
        print("[wild_paint] far forest ...")
        paint_far_forest().save(os.path.join(OUT, "wild_far_forest.png"))
    if "tree" in want:
        print("[wild_paint] tree line ...")
        paint_tree_line().save(os.path.join(OUT, "wild_tree_line.png"))
    if "bank" in want:
        print("[wild_paint] bank ...")
        paint_bank().save(os.path.join(OUT, "wild_bank.png"))
    if "grass" in want:
        print("[wild_paint] grass tile ...")
        paint_grass_tile().save(os.path.join(OUT, "grass_wild_alb.png"))
    if "tuft" in want:
        print("[wild_paint] grass tuft ...")
        paint_grass_tuft().save(os.path.join(OUT, "grass_tuft.png"))
    if "outskirts" in want:
        print("[wild_paint] outskirts silhouette ...")
        paint_outskirts().save(os.path.join(OUT, "outskirts_silhouette.png"))
    if "wall" in want:
        print("[wild_paint] wall stone ...")
        paint_wall_stone().save(os.path.join(OUT, "wall_stone.png"))


if __name__ == "__main__":
    main()
