#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""build_pbr_maps.py —— 从 Nano Banana 高清 PBR 源图生成乱石琢石族全套 PBR 贴图。

读取 `masonry_bake/src/limestone_pbr_albedo.png` 与 `bluestone_pbr_albedo.png`，
通过多尺度物理高度估计与缝隙检测生成工业级 PBR 四件套（albedo / normal / roughness / ao），
并按 `WIDTH_CLASSES`（3..21 m）无缝平铺导出到 `masonry_bake/out/`，供 Blender 建筑管线
`materials.MASONRY_TEX` 消费。

跑法::
    python3 tools/blender_buildings/masonry_bake/build_pbr_maps.py
"""

from __future__ import annotations

import os
import math
import numpy as np
from PIL import Image, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "src")
OUT = os.path.join(HERE, "out")

WIDTH_CLASSES = (3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 14, 16, 18, 21)
TILE_M = 2.45  # 纵向 1 张贴图 = 2.45 米（limestone 5 层 ≈ 49cm/层；bluestone 8 层 ≈ 31cm/层）
BASE_RES = 512  # 单 tile 基准分辨率（512×512 足以在 24px/格 烘卡下保留锐利微纹理）


def _make_seamless_tile(arr: np.ndarray, border: int = 24) -> np.ndarray:
    """对 1:1 贴图做轻微边缘循环融合，确保四边绝对无缝。"""
    h, w, c = arr.shape
    out = arr.copy()
    # 水平接缝平滑
    if border > 0:
        t = np.linspace(0.0, 1.0, border, dtype=np.float32)
        alpha = 0.5 - 0.5 * np.cos(np.pi * t)  # 0 -> 1
        left = out[:, :border, :]
        right = out[:, w - border:, :]
        # 用循环偏移的边缘均值消除微弱明度跳变
        mean_l = left.mean(axis=1, keepdims=True)
        mean_r = right.mean(axis=1, keepdims=True)
        diff = (mean_r - mean_l) * 0.5
        ramp_x = np.linspace(-1.0, 1.0, w, dtype=np.float32)[None, :, None]
        out = np.clip(out - diff * ramp_x * 0.6, 0.0, 1.0)
        # 边缘 8px 软混合
        b = min(8, border)
        a = np.linspace(0.0, 0.5, b, dtype=np.float32)[None, :, None]
        l_strip = out[:, :b, :].copy()
        r_strip = out[:, w - b:, :].copy()
        out[:, :b, :] = l_strip * (1.0 - a[:, ::-1, :]) + r_strip * a[:, ::-1, :]
        out[:, w - b:, :] = r_strip * (1.0 - a) + l_strip * a
        # 垂直接缝平滑
        mean_t = out[:border, :, :].mean(axis=0, keepdims=True)
        mean_b = out[h - border:, :, :].mean(axis=0, keepdims=True)
        diff_y = (mean_b - mean_t) * 0.5
        ramp_y = np.linspace(-1.0, 1.0, h, dtype=np.float32)[:, None, None]
        out = np.clip(out - diff_y * ramp_y * 0.6, 0.0, 1.0)
        t_strip = out[:b, :, :].copy()
        b_strip = out[h - b:, :, :].copy()
        ay = np.linspace(0.0, 0.5, b, dtype=np.float32)[:, None, None]
        out[:b, :, :] = t_strip * (1.0 - ay[::-1, :, :]) + b_strip * ay[::-1, :, :]
        out[h - b:, :, :] = b_strip * (1.0 - ay) + t_strip * ay
    return np.clip(out, 0.0, 1.0)


def _blur_periodic(img_f: np.ndarray, radius: float) -> np.ndarray:
    """周期边界高斯模糊（防止法线/AO 在贴图边缘断层）。"""
    h, w = img_f.shape
    pad = max(4, int(math.ceil(radius * 3.0)))
    padded = np.pad(img_f, ((pad, pad), (pad, pad)), mode="wrap")
    pil = Image.fromarray(np.clip(padded * 255.0, 0, 255).astype(np.uint8), mode="L")
    pil = pil.filter(ImageFilter.GaussianBlur(radius=radius))
    res = np.asarray(pil, dtype=np.float32) / 255.0
    return res[pad:pad + h, pad:pad + w]


def _derive_pbr_maps(albedo_f: np.ndarray, is_bluestone: bool = False):
    """从平坦漫反射 albedo 生成配套 Normal / Roughness / AO。"""
    lum = (0.299 * albedo_f[:, :, 0]
           + 0.587 * albedo_f[:, :, 1]
           + 0.114 * albedo_f[:, :, 2])
    # 局部对比度分离灰缝与石面：灰缝比局部均值更暗
    local_mean = _blur_periodic(lum, 18.0)
    rel = lum - local_mean
    # 灰缝掩码（1 = 灰缝，0 = 石面）
    seam_thresh = -0.055 if is_bluestone else -0.075
    seam = np.clip((seam_thresh - rel) / 0.10, 0.0, 1.0)
    seam_soft = _blur_periodic(seam, 2.2)

    # 1. 高度场：石面微起伏 + 倒角边缘 + 深灰缝
    fine = lum - _blur_periodic(lum, 2.5)
    med = _blur_periodic(lum, 2.0) - _blur_periodic(lum, 9.0)
    height = np.clip(0.75 - 0.55 * seam_soft + 0.35 * med + 0.45 * fine, 0.0, 1.0)
    height_smooth = _blur_periodic(height, 1.0)

    # 2. 切线空间法线（OpenGL +Y 朝上，周期差分）
    dx = (np.roll(height_smooth, -1, axis=1) - np.roll(height_smooth, 1, axis=1)) * 0.5
    dy = (np.roll(height_smooth, -1, axis=0) - np.roll(height_smooth, 1, axis=0)) * 0.5
    # 叠加细微岩石颗粒法线
    dx_f = (np.roll(lum, -1, axis=1) - np.roll(lum, 1, axis=1)) * 0.5
    dy_f = (np.roll(lum, -1, axis=0) - np.roll(lum, 1, axis=0)) * 0.5
    strength = 4.2 if not is_bluestone else 4.8
    nx = -(dx * strength + dx_f * 1.4)
    ny = (dy * strength + dy_f * 1.4)  # OpenGL +Y up
    nz = np.ones_like(nx)
    inv_len = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz + 1e-8)
    nrm = np.stack([nx * inv_len * 0.5 + 0.5,
                    ny * inv_len * 0.5 + 0.5,
                    nz * inv_len * 0.5 + 0.5], axis=-1)

    # 3. AO：灰缝压暗 + 石块边缘柔光遮蔽
    seam_wide = _blur_periodic(seam, 5.0)
    ao = np.clip(1.0 - 0.48 * seam_soft - 0.22 * seam_wide, 0.28, 1.0)

    # 4. Roughness：石面 0.78~0.88，灰缝 0.95（干涩砂浆）
    base_r = 0.80 if is_bluestone else 0.84
    rough = np.clip(base_r + 0.14 * seam_soft - 0.10 * fine, 0.68, 0.98)

    return (
        Image.fromarray(np.clip(albedo_f * 255.0, 0, 255).astype(np.uint8), mode="RGB"),
        Image.fromarray(np.clip(nrm * 255.0, 0, 255).astype(np.uint8), mode="RGB"),
        Image.fromarray(np.clip(rough * 255.0, 0, 255).astype(np.uint8), mode="L"),
        Image.fromarray(np.clip(ao * 255.0, 0, 255).astype(np.uint8), mode="L"),
    )


def _tile_for_width(img: Image.Image, width_m: int, height_px: int = BASE_RES) -> Image.Image:
    """将 1:1 基准贴图横向整数/近整数无缝平铺到块宽档对应的长宽比。"""
    # 保持石块物理比例不拉伸：水平重复次数 = round(width_m / TILE_M)，最少 1 次
    reps = max(1, int(round(width_m / TILE_M)))
    # 降低超大宽档的内存占用：w<=8 用 512 高，w>8 用 384 高
    h = height_px if width_m <= 8 else 384
    tile = img.resize((h, h), Image.Resampling.LANCZOS)
    canvas = Image.new(img.mode, (h * reps, h))
    for i in range(reps):
        canvas.paste(tile, (i * h, 0))
    return canvas


def build_all() -> None:
    os.makedirs(OUT, exist_ok=True)
    specs = [
        ("limestone", os.path.join(SRC, "limestone_pbr_albedo.png"), False),
        ("bluestone", os.path.join(SRC, "bluestone_pbr_albedo.png"), True),
    ]
    for name, src_path, is_blue in specs:
        if not os.path.isfile(src_path):
            raise FileNotFoundError("Missing PBR source image: %s" % src_path)
        im = Image.open(src_path).convert("RGB").resize(
            (BASE_RES, BASE_RES), Image.Resampling.LANCZOS
        )
        arr = np.asarray(im, dtype=np.float32) / 255.0
        arr = _make_seamless_tile(arr)
        alb, nrm, rgh, ao = _derive_pbr_maps(arr, is_bluestone=is_blue)
        for cls in WIDTH_CLASSES:
            pre = os.path.join(OUT, "%s_w%d_" % (name, cls))
            _tile_for_width(alb, cls).save(pre + "albedo.png", optimize=True)
            _tile_for_width(nrm, cls).save(pre + "normal.png", optimize=True)
            _tile_for_width(rgh, cls).save(pre + "roughness.png", optimize=True)
            _tile_for_width(ao, cls).save(pre + "ao.png", optimize=True)
        print("[build_pbr_maps] %s: %d width classes x 4 PBR maps written to %s"
              % (name, len(WIDTH_CLASSES), OUT))


if __name__ == "__main__":
    build_all()
