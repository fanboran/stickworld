# -*- coding: utf-8 -*-
"""手绘 UI 贴图生成器 v2（a10_clean）—— 单一版本、九宫格平铺逐槽自检。

继承 gen_sketch_ui 最终设计（margin=10 / inset=1.5 / cos 周期噪声）。
a9_rescue 混批教训：所有槽位共用同一几何参数；生成后自动九宫格平铺模拟自检。
2026-09 审计整改（docs/设计/UI/10-审美审计-2026-09.md）：
- 边框三级：分隔线 16% / 面板描边 30% / 悬停 38%（16% 白描边在黑底静态近乎隐身）
- 面板黑场材质：中心块烘焙 2~3% 白噪点（纸感，中心块周期平铺无缝）
- wobble 面板档 1.1→1.8（0.95~1.1 在静态下读作"线画虚了"而非"手绘"）
- 新增 btn_primary_* 四槽：实底琥珀+深墨描边——14% 琥珀底在亮天空上不可见，
  主菜单「新游戏」等主行动点需要"琥珀只上底"的实体形态（§1.5 同纪律）

用法：python tools/dev/gen_sketch_ui_a10.py
产物：temp/a11_round/{slot}_f{i}.png + _preview_9slice.png
"""

from __future__ import annotations

import math
import os
import random

from PIL import Image, ImageDraw, ImageFont

SS = 4
TEX = 96
MARGIN = 10
INSET = 0.6
CORNER_R = 6.0
WOBBLE = 1.1
LINE_W = 2.6
FRAMES = 3
SEP_LEN = 64
SEP_TH = 12
TAU = math.tau

ROOT_DIR = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT_DIR = os.path.normpath(os.path.join(ROOT_DIR, "temp", "a11_round"))

def C(r, g, b, a=1.0):
    return (round(r * 255), round(g * 255), round(b * 255), round(a * 255))

WINDOW_BG = C(0.012, 0.014, 0.02, 0.88)
WINDOW_BG_LIGHT = C(0.02, 0.024, 0.034, 0.72)
GROOVE_BG = C(0.0, 0.0, 0.0, 0.45)
BORDER = C(1.0, 1.0, 1.0, 0.16)
BORDER_PANEL = C(1.0, 1.0, 1.0, 0.30)
BORDER_STRONG = C(1.0, 1.0, 1.0, 0.38)
ACCENT = C(0.95, 0.68, 0.25)
ACCENT_BG = C(0.95, 0.68, 0.25, 0.14)
DANGER = C(0.9, 0.34, 0.30)
DANGER_BG = C(0.9, 0.34, 0.30, 0.14)
BTN_BG = C(1.0, 1.0, 1.0, 0.07)
BTN_BG_HOVER = C(1.0, 1.0, 1.0, 0.10)
BTN_BG_PRESSED = C(1.0, 1.0, 1.0, 0.04)
BTN_BG_DISABLED = C(1.0, 1.0, 1.0, 0.03)
INK = C(0.05, 0.04, 0.03, 1.0)
NONE = (0, 0, 0, 0)

## 面板 wobble 档（审计：面板级 1.5~2.2，小件保持默认 1.1）
WOBBLE_PANEL = 1.8

