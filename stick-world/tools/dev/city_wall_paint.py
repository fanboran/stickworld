#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""city_wall_paint.py —— 城墙族与城郊母题的程序化绘制工装（笔触工具复用 wild_paint）。

参考：早期城镇图 docs/images/gallery/03_city_town_top.png（深暖灰细砌石 + 细密垛口
+ 尖顶塔）与 docs/设计/参考/野外与街景/（红枫/紫藤孤树、花海草甸、雾化远景）。
只取造型语言与色板，不切片、不描摹、不当贴图。

产物（res://modules/hd2d/assets/tex/proto_hd2d/wild/）：
    wall_ashlar.png    512x512     中性灰细砌石：错缝块料 + 细砂浆 + 上左受光/下右背光边
                                   （世界三平面投射，1 张 = 8 格；色相由 wall_stone 着色器 tint 定；
                                   sRGB 编码，着色器内解码）
    wall_lancet.png    128x256     尖拱窗：奶白石灰岩框 + 蓝玻璃菱形铅条；alpha=0 处裁掉露出墙身
    meadow_alb.png    2048x2048    花海草甸：宏观色团漂移 + 草丛笔触 + 花簇（1 张 = 64 格；线性编码）
    tree_maple.png     768x960     孤树·红枫（12x15 格 @64px/格）
    tree_violet.png    768x960     孤树·紫藤
    tree_gold.png      768x960     孤树·金叶
    meadow_edge.png    4096x512    草坡边：与地面同一张草甸往上接进远景（线性编码）
    grove.png          4096x960    混交林带：五种树三层错落（线性编码）
    road_dirt.png      1024x256    出城土路：夯土 + 车辙 + 草侵软边（横向无缝，32x8 格）

所有随机数固定种子，产物可复现。

用法：python tools/dev/city_wall_paint.py             # 全量
      python tools/dev/city_wall_paint.py ashlar meadow tree   # 只画指定项
      （edge 依赖 meadow 先画好；grove 自带五种树的绘制）
