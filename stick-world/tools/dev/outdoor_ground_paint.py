#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""outdoor_ground_paint.py —— 城外地面的程序化绘制工装（笔触工具复用 wild_paint）。

城外只有**地面**是画出来的：草甸与出城土路（创始人 2026-12-05：城外地面的质量可以）。
城外的树与城墙不是画出来的——树是 Blender 里 3D 建模的程序化树
（tools/blender_buildings/trees.py），城墙段是建筑管线的砌石墙段
（tools/blender_buildings/city_wall.py），都经 tests/dev/proto_hd2d/bake_outdoor.py 烘成卡。

参考：docs/设计/参考/野外与街景/（花海草甸）。只取造型语言与色板。

产物（res://modules/hd2d/assets/tex/proto_hd2d/wild/）：
    meadow_alb.png    2048x2048    花海草甸：宏观色团漂移 + 草丛笔触 + 花簇（1 张 = 64 格；线性编码）
    road_dirt.png     1024x256     出城土路：夯土 + 车辙 + 草侵软边（横向无缝，32x8 格；线性编码）

所有随机数固定种子，产物可复现。

用法：python stick-world/tools/dev/outdoor_ground_paint.py             # 全量
      python stick-world/tools/dev/outdoor_ground_paint.py meadow      # 只画指定项
"""
import math
import os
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


def to_linear(img):
    """落盘前把 sRGB 值转成线性编码。本工程的着色管线不对贴图做 sRGB 解码（按原值当
    线性用、输出再转 sRGB）：走 StandardMaterial3D 的地面（草甸/土路）没法在着色器里
    补解码，只能在文件里预转，屏上才显示成画出来的颜色。alpha 不动；暗部加 ±0.5 级
    抖动防色带。"""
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
    want = set(sys.argv[1:]) or {"meadow", "road"}
    jobs = {
        "meadow": ("meadow_alb.png", paint_meadow),
        "road": ("road_dirt.png", paint_road),
    }
    for key, (name, fn) in jobs.items():
        if key not in want:
            continue
        print("[outdoor_ground_paint] %s ..." % name)
        to_linear(fn()).save(os.path.join(OUT, name))


if __name__ == "__main__":
    main()