RECIPES = {
    "panel":          {"bg": WINDOW_BG, "border": BORDER_PANEL, "wobble": WOBBLE_PANEL, "grain": True},
    "panel_light":    {"bg": WINDOW_BG_LIGHT, "border": BORDER_PANEL, "wobble": WOBBLE_PANEL, "grain": True},
    "groove":         {"bg": GROOVE_BG, "border": C(1, 1, 1, 0.05)},
    "groove_focus":   {"bg": GROOVE_BG, "border": ACCENT},
    "btn_normal":     {"bg": BTN_BG, "border": BORDER},
    "btn_hover":      {"bg": BTN_BG_HOVER, "border": BORDER_STRONG},
    "btn_pressed":    {"bg": BTN_BG_PRESSED, "border": ACCENT},
    "btn_disabled":   {"bg": BTN_BG_DISABLED, "border": C(1, 1, 1, 0.04)},
    "accent_normal":  {"bg": ACCENT_BG, "border": C(ACCENT[0], ACCENT[1], ACCENT[2], 190)},
    "accent_hover":   {"bg": C(ACCENT[0], ACCENT[1], ACCENT[2], 46), "border": ACCENT},
    "accent_pressed": {"bg": C(ACCENT[0], ACCENT[1], ACCENT[2], 20), "border": C(ACCENT[0], ACCENT[1], ACCENT[2], 150)},
    "btn_primary_normal":   {"bg": ACCENT, "border": INK},
    "btn_primary_hover":    {"bg": C(1.0, 0.76, 0.34), "border": INK},
    "btn_primary_pressed":  {"bg": C(0.80, 0.55, 0.18), "border": INK},
    "btn_primary_disabled": {"bg": C(0.95, 0.68, 0.25, 0.25), "border": C(0.05, 0.04, 0.03, 0.35)},
    "btn_ink_normal":   {"bg": C(0.95, 0.92, 0.84, 0.92), "border": INK},
    "btn_ink_hover":    {"bg": C(1.0, 0.97, 0.90, 0.95), "border": INK},
    "btn_ink_pressed":  {"bg": C(0.86, 0.82, 0.74, 0.92), "border": INK},
    "btn_ink_disabled": {"bg": C(0.90, 0.88, 0.82, 0.50), "border": C(0.05, 0.04, 0.03, 0.30)},
    "danger_normal":  {"bg": DANGER_BG, "border": C(DANGER[0], DANGER[1], DANGER[2], 180)},
    "danger_hover":   {"bg": C(DANGER[0], DANGER[1], DANGER[2], 46), "border": DANGER},
    "tab_selected":   {"bg": ACCENT_BG, "border": NONE, "underline": ACCENT},
    "tab_hover":      {"bg": BTN_BG, "border": NONE},
    "progress_bg":    {"bg": GROOVE_BG, "border": BORDER},
    "progress_fill":  {"bg": ACCENT, "border": C(0.0, 0.0, 0.0, 60)},
}

def cnoise(t: float, sd: float) -> float:
    return (math.cos(TAU * t + sd * 0.7) * 0.55
            + math.cos(TAU * 3.0 * t + sd * 1.9) * 0.30
            + math.cos(TAU * 7.0 * t + sd * 3.7) * 0.15)

def _rand(sd: float) -> float:
    v = math.sin(sd * 127.1 + 311.7) * 43758.5453
    return (v - math.floor(v)) - 0.5

def wobbly_path(size: float, seed: int, amp_px: float = WOBBLE) -> list:
    """圆角矩形 + boiling 扰动（原始圆角设计回归）。

    几何：四条直边贴贴图边缘（y/x = inset，留线宽出血），角弧圆心
    (inset+r, inset+r)，弧端点与直边端点精确同坐标衔接（margin10 重写版
    曾把圆心放角区角点导致衔接断裂——接缝竖线的根源）。
    噪声 cos 整数频率，t 映射在平铺带 [MARGIN, size-MARGIN] 上
    （含负值，cos 偶函数连续）→ TILE 平铺无缝无尖刺。
    amp_px：边缘扰动振幅（1x 像素），面板档由配方 wobble 键覆盖。
    """
    inset = INSET * SS
    r = CORNER_R * SS
    M = MARGIN * SS
    E = size - MARGIN * SS
    amp = amp_px * SS
    pts = []

    def h_edge(x0: float, x1: float, y_fixed: float, side: int) -> None:
        sd = seed * 0.3117 + side * 13.7
        n = 30
        for i in range(n + 1):
            t = i / n
            x = x0 + (x1 - x0) * t
            tn = (x - M) / (E - M)   # 噪声参数绑平铺带周期
            pts.append((x, y_fixed + cnoise(tn, sd) * amp))

    def v_edge(y0: float, y1: float, x_fixed: float, side: int) -> None:
        sd = seed * 0.7 + side * 7.3
        n = 26
        for i in range(n + 1):
            t = i / n
            y = y0 + (y1 - y0) * t
            tn = (y - M) / (E - M)
            pts.append((x_fixed + cnoise(tn, sd) * amp, y))

    def arc(cx: float, cy: float, a0: float, a1: float, side: int) -> None:
        sd = seed * 0.7 + side * 7.3
        for i in range(7):
            t = i / 7.0
            a = a0 + (a1 - a0) * t
            rr = r + _rand(sd + i * 3.1) * amp * 1.2
            pts.append((cx + math.cos(a) * rr, cy + math.sin(a) * rr))

    A = inset + r          # 直边起止（= 弧端点坐标）
    B = size - inset - r
    h_edge(A, B, inset, 2)                    # 顶边 y=inset
    arc(B, A, math.pi * 1.5, math.tau, 3)     # 右上角：端点 (B, inset)/(size-inset, A)
    v_edge(A, B, size - inset, 4)             # 右边 x=size-inset
    arc(B, B, 0.0, math.pi * 0.5, 5)          # 右下角
    h_edge(B, A, size - inset, 6)             # 底边
    arc(A, B, math.pi * 0.5, math.pi, 7)      # 左下角
    v_edge(B, A, inset, 0)                    # 左边 x=inset
    arc(A, A, math.pi, math.pi * 1.5, 1)      # 左上角：端点 (inset, A)/(A, inset)
    return pts