"""
import math
import os
import random
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import wild_paint as wp  # noqa: E402

OUT = wp.OUT
SEED = 20261204

# ── 草甸色板（参考：金草 + 橄榄绿团 + 白/蓝/黄花海；秋调但不发纯橙）──────────
# 反照率按"受日光 + 后处理曝光 1.14"反推压暗：屏上目标金草 ≈(196,150,80)
# 色团之间只差一档明暗 + 色相偏移：对比拉大（金 150 vs 橄榄 104）会读成迷彩斑块
M_GOLD = (156, 130, 64)
M_OCHRE = (146, 112, 56)
M_RUST = (142, 98, 54)
M_OLIVE = (126, 126, 62)
M_DARK = (86, 72, 42)
M_SOIL = (120, 92, 58)
# 花色贴着草底提亮/偏色，不跳成纯白纯蓝： gameplay 视距下一朵花不到 2px，
# 花海靠"片的平均色"读出来，点对比太强会读成喷漆噪点
M_FLOWERS = [
    ((228, 222, 206), 30), ((224, 210, 176), 24), ((196, 204, 228), 16),
    ((226, 204, 140), 20), ((210, 220, 238), 5),
]


# ── 基础：周期噪声场（整张无缝，FFT 带通）──────────────────────────────────
def noise_field(size, scale_px, seed):
    """标准化的平滑周期噪声：相关长度 ≈ scale_px，整张图周期连续。"""
    rng = np.random.default_rng(seed)
    f = np.fft.fftfreq(size)
    fx, fy = np.meshgrid(f, f)
    rad = np.sqrt(fx * fx + fy * fy)
    spec = np.fft.fft2(rng.standard_normal((size, size)))
    filt = np.exp(-(rad * scale_px) ** 2 * 2.0 * math.pi ** 2)
    out = np.real(np.fft.ifft2(spec * filt))
    return ((out - out.mean()) / (out.std() + 1e-6)).astype(np.float32)


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


# ── 砌石 ───────────────────────────────────────────────────────────────────
def paint_ashlar():
    """中性灰细砌石。块料 ≈0.7~1.4 格宽 × 0.4 格高（1 张 8 格 / 20 行）。
    行高比早期城镇图的墙面块料（≈0.3 格）粗一档：后墙落在景深满档模糊带里，
    0.3 格的行与缝整片糊平；0.4 格 + 块间明暗差大，缩到 gameplay 视距还读得出砌石。
    中性灰是给 wall_stone 着色器的 tint 留的乘色空间：墙身压成深暖灰、塔身提亮、
    勒脚压暗，同一张图不分叉。"""
    S, COURSES = 512, 20
    rng = random.Random(SEED + 1)
    mortar = np.array([97.0, 93.0, 88.0], np.float32)
    arr = np.empty((S, S, 3), np.float32)
    arr[:] = mortar

    def fill(x0, x1, y0, y1, col):
        for shift in (-S, 0, S):           # 横向环面复制：跨界块料在另一端补画
            a, b = x0 + shift, x1 + shift
            if b <= 0 or a >= S:
                continue
            arr[y0:y1, max(a, 0):min(b, S)] = col

    ys = [round(i * S / COURSES) for i in range(COURSES + 1)]
    for i in range(COURSES):
        y0, y1 = ys[i] + 1, ys[i + 1] - 1     # 上下各留 1px 砂浆
        widths = []
        while sum(widths) < S:
            widths.append(rng.uniform(46, 92))
        k = S / sum(widths)
        x = 0.0
        for w in widths:
            x0, x1 = int(round(x)) + 1, int(round(x + w)) - 1
            x += w * k
            if x1 - x0 < 6:
                continue
            # 块间明暗差压在 ±1σ≈9：近看是同一面墙上的料差，不是迷彩拼块
            v = rng.gauss(150.0, 9.0)
            r = rng.random()
            if r < 0.05:
                v -= 12.0
            elif r < 0.10:
                v += 10.0
            warm = rng.uniform(-1.0, 1.0)
            col = np.array([v + 3.5 * warm, v, v - 4.5 * warm], np.float32)
            fill(x0, x1, y0, y1, col)
            # 风化：块内自上而下略压暗
            if rng.random() < 0.30:
                fill(x0, x1, (y0 + y1) // 2, y1, col * rng.uniform(0.93, 0.97))
            # 受光边（上/左）与背光边（下/右）：各 1px，风格化的块料厚度
            fill(x0, x1, y0, y0 + 1, col * 1.08)
            fill(x0, x0 + 1, y0, y1, col * 1.04)
            fill(x0, x1, y1 - 1, y1, col * 0.85)
            fill(x1 - 1, x1, y0, y1, col * 0.90)

    # 宏观明暗（周期正弦叠加，无缝）+ 细颗粒 + 零星麻点
    yy, xx = np.mgrid[0:S, 0:S].astype(np.float32)
    n = (np.sin(xx / S * math.tau * 1 + 0.6) * np.cos(yy / S * math.tau * 2 + 1.3)
         + np.sin((xx + yy) / S * math.tau * 3 + 0.2) * 0.6)
    arr *= (1.0 + n[..., None] * 0.045)
    arr += np.random.default_rng(SEED + 2).normal(0.0, 4.0, arr.shape).astype(np.float32)
    pits = np.random.default_rng(SEED + 3).random((S, S)) < 0.0022
    arr[pits] *= 0.72
    return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGB")


# ── 尖拱窗 ─────────────────────────────────────────────────────────────────
def paint_lancet():
    """尖拱窗贴花（2x4 格 @64px/格）：等边尖拱玻璃 + 0.14 格石灰岩框 + 窗台石。
    alpha=0 处由着色器裁掉，露出后面的墙身；玻璃为蓝调，着色器按蓝主导识别玻璃、
    夜档转暖光。"""
    W, H, PX = 128, 256, 64.0
    cx = W * 0.5
    gw = 0.74 * PX                      # 玻璃宽
    fw = 0.14 * PX                      # 框宽
    y_sill = 232.0                      # 窗台石顶
    y_spring = y_sill - 1.22 * PX       # 起拱线
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)

    def region(half_w, radius):
        """尖拱区域：起拱线以下是半宽 half_w 的矩形，以上是起拱点为心的两段
        同半径圆弧的交（等边尖拱）。框 = 同心外扩一档的同一形状。"""
        cxl, cxr = cx - gw * 0.5, cx + gw * 0.5
        rect = (np.abs(xx - cx) <= half_w) & (yy >= y_spring) & (yy <= y_sill)
        h = math.sqrt(max(radius * radius - (gw * 0.5) ** 2, 0.0))
        upper = ((yy < y_spring) & (yy >= y_spring - h)
                 & ((xx - cxl) ** 2 + (yy - y_spring) ** 2 <= radius * radius)
                 & ((xx - cxr) ** 2 + (yy - y_spring) ** 2 <= radius * radius))
        return rect | upper

    glass = region(gw * 0.5, gw)
    frame = region(gw * 0.5 + fw, gw + fw) & ~glass
    sill = (np.abs(xx - cx) <= gw * 0.5 + fw + 4) & (yy > y_sill) & (yy <= y_sill + 10)
    arr = np.zeros((H, W, 3), np.float32)
    alpha = np.zeros((H, W), np.float32)

    stone = np.array([216.0, 208.0, 190.0], np.float32)
    arr[frame | sill] = stone
    # 框的立体：贴玻璃的下/右内缘背光，上/左内缘受光；窗台石顶面提亮
    nb_down = np.roll(glass, -1, axis=0)
    nb_right = np.roll(glass, -1, axis=1)
    nb_up = np.roll(glass, 1, axis=0)
    nb_left = np.roll(glass, 1, axis=1)
    shade = frame & (nb_down | nb_right)
    light = frame & ~shade & (nb_up | nb_left)
    arr[shade] = stone * 0.74
    arr[light] = stone * 1.09
    arr[sill] = stone * 0.94
    arr[sill & (yy <= y_sill + 3)] = stone * 1.05
    alpha[frame | sill] = 255.0

    # 玻璃：上亮下深的钴蓝 + 菱形铅条 + 斜向反光
    t = np.clip((yy - (y_spring - gw)) / (y_sill - y_spring + gw), 0.0, 1.0)
    top = np.array([74.0, 118.0, 214.0], np.float32)
    bot = np.array([28.0, 52.0, 142.0], np.float32)
    g = top * (1.0 - t[..., None]) + bot * t[..., None]
    period = 15.0
    for ang in (math.radians(34), math.radians(-34)):
        d = (xx * math.cos(ang) + yy * math.sin(ang)) % period
        lead = (d < 1.6) | (d > period - 1.6)
        g[lead] = np.array([12.0, 20.0, 52.0], np.float32)
    streak = smooth(0.55, 0.95, np.sin((xx * 0.55 + yy * 0.83) / 26.0) * 0.5 + 0.5)
    g += streak[..., None] * np.array([44.0, 60.0, 40.0], np.float32)
    arr[glass] = g[glass]
    alpha[glass] = 255.0
    out = np.dstack([np.clip(arr, 0, 255), alpha]).astype(np.uint8)
    return Image.fromarray(out, "RGBA")


# ── 花海草甸 ───────────────────────────────────────────────────────────────
def paint_meadow():
    """城外/后田草甸：2048 无缝平铺 = 64 格（32px/格，与野外草皮同密度）。
    与旧草皮的区别在**宏观结构**：色调团（金/锈/橄榄/土）按 6~20 格的噪声场漂移；
    草按"丛"落笔——同丛草叶从一个根点顺流向场散开、根暗尖亮；花按"簇"落在花势
    高处。读作有色团、有笔触的草甸，而不是均匀噪点。"""
    S = 2048
    rng = np.random.default_rng(SEED + 11)
    n_tone = noise_field(S, 300.0, SEED + 12)
    n_patch = noise_field(S, 130.0, SEED + 13)
    n_fine = noise_field(S, 46.0, SEED + 14)
    n_flower = noise_field(S, 250.0, SEED + 15)
    n_kind = noise_field(S, 420.0, SEED + 16)
    n_flow = noise_field(S, 330.0, SEED + 17)
    n_soil = noise_field(S, 380.0, SEED + 18)

    # 底色：金草为底，色调场高处转橄榄绿、低处转锈褐，中尺度场再拉一档明暗
    tone = np.empty((S, S, 3), np.float32)
    tone[:] = np.array(M_GOLD, np.float32)
    tone += n_patch[..., None] * np.array([11.0, 9.0, 5.0], np.float32)
    # 色团过渡拉宽、混入比压低：读作缓变的草色，不是硬边斑块
    hi = smooth(0.25, 2.0, n_tone) * 0.85
    tone = tone * (1.0 - hi[..., None]) + np.array(M_OLIVE, np.float32) * hi[..., None]
    lo = smooth(-0.50, -2.1, n_tone) * 0.75
    tone = tone * (1.0 - lo[..., None]) + np.array(M_RUST, np.float32) * lo[..., None]
    tone += n_fine[..., None] * np.array([9.0, 8.0, 5.0], np.float32)
    soil = smooth(1.6, 2.8, n_soil) * 0.6
    tone = tone * (1.0 - soil[..., None]) + np.array(M_SOIL, np.float32) * soil[..., None]

    # 流向场：相关长度 ≈10 格的缓变角场，整片草顺它倒伏
    flow = n_flow * 0.8 + 0.35
    flat_tone = tone.reshape(-1, 3)
    buf = tone.copy()
    flat = buf.reshape(-1, 3)

    def splat(xs, ys, ang, ln, col0, col1, steps=9):
        """草叶：从根点沿角向量走 steps 步，根部 3px 宽收到尖端 1px，颜色根→尖渐变。"""
        n = S * S
        dx, dy = np.cos(ang) * ln, np.sin(ang) * ln
        for i in range(steps):
            t = i / (steps - 1.0)
            px = np.rint(xs + dx * t).astype(np.int64) % S
            py = np.rint(ys + dy * t).astype(np.int64) % S
            idx = py * S + px
            cols = col0 * (1.0 - t) + col1 * t
            half = 1 if t < 0.5 else 0
            for o in range(-half, half + 1):
                flat[(idx + o) % n] = cols

    def tufts(n_tuft, ln_lo, ln_hi, shade_lo, shade_hi, spread_ang, dark_ratio):
        """草丛：每丛 4~8 根草叶共用一个根点（±2px），丛内共用一档明暗。"""
        tx = rng.integers(0, S, n_tuft); ty = rng.integers(0, S, n_tuft)
        per = rng.integers(4, 9, n_tuft)
        total = int(per.sum())
        idx = np.repeat(np.arange(n_tuft), per)
        xs = np.clip(tx[idx] + rng.normal(0.0, 2.2, total), 0, S - 1).astype(np.int64)
        ys = np.clip(ty[idx] + rng.normal(0.0, 1.6, total), 0, S - 1).astype(np.int64)
        ang = flow[ty[idx], tx[idx]] + rng.normal(0.0, spread_ang, total)
        ln = rng.uniform(ln_lo, ln_hi, total)
        base = flat_tone[ys * S + xs]
        tuft_k = rng.uniform(shade_lo, shade_hi, total)
        dark = rng.random(total) < dark_ratio
        tuft_k = np.where(dark, tuft_k * 0.72, tuft_k)
        hue = rng.random((total, 1))
        base = base * (1.0 - hue * 0.30) + np.array(M_OCHRE, np.float32) * (hue * 0.30)
        col0 = np.clip(base * (tuft_k * 0.72)[:, None], 0, 255)
        col1 = np.clip(base * (tuft_k * 1.22)[:, None] + np.array([14.0, 12.0, 2.0]), 0, 255)
        splat(xs, ys, ang, ln, col0.astype(np.float32), col1.astype(np.float32))

    tufts(34_000, 8.0, 18.0, 0.64, 0.82, 0.55, 0.30)     # 暗草底：短而深
    tufts(92_000, 13.0, 40.0, 0.86, 1.14, 0.40, 0.14)    # 主草丛

    # 土斑里的碎石
    peb = np.argwhere((soil > 0.75) & (rng.random((S, S)) < 0.0011))
    ox = np.arange(-5, 6)
    gx, gy = np.meshgrid(ox, ox)
    for py, px in peb:
        r = rng.uniform(2.0, 4.5)
        col = np.array(M_SOIL, np.float32) * rng.uniform(0.82, 1.12)
        m = (gx * 1.25) ** 2 + gy ** 2 <= r * r
        flat[((py + gy[m]) % S) * S + ((px + gx[m]) % S)] = col

    # 花：按"花势"场拒绝采样出花簇心，簇内 10~26 朵挤在半径 5~12px 内——
    # 簇心密处连成花海、边缘自然稀疏；色相按另一张大团场分带，同片一色掺少量别色
    n_try = 1_400_000
    tx = rng.integers(0, S, n_try); ty = rng.integers(0, S, n_try)
    dens = np.clip(n_flower[ty, tx] - 0.18, 0.0, None) ** 1.5
    keep = rng.random(n_try) < dens * 0.075
    cx_, cy_ = tx[keep], ty[keep]
    n_clump = len(cx_)
    per = rng.integers(10, 27, n_clump)
    total = int(per.sum())
    idx = np.repeat(np.arange(n_clump), per)
    rad = rng.uniform(5.0, 12.0, n_clump)[idx]
    fx = cx_[idx] + np.rint(rng.normal(0.0, rad * 0.55, total)).astype(np.int64)
    fy = cy_[idx] + np.rint(rng.normal(0.0, rad * 0.42, total)).astype(np.int64)
    pal = np.array([c for c, _ in M_FLOWERS], np.float32)
    k = n_kind[cy_, cx_]
    band = np.clip(((k + 2.6) / 5.2 * len(pal)).astype(np.int64), 0, len(pal) - 1)
    band = np.where(rng.random(n_clump) < 0.16, rng.integers(0, len(pal), n_clump), band)
    fcols = pal[band[idx]] * rng.uniform(0.90, 1.05, (total, 1))
    hero = rng.random(total) < 0.05
    fcols = np.where(hero[:, None], pal[3], fcols)

    def put(px, py, cols):
        flat[(py % S) * S + (px % S)] = cols

    # 花点：小花 2x2，大花 5x5 十字形；不压暗影点（暗点会在远处读成黑噪）
    for ox_, oy_ in ((0, 0), (1, 0), (0, 1), (1, 1)):
        put(fx + ox_, fy + oy_, fcols)
    for ox_, oy_ in ((-1, 0), (2, 0), (0, -1), (0, 2), (1, -1), (1, 2), (-1, 1), (2, 1),
                     (-1, -1), (2, 2), (-1, 2), (2, -1)):
        put(fx[hero] + ox_, fy[hero] + oy_, fcols[hero])
    hsh = np.where(hero)[0]
    put(fx[hsh], fy[hsh], np.array([226.0, 190.0, 100.0], np.float32))   # 大花黄花心

    img = Image.fromarray(np.clip(buf, 0, 255).astype(np.uint8), "RGB")
    img = img.filter(ImageFilter.GaussianBlur(0.5))
    arr = np.asarray(img).astype(np.float32)
    arr += rng.normal(0.0, 2.2, arr.shape).astype(np.float32)
    return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGB")


# ── 孤树 ───────────────────────────────────────────────────────────────────
TREES = {
    "maple": {
        "leaf": [(88, 16, 24), (156, 30, 34), (204, 56, 44), (238, 108, 82)],
        "accent": [(222, 128, 52)],
        "bark": (62, 44, 34),
    },
    "violet": {
        "leaf": [(50, 54, 112), (100, 106, 180), (150, 156, 214), (200, 206, 240)],
        "accent": [(206, 176, 214)],
        "bark": (52, 40, 38),
    },
    "gold": {
        "leaf": [(122, 84, 34), (182, 126, 50), (222, 170, 78), (244, 210, 132)],
        "accent": [(196, 96, 48)],
        "bark": (70, 52, 38),
    },
    # 橡 / 铜橡只进混交林带（grove，内存里现画），不做城郊孤树
    "oak": {
        "leaf": [(46, 60, 30), (78, 100, 42), (120, 142, 62), (170, 188, 98)],
        "accent": [(176, 150, 70)],
        "bark": (64, 50, 38),
    },
    "copper": {
        "leaf": [(80, 38, 22), (132, 64, 32), (180, 102, 48), (216, 154, 88)],
        "accent": [(236, 190, 110)],
        "bark": (58, 42, 32),
    },
}
GROVE_KINDS = ("maple", "violet", "gold", "oak", "copper")

TREE_W, TREE_H, TREE_PX = 768, 960, 64.0      # 成品 12x15 格 @64px/格
PAINT_W, PAINT_H = 1152, 1440                 # 绘制画布（成品 ×1.5：树冠画得开，再缩回）


def _branch(p, rng, x, y, ang, ln, w, depth, tips, col):
    """递归分枝：折线段逐渐收细；depth 归零处的端点进 tips 作树冠簇心。"""
    n = 5
    a = ang
    px, py = x, y
    pts = [(px, py)]
    for _ in range(n):
        a += rng.uniform(-0.13, 0.13)
        px += math.sin(a) * ln / n
        py -= math.cos(a) * ln / n
        pts.append((px, py))
    w1 = w * 0.60
    for i in range(n):
        ww = w + (w1 - w) * ((i + 0.5) / n)
        p.line([pts[i], pts[i + 1]], wp.jit(col, rng, 9), max(1, int(round(ww))))
    if depth <= 0 or w1 < 3.0:
        tips.append((px, py))
        return
    for j in range(rng.choice([2, 2, 3])):
        da = rng.uniform(0.26, 0.66) * (1 if j % 2 == 0 else -1) + rng.uniform(-0.12, 0.12)
        _branch(p, rng, px, py, a + da, ln * rng.uniform(0.60, 0.80), w1,
                depth - 1, tips, col)


def _bark(p, rng, x0, y_base, y_top, w_base, w_top, lean, curve, col):
    """孤树树干：根盘 + 通直主干，右侧压暗、左上受光（与场景太阳同向），
    少量纵向皮纹与节疤——不要苔斑迷彩。"""
    pts = wp.trunk_points(x0, y_base, y_top, w_base, w_top, lean, curve)
    dark = tuple(c * 0.60 for c in col)
    light = tuple(min(255.0, c * 1.55 + 14.0) for c in col)
    bx, by, bw = pts[0]
    p.poly([(bx - bw * 0.98, by), (bx - bw * 0.58, by - 30), (bx - bw * 0.20, by - 54),
            (bx + bw * 0.20, by - 54), (bx + bw * 0.58, by - 30), (bx + bw * 0.98, by)],
           wp.jit(col, rng, 6))
    p.poly(wp.ribbon(pts, col), wp.jit(col, rng, 6))
    p.poly(wp.ribbon(pts, dark, off=0.60, width_k=0.44), wp.jit(dark, rng, 5), into_mask=False)
    p.poly(wp.ribbon(pts, light, off=-0.62, width_k=0.20), wp.jit(light, rng, 8), into_mask=False)
    for _ in range(26):
        i = rng.randrange(1, len(pts) - 1)
        cx, cy, cw = pts[i]
        mx = cx + rng.uniform(-0.30, 0.30) * cw
        ln = rng.uniform(18, 70)
        c2 = wp.jit(light if rng.random() < 0.45 else dark, rng, 8)
        p.line([(mx, cy - ln * 0.5), (mx + rng.uniform(-4, 4), cy + ln * 0.5)],
               c2, rng.randint(1, 2), into_mask=False)
    for _ in range(2):
        i = rng.randrange(2, len(pts) - 2)
        cx, cy, cw = pts[i]
        p.dab(cx + rng.uniform(-0.25, 0.25) * cw, cy, rng.uniform(5, 9), rng.uniform(9, 16),
              rng.uniform(-0.3, 0.3), wp.jit(dark, rng, 6), into_mask=False)


def paint_tree(kind):
    """孤树：粗深干 + 三级分枝 + 分瓣树冠。树冠四遍（暗底 → 主枝 → 中调 → 受光 →
    高光），受光偏左上；瓣心来自枝端，每瓣是一个收边的叶簇，瓣间自然留天隙。
    在 1.5 倍画布上画（树冠画得开），再缩回 12x15 格成品，根部留 22px 贴地。"""
    pal = TREES[kind]
    rng = random.Random(SEED + 31 + sorted(TREES).index(kind))
    W, H = PAINT_W, PAINT_H
    ground = H - 33
    fork_y = ground - 5.2 * TREE_PX * 1.5
    base = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    bark = pal["bark"]

    p = wp.Pass(W, H)
    _bark(p, rng, W * 0.5, ground, fork_y, 126, 74, -0.016, 14.0, bark)
    base = p.composite(base)

    # 分枝（先画好留着，压在树冠暗底之上、中调之下）
    tips = []
    p = wp.Pass(W, H)
    bx, by = W * 0.5, fork_y
    for a0 in (-0.70, -0.25, 0.23, 0.72):
        _branch(p, rng, bx + rng.uniform(-8, 8), by + rng.uniform(-16, 24), a0,
                rng.uniform(252, 322), 60, 3, tips, bark)
    branches = p

    # 瓣心：枝端 + 冠幅椭圆内少量补点
    cx, cy, rx, ry = W * 0.5, ground - 11.0 * TREE_PX * 1.5, 4.0 * TREE_PX * 1.5, 1.5 * TREE_PX * 1.5
    centers = list(tips)
    for _ in range(3):
        a = rng.uniform(0, math.tau)
        r = math.sqrt(rng.random())
        centers.append((cx + math.cos(a) * rx * r * 0.7, cy + math.sin(a) * ry * r * 0.6))
    radii = [rng.uniform(108.0, 190.0) for _ in centers]
    leaf = pal["leaf"]

    def canopy(cols, size_lo, size_hi, shift, spread, density):
        q = wp.Pass(W, H)
        for (x, y), r in zip(centers, radii):
            sx, sy = x + shift[0] * r, y + shift[1] * r
            for _ in range(int(density * r * r / 250.0)):
                dx = rng.gauss(0.0, spread * r)
                dy = rng.gauss(0.0, spread * r * 0.85)
                rr = math.hypot(dx, dy) / (r * spread * 1.8)
                # 瓣缘收干净：出界的叶簇基本剔除，不留飞叶
                if rr > 1.0 and rng.random() < 0.985:
                    continue
                if rr > 1.5:
                    continue
                ly = sy + dy
                if ly < 8.0 or ly > ground - 3.0 * TREE_PX * 1.5:
                    continue
                wp.leaf_dab(q, rng, sx + dx, ly, rng.uniform(size_lo, size_hi), rng.choice(cols))
        return q

    c0 = canopy([leaf[0], leaf[0], leaf[1]], 24, 42, (0.08, 0.16), 0.50, 0.60)
    base = c0.composite(base, blur=0.9)
    base = branches.composite(base)                 # 主枝显在树冠暗底前
    c1 = canopy([leaf[1], leaf[1], leaf[2], leaf[0]], 19, 34, (0.0, 0.04), 0.48, 0.62)
    base = c1.composite(base, blur=0.9)
    c2 = canopy([leaf[2], leaf[2], leaf[1], leaf[3]], 15, 28, (-0.16, -0.20), 0.42, 0.52)
    base = c2.composite(base, blur=0.9)
    c3 = canopy([leaf[3], leaf[2]] + pal["accent"], 11, 19, (-0.30, -0.36), 0.32, 0.26)
    base = c3.composite(base, blur=0.9)
    return base.resize((TREE_W, TREE_H), Image.LANCZOS)


# ── 出城土路 ───────────────────────────────────────────────────────────────
def paint_road():
    """出城土路：1024x256 横向无缝平铺 = 32x8 格（32px/格）。夯土路面 + 两条车辙 +
    碎石；上下边缘按噪声蚀出草侵边界（alpha 渐隐），压在草甸上读作"踩出来的路"。"""
    W, H = 1024, 256
    rng = np.random.default_rng(SEED + 41)
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    n_edge_t = noise_field(W, 70.0, SEED + 42)[0, :]
    n_edge_b = noise_field(W, 70.0, SEED + 43)[H // 3, :]
    n_rut = noise_field(W, 140.0, SEED + 44)[7, :] * 6.0
    n_grain = noise_field(W, 3.5, SEED + 45)[0:H, :] * 9.0
    n_macro = noise_field(W, 120.0, SEED + 46)[0:H, :] * 7.0

    earth = np.array([140.0, 112.0, 80.0], np.float32)
    col = earth[None, None, :] + (n_grain + n_macro)[..., None]
    # 车辙：两条微波的暗带；路脊略亮
    for yc in (98.0, 162.0):
        d = yy - (yc + n_rut[None, :])
        col *= (1.0 - 0.14 * np.exp(-(d / 13.0) ** 2))[..., None]
    crest = np.exp(-((yy - 130.0) / 16.0) ** 2)
    col *= (1.0 + 0.05 * crest)[..., None]
    col *= (1.0 - 0.06 * np.exp(-((yy - 64.0) / 22.0) ** 2))[..., None]

    img = Image.fromarray(np.clip(col, 0, 255).astype(np.uint8), "RGB")
    d = ImageDraw.Draw(img)
    # 碎石：带一点受光高光的小椭圆
    for _ in range(520):
        px, py = rng.uniform(0, W), rng.uniform(52, 206)
        rx, ry = rng.uniform(1.4, 4.6), rng.uniform(1.0, 2.8)
        base = rng.uniform(0.72, 1.18)
        c = tuple(int(v) for v in np.clip(earth * base + rng.uniform(-8, 8, 3), 0, 255))
        for ox in (-W, 0, W):
            d.ellipse([px + ox - rx, py - ry, px + ox + rx, py + ry], fill=c)
            d.point((px + ox - rx * 0.4, py - ry * 0.6), fill=tuple(min(255, v + 34) for v in c))
    # 草侵：路缘内侧的草叶越靠边越密
    pal = [M_GOLD, M_OCHRE, M_DARK, M_OLIVE]
    for _ in range(5200):
        side = 0 if rng.random() < 0.5 else 1
        depth = abs(rng.normal(0.0, 9.0))
        py = (44.0 + depth) if side == 0 else (212.0 - depth)
        px = rng.uniform(0, W)
        ln = rng.uniform(4.0, 12.0)
        a = rng.uniform(-0.9, 0.9) + (0.9 if side == 0 else -0.9)
        c = wp.jit(rng.choice(pal), rng, 10)
        for ox in (-W, 0, W):
            d.line([(px + ox, py), (px + ox + math.sin(a) * ln, py - math.cos(a) * ln)], fill=c, width=2)
    arr = np.asarray(img).astype(np.float32)

    # alpha：上下边界各按 1D 周期噪声起伏，10px 渐隐
    y_top = 38.0 + 15.0 * n_edge_t
    y_bot = 219.0 + 15.0 * n_edge_b
    a = smooth(-6.0, 6.0, yy - y_top[None, :]) * smooth(6.0, -6.0, yy - y_bot[None, :])
    out = np.dstack([arr, a * 255.0]).astype(np.uint8)
    return Image.fromarray(out, "RGBA")


# ── 城外远景：草坡边 + 混交林带 ─────────────────────────────────────────────
def paint_meadow_edge():
    """草坡边：4096x512 = 128x16 格 @32px/格，与地面同一张草甸（meadow_alb，64 格周期）
    横向平两遍，上缘按周期噪声起伏后渐隐——远景层从地面里"长"出来，材质连续。
    上缘一带高草笔触与少量花点压住裁切感。输出线性编码（走 wild_layer 不解码的管线）。"""
    W, H = 4096, 512
    rng = random.Random(SEED + 61)
    meadow = Image.open(os.path.join(OUT, "meadow_alb.png")).convert("RGB")
    tile = meadow.crop((0, 640, 2048, 640 + H))
    img = Image.new("RGB", (W, H))
    img.paste(tile, (0, 0))
    img.paste(tile, (2048, 0))
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    y_top = 250.0 + 55.0 * noise_field(W, 300.0, SEED + 62)[0, :]
    alpha = smooth(0.0, 26.0, yy - y_top[None, :])
    # 上缘高草：沿边界往上冒的草丛（线性色），让边读作草坡的脊而不是裁切线
    p = wp.Pass(W, H)
    pal = [_lin(c) for c in (M_GOLD, M_OCHRE, M_OLIVE, M_DARK, M_RUST)]
    for i in range(0, W, 3):
        bx = i + rng.uniform(0, 3)
        by = y_top[min(W - 1, int(bx))] + rng.uniform(14.0, 46.0)
        for _ in range(rng.randint(2, 5)):
            hgt = rng.uniform(10.0, 30.0)
            lean = rng.uniform(-0.5, 0.5)
            tipx, tipy = bx + lean * hgt, by - hgt
            col = tuple(int(v) for v in np.clip(np.array(rng.choice(pal)) * 255.0
                                                * rng.uniform(0.85, 1.2), 0, 255))
            p.line([(bx + rng.uniform(-2, 2), by), (tipx, tipy)], col, 3)
    arr = np.asarray(img).astype(np.float32)
    lay = np.asarray(p.composite(img.convert("RGBA"), blur=0.6).convert("RGB")).astype(np.float32)
    m = (np.asarray(p.mask.filter(ImageFilter.GaussianBlur(0.6))).astype(np.float32) / 255.0)[..., None]
    arr = arr * (1.0 - m) + lay * m
    out = np.dstack([arr, alpha * 255.0]).astype(np.uint8)
    return Image.fromarray(out, "RGBA")


def _lin(c):
    v = np.asarray(c, np.float32) / 255.0
    return np.where(v <= 0.04045, v / 12.92, ((v + 0.055) / 1.055) ** 2.4)


def paint_grove():
    """混交林带：4096x960 = 128x30 格 @32px/格。五种树（与孤树同一套画法、种子固定，
    现画不落盘——橡/铜橡只进林带）缩小后三层错落叠放：远林（小、预压灰蓝）→ 中景 →
    近景；底部一条灌木草丛带藏住树根。横向无缝（跨界树在另一端补画）。
    输出线性编码（树是按 sRGB 口径画的，合成后转线性）。"""
    W, H = 4096, 960
    rng = random.Random(SEED + 63)
    base = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ground = H - 6
    haze = np.array([176.0, 186.0, 212.0], np.float32)
    sprites = {k: paint_tree(k) for k in GROVE_KINDS}

    def place(kind, x, scale, mix, flip):
        im = sprites[kind]
        w, h = int(im.width * scale), int(im.height * scale)
        t = im.resize((w, h), Image.LANCZOS)
        if flip:
            t = t.transpose(Image.FLIP_LEFT_RIGHT)
        if mix > 0.0:
            a = np.asarray(t).astype(np.float32)
            a[..., :3] = a[..., :3] * (1.0 - mix) + haze * mix
            t = Image.fromarray(a.astype(np.uint8), "RGBA")
        for dx in (-W, 0, W):
            base.alpha_composite(t, (int(x - w * 0.5 + dx), ground - h + 4))

    # 远层密（连成林相、少露天）→ 中层 → 近层疏（大树立在最前）
    for start, step, s_lo, s_hi, mix in ((20.0, 130.0, 0.36, 0.48, 0.55),
                                         (70.0, 205.0, 0.48, 0.60, 0.25),
                                         (190.0, 360.0, 0.60, 0.76, 0.08)):
        x = start
        while x < W:
            place(rng.choice(GROVE_KINDS), x, rng.uniform(s_lo, s_hi), mix,
                  rng.random() < 0.5)
            x += rng.uniform(step * 0.72, step * 1.28)
    # 底部灌木/草丛带
    p = wp.Pass(W, H)
    bush = [(74, 84, 44), (104, 96, 48), (150, 110, 52), (120, 62, 38), (58, 48, 30)]
    for _ in range(5200):
        bx = rng.uniform(0, W)
        by = ground - abs(rng.gauss(0.0, 34.0))
        wp.leaf_dab(p, rng, bx, by, rng.uniform(10.0, 24.0), rng.choice(bush))
    base = p.composite(base, blur=1.2)
    return to_linear(base)


def to_linear(img):
    """落盘前把 sRGB 值转成线性编码。本工程的着色管线不对贴图做 sRGB 解码（按原值当
    线性用、输出再转 sRGB）：走 StandardMaterial3D 的地面（草甸/土路）没法在着色器里
    补解码，只能在文件里预转，屏上才显示成画出来的颜色。alpha 不动；暗部加 ±0.5 级
    抖动防色带。自定义着色器（wall_stone / outskirt_sprite）在着色器里解码，不经此步。"""
    has_alpha = img.mode == "RGBA"
    arr = np.asarray(img.convert("RGBA") if has_alpha else img.convert("RGB"))
    arr = arr.astype(np.float32) / 255.0
    rgb = arr[..., :3]
    lin = np.where(rgb <= 0.04045, rgb / 12.92, ((rgb + 0.055) / 1.055) ** 2.4)
    lin += np.random.default_rng(SEED + 77).uniform(-0.5, 0.5, lin.shape) / 255.0
    out = arr.copy()
    out[..., :3] = lin
    mode = "RGBA" if has_alpha else "RGB"
    return Image.fromarray(np.clip(np.rint(out * 255.0), 0, 255).astype(np.uint8), mode)


def main():
    os.makedirs(OUT, exist_ok=True)
    want = set(sys.argv[1:]) or {"ashlar", "lancet", "meadow", "road", "tree", "edge", "grove"}
    # 城郊孤树成品（林带自己现画五种树，不读这些文件）
    if "tree" in want:
        for kind in ("maple", "violet", "gold"):
            name = "tree_%s.png" % kind
            print("[city_wall_paint] %s ..." % name)
            paint_tree(kind).save(os.path.join(OUT, name))
    jobs = {
        "ashlar": ("wall_ashlar.png", paint_ashlar, False),
        "lancet": ("wall_lancet.png", paint_lancet, False),
        "meadow": ("meadow_alb.png", paint_meadow, True),
        "road": ("road_dirt.png", paint_road, True),
        "edge": ("meadow_edge.png", paint_meadow_edge, False),    # 自带线性编码
        "grove": ("grove.png", paint_grove, False),                # 自带线性编码
    }
    for key, (name, fn, linearize) in jobs.items():
        if key not in want:
            continue
        print("[city_wall_paint] %s ..." % name)
        img = to_linear(fn()) if linearize else fn()
        img.save(os.path.join(OUT, name))


if __name__ == "__main__":
    main()