def _grain(img: Image.Image, frame: int) -> None:
    """面板黑场纸感噪点：中心块内平铺 0~12 级白噪（均值≈2.4% 亮度）。

    噪点砖尺寸 = 中心块（TEX-2*MARGIN）×SS——StyleBoxTexture 中心轴
    TILE 模式按中心块整块重复，砖对齐 = 平铺无缝；只进中心块不碰
    边带，接缝检测与边线不受扰动。
    """
    span = (TEX - 2 * MARGIN) * SS
    rng = random.Random(9000 + frame * 131)
    tile = Image.new("L", (span, span))
    tile.putdata([rng.randint(0, 12) for _ in range(span * span)])
    mask = Image.new("L", img.size, 0)
    mask.paste(tile, (MARGIN * SS, MARGIN * SS))
    white = Image.new("RGBA", img.size, (255, 255, 255, 255))
    white.putalpha(mask)
    img.alpha_composite(white)


def render_slot(recipe: dict, frame: int) -> Image.Image:
    size = TEX * SS
    img = Image.new("RGBA", (size, size), NONE)
    dr = ImageDraw.Draw(img)
    seed = 1000 + frame * 7717
    path = wobbly_path(size, seed, recipe.get("wobble", WOBBLE))
    bg = recipe.get("bg", NONE)
    if bg[3] > 0:
        dr.polygon(path, fill=bg)
    if recipe.get("grain"):
        _grain(img, frame)
    border = recipe.get("border", NONE)
    if border[3] > 0:
        dr.line(path + [path[0]], fill=border, width=round(LINE_W * SS), joint="curve")
    uline = recipe.get("underline")
    if uline is not None:
        M = MARGIN * SS
        y = size - M + 0.5 * SS
        sd = seed * 0.53
        line_pts = []
        for i in range(24):
            t = i / 24
            x = M + (size - M * 2) * t
            yy = y + cnoise(t, sd) * WOBBLE * SS * 1.4
            line_pts.append((x, yy))
        dr.line(line_pts, fill=uline, width=round(LINE_W * SS * 1.7), joint="curve")
    return img.resize((TEX, TEX), Image.LANCZOS)

def render_sep(vertical: bool, frame: int) -> Image.Image:
    w, h = (SEP_TH * SS, SEP_LEN * SS) if vertical else (SEP_LEN * SS, SEP_TH * SS)
    img = Image.new("RGBA", (w, h), NONE)
    dr = ImageDraw.Draw(img)
    seed = 2200 + frame * 911
    sd = seed * 0.77
    amp = WOBBLE * SS * 1.8
    pts = []
    for i in range(20):
        t = i / 20
        o = cnoise(t, sd) * amp
        if vertical:
            pts.append((w * 0.5 + o, h * (0.12 + 0.76 * t)))
        else:
            pts.append((w * (0.12 + 0.76 * t), h * 0.5 + o))
    dr.line(pts, fill=BORDER, width=round(LINE_W * SS * 0.85), joint="curve")
    return img.resize((SEP_TH if vertical else SEP_LEN,
                       SEP_LEN if vertical else SEP_TH), Image.LANCZOS)

def nine_slice_sim(src: Image.Image, out_w=280, out_h=64) -> Image.Image:
    """按 MARGIN 切九块拼装（边平铺、角固定、中心平铺），模拟 StyleBoxTexture TILE。"""
    s = src.load()
    out = Image.new("RGBA", (out_w, out_h), (18, 18, 24, 255))
    o = out.load()
    span = TEX - 2 * MARGIN
    for y in range(out_h):
        for x in range(out_w):
            if x < MARGIN:
                sx = x
            elif x >= out_w - MARGIN:
                sx = TEX - (out_w - x)
            elif y < MARGIN or y >= out_h - MARGIN:
                sx = MARGIN + (x - MARGIN) % span
            else:
                sx = MARGIN + (x - MARGIN) % span
            if y < MARGIN:
                sy = y
            elif y >= out_h - MARGIN:
                sy = TEX - (out_h - y)
            elif x < MARGIN or x >= out_w - MARGIN:
                sy = MARGIN + (y - MARGIN) % span
            else:
                sy = MARGIN + (y - MARGIN) % span
            o[x, y] = s[sx, sy]
    return out

def check_source_shape(img: Image.Image) -> int:
    """源图四边存在性：顶/底边线必须都在（对角线三角形类几何错直接拦截）。"""
    p = img.load()
    errs = 0
    for label, y_win in [("top", range(0, 12)), ("bottom", range(84, 96))]:
        found = 0
        for x in range(20, 76, 4):
            for y in y_win:
                r, g, b, a = p[x, y]
                if (r + g + b) / 3.0 * (a / 255.0) > 8:
                    found += 1
                    break
        if found < 10:
            errs += 1
    return errs


def check_tiling(img: Image.Image) -> int:
    """跨接缝不连续检测：只查平铺接缝坐标处（x = MARGIN + k*span）边线/底边界的
    y 跳变（>4px）。手绘波动 ±1.1px + 抗锯齿属正常，不算跳变。"""
    p = img.load()
    w = img.size[0]
    span = TEX - 2 * MARGIN
    seams = []
    x = MARGIN + span
    while x < w - MARGIN - 2:
        seams.append(x)
        x += span
    jumps = 0
    for sx in seams:
        # 缝左侧取 x-3..x-1 峰值，右侧取 x+1..x+3 峰值（跨缝对比）
        # 阈值 24：描边线亮度 ~76 必过；面板噪点 ≤12 忽略（2026-09 纸感噪点加入）
        ly, lv = _peak(p, sx - 3, sx - 1)
        ry, rv = _peak(p, sx + 1, sx + 3)
        if lv > 24 and rv > 24 and abs(ly - ry) > 4:
            jumps += 1
    return jumps


def _peak(p, x0, x1):
    best_y, best_v = -1, 0.0
    for x in range(x0, x1 + 1):
        for y in range(0, 18):
            r, g, b, a = p[x, y]
            lum = (r + g + b) / 3.0 * (a / 255.0)
            if lum > best_v:
                best_v, best_y = lum, y
    return best_y, best_v


def build_preview(slots: list) -> None:
    try:
        font = ImageFont.truetype("C:/Windows/Fonts/msyh.ttc", 13)
    except OSError:
        font = ImageFont.load_default()
    cell_w, cell_h, label_h = 280, 64, 20
    cols = 3
    rows = math.ceil(len(slots) / cols)
    out = Image.new("RGB", (cols * (cell_w + 12) + 12,
                            rows * (cell_h + label_h + 12) + 12), (24, 24, 30))
    dr = ImageDraw.Draw(out)
    for i, name in enumerate(slots):
        cx = 12 + (i % cols) * (cell_w + 12)
        cy = 12 + (i // cols) * (cell_h + label_h + 12)
        sim = nine_slice_sim(Image.open(os.path.join(OUT_DIR, name + "_f0.png")).convert("RGBA"))
        out.paste(sim.convert("RGB"), (cx, cy + label_h))
        dr.text((cx, cy + 2), name + "  9-slice 280x64", fill=(160, 160, 170), font=font)
    out.save(os.path.join(OUT_DIR, "_preview_9slice.png"))
    print("[a10] preview -> _preview_9slice.png")

def main() -> None:
    os.makedirs(OUT_DIR, exist_ok=True)
    count = 0
    for slot, recipe in RECIPES.items():
        for f in range(FRAMES):
            render_slot(recipe, f).save(os.path.join(OUT_DIR, "%s_f%d.png" % (slot, f)))
            count += 1
    for f in range(FRAMES):
        render_sep(False, f).save(os.path.join(OUT_DIR, "sep_h_f%d.png" % f))
        render_sep(True, f).save(os.path.join(OUT_DIR, "sep_v_f%d.png" % f))
        count += 2
    print("[a10] %d textures (MARGIN=%d, cos noise) -> %s" % (count, MARGIN, OUT_DIR))
    failures = []
    for slot in RECIPES:
        img = Image.open(os.path.join(OUT_DIR, slot + "_f0.png")).convert("RGBA")
        shape_errs = check_source_shape(img)
        jumps = check_tiling(nine_slice_sim(img))
        status = "OK" if jumps == 0 and shape_errs == 0 else "BAD(%d jumps,%d shape)" % (jumps, shape_errs)
        if jumps > 0 or shape_errs > 0:
            failures.append(slot)
        print("  [%6s] %s" % (status, slot))
    build_preview(list(RECIPES.keys()))
    if failures:
        raise SystemExit("[a10] FAILED slots: %s" % failures)
    print("[a10] ALL SLOTS TILING-CLEAN")

if __name__ == "__main__":
    main()
