#!/usr/bin/env python3
"""王国旗帜图集烘焙器（tools/worldgen/style/）。

十大王国/势力的旗帜、徽记、主辅色的唯一真相源是
stick-world/modules/world_map/data/kingdoms.json；本脚本把表里每行画成一面旗
（旗形 × 色带 × 徽记母题 × 配色），拼成图集 kingdom_flags.png，运行时
MapStyleKingdoms 按格取用（格序 = 表里 kingdoms 的数组序）。改表重跑即可，无手绘资产。

观感口径：平涂色块 + 墨线描边（与风格化世界底图的海岸墨线同色），4 倍超采样后缩小抗锯齿。

用法：
  python style/flag_bake.py                       # 画图集 + 回填表里的派生锚点
  python style/flag_bake.py --data-root <dir>     # 群系标签在别的 worldgen/output 下时指过去
锚点：无领地的行会（regions 为空、带 anchor_from_biome）取该群系最密处的格中心，
写回表的 anchor_2048（[x, y]，2048 级）；缺群系标签时告警并保留表里的现值。
"""
import argparse
import json
import math
import os

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
REPO_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(HERE)))
DEFAULT_ROOT = os.path.join("F:/VSCode/stickworld", "tools", "worldgen", "output")
TABLE_PATH = os.path.join(REPO_ROOT, "stick-world", "modules", "world_map", "data", "kingdoms.json")
## 描边墨色的回退值（正常从王国表的 ink 读，与 style_bake.py 的 coast.ink 同色——两面系统一张图上不打架）
INK = "#1F3347"
## 超采样倍数
SS = 4


def hex_rgb(h):
    return tuple(int(h[i:i + 2], 16) for i in (1, 3, 5))


# ══════════════════════════ 派生锚点 ══════════════════════════

def fill_anchors(table, data_root):
    """无领地王国的锚点 = 其群系标签最密处的 128 像素格中心（2048 级 [x, y]）。"""
    need = [k for k in table["kingdoms"] if k.get("anchor_from_biome") is not None]
    if not need:
        return
    path = os.path.join(data_root, "biome_labels_2048.npy")
    if not os.path.isfile(path):
        print("警告：缺 %s，未回填锚点（保留表里现值）" % path, flush=True)
        return
    labels = np.load(path)
    n = labels.shape[0]
    cell = 32
    for k in need:
        m = (labels == int(k["anchor_from_biome"])).astype(np.float32)
        grid = m.reshape(n // cell, cell, n // cell, cell).mean(axis=(1, 3))
        # 4×4 格（128 像素窗）滑窗和：积分图
        acc = np.pad(grid, ((1, 0), (1, 0))).cumsum(0).cumsum(1)
        win = acc[4:, 4:] - acc[:-4, 4:] - acc[4:, :-4] + acc[:-4, :-4]
        r, c = np.unravel_index(int(win.argmax()), win.shape)
        k["anchor_2048"] = [int((c + 2) * cell), int((r + 2) * cell)]


# ══════════════════════════ 旗面 ══════════════════════════

def body_polygon(shape, w, h):
    """旗身轮廓（图格坐标）。三种旗形：长方 / 燕尾 / 尖角三角旗"""
    if shape == "rectangle":
        return [(0, 0), (w, 0), (w, h), (0, h)]
    if shape == "swallowtail":
        return [(0, 0), (w, 0), (w * 0.64, h * 0.5), (w, h), (0, h)]
    if shape == "pointed":
        return [(0, 0), (w, h * 0.5), (0, h)]
    raise SystemExit("未知旗形 %s" % shape)


def emblem_center(shape, band, w, h):
    """徽记中心：尖角三角旗的重心偏左；带底色带的旗把徽记抬到底带之上（同色相接会糊成一片）"""
    x = w * 0.30 if shape == "pointed" else w * 0.45
    return (x, h * (0.40 if band == "pale" else 0.5))


def draw_band(d, band, w, h, col):
    """辅色色带（之后整体按旗身裁切）"""
    if band == "pale":
        d.rectangle([0, h * 0.68, w, h], fill=col)
    elif band == "top":
        d.rectangle([0, 0, w, h * 0.30], fill=col)
    elif band == "waves":
        top = [(x, h * (0.66 + 0.05 * math.sin(x / w * 6.0 * math.pi))) for x in range(0, int(w) + 4, 4)]
        d.polygon(top + [(w, h), (0, h)], fill=col)
    elif band == "chevron":
        low, edge, thick = h * 0.30, h * 0.66, h * 0.24   # 中央折点 / 两端下缘 / 带厚
        d.polygon([(0, edge), (w * 0.5, low), (w, edge), (w, edge + thick), (w * 0.5, low + thick), (0, edge + thick)],
                  fill=col)
    elif band == "dune":
        # 两道沙丘的弧顶
        d.ellipse([-w * 0.3, h * 0.52, w * 0.6, h * 1.4], fill=col)
        d.ellipse([w * 0.35, h * 0.64, w * 1.25, h * 1.5], fill=col)
    elif band != "none":
        raise SystemExit("未知色带 %s" % band)


def draw_emblem(layer, emblem, cx, cy, r, main, alt, ink_rgb):
    """徽记母题：画在独立图层上（坐标 = 中心 + 单位向量 × r）。母题全部是游戏内元素 /
    自然物，不用狮子鹰十字一类现成纹章图案（口径见 docs/设计/系统/11-构筑谱系系统.md）。"""
    d = ImageDraw.Draw(layer)
    P = lambda pts: [(cx + x * r, cy + y * r) for x, y in pts]

    def poly(pts, col):
        d.polygon(P(pts), fill=col)

    def disc(x, y, rr, col):
        d.ellipse([cx + (x - rr) * r, cy + (y - rr) * r, cx + (x + rr) * r, cy + (y + rr) * r], fill=col)

    def line(pts, wid, col):
        d.line(P(pts), fill=col, width=max(1, int(wid * r)), joint="curve")

    def star4(x, y, s, col):
        t = s * 0.32
        poly([(x, y - s), (x + t, y - t), (x + s, y), (x + t, y + t), (x, y + s), (x - t, y + t), (x - s, y), (x - t, y - t)], col)

    if emblem == "ring_cities":
        disc(0, 0, 0.74, main)
        disc(0, 0, 0.48, (0, 0, 0, 0))
        for k in range(8):
            a = math.radians(45 * k - 90)
            px, py = math.cos(a) * 0.84, math.sin(a) * 0.84
            s = 0.17
            poly([(px - s, py - s), (px + s, py - s), (px + s, py + s), (px - s, py + s)], main)
    elif emblem == "flame":
        poly([(-0.98, 0.96), (-0.44, 0.46), (0.44, 0.46), (0.98, 0.96)], ink_rgb)                   # 火山口
        poly([(-0.26, 0.50), (-0.50, 0.02), (-0.28, -0.34), (-0.10, -0.94), (0.12, -0.42),
              (0.42, -0.66), (0.50, -0.14), (0.28, 0.50)], main)                                    # 外焰
        poly([(-0.08, 0.50), (-0.18, 0.14), (-0.02, -0.22), (0.20, 0.10), (0.14, 0.50)], alt)      # 焰心
    elif emblem == "sail":
        poly([(-0.92, 0.40), (0.92, 0.40), (0.60, 0.80), (-0.60, 0.80)], main)                       # 船身
        line([(0, 0.40), (0, -0.86)], 0.10, main)                                                    # 桅杆
        poly([(0.09, -0.82), (0.84, 0.28), (0.09, 0.28)], main)                                      # 主帆
        poly([(-0.09, -0.60), (-0.66, 0.28), (-0.09, 0.28)], main)                                   # 前帆
    elif emblem == "peak":
        poly([(-1.0, 0.86), (-0.34, -0.46), (0.14, 0.86)], alt)                                       # 后峰
        poly([(-0.34, 0.86), (0.26, -0.90), (0.98, 0.86)], main)                                      # 主峰
        # 雪帽：主峰顶部 + 锯齿下缘（主峰两腰上的等高点 x = 0.26 ± 0.72 × 0.28）
        poly([(0.26, -0.90), (0.46, -0.34), (0.37, -0.46), (0.29, -0.34), (0.20, -0.46), (0.06, -0.34)], alt)
    elif emblem == "snowstar":
        for k in range(6):
            a = math.radians(60 * k - 90)
            ux, uy = math.cos(a), math.sin(a)
            line([(0, 0), (ux * 0.96, uy * 0.96)], 0.14, main)
            for side in (-1, 1):
                b = a + side * math.radians(60)
                line([(ux * 0.62, uy * 0.62),
                      (ux * 0.62 + math.cos(b) * 0.30, uy * 0.62 + math.sin(b) * 0.30)], 0.12, main)
        disc(0, 0, 0.17, main)
    elif emblem == "sun_dune":
        disc(0.04, -0.22, 0.38, main)
        for k in range(8):
            a = math.radians(45 * k)
            line([(0.04 + math.cos(a) * 0.52, -0.22 + math.sin(a) * 0.52),
                  (0.04 + math.cos(a) * 0.84, -0.22 + math.sin(a) * 0.84)], 0.12, main)
    elif emblem == "leaves":
        base = (0.0, 0.92)
        for ang_deg, length in ((-90, 1.72), (-142, 1.42), (-38, 1.42)):
            a = math.radians(ang_deg)
            ux, uy, length = math.cos(a), math.sin(a), length * 0.5
            left, right = [], []
            for i in range(13):
                t = i / 12.0
                cxp, cyp = base[0] + ux * length * 2 * t, base[1] + uy * length * 2 * t
                half = 0.30 * math.sin(math.pi * t)
                left.append((cxp - uy * half, cyp + ux * half))
                right.append((cxp + uy * half, cyp - ux * half))
            poly(left + right[::-1], main)
            line([base, (base[0] + ux * length * 1.7, base[1] + uy * length * 1.7)], 0.07, alt)
    elif emblem == "wheat":
        line([(0, 0.98), (0, -0.62)], 0.10, main)
        for k in range(4):
            y = -0.66 + k * 0.34
            for side in (-1, 1):
                x = side * 0.27
                poly([(x - 0.14, y + 0.17), (x - 0.17, y - 0.15), (x + 0.14, y - 0.17), (x + 0.17, y + 0.15)], main)
                line([(x, y - 0.14), (x + side * 0.22, y - 0.50)], 0.06, main)                      # 芒
    elif emblem == "tent_wind":
        poly([(-0.96, 0.84), (-0.16, -0.86), (0.64, 0.84)], main)                                    # 帐篷
        poly([(-0.16, 0.84), (-0.16, 0.06), (0.26, 0.84)], ink_rgb)                               # 门帘
        for y, x0 in ((-0.52, 0.50), (-0.12, 0.66)):
            line([(x0, y), (1.16, y)], 0.13, main)
            line([(1.16, y), (1.30, y - 0.16)], 0.13, main)                                          # 风线卷梢
    elif emblem == "drop_star":
        poly([(0, -0.96), (0.54, -0.04), (0.40, 0.56), (-0.40, 0.56), (-0.54, -0.04)], main)
        disc(0, 0.18, 0.56, main)
        star4(0.62, -0.60, 0.34, alt)
    else:
        raise SystemExit("未知徽记 %s" % emblem)


def render_flag(k, cell, ink_hex=INK):
    """一面旗（RGBA，图格尺寸）"""
    w, h = cell[0] * SS, cell[1] * SS
    primary, secondary = hex_rgb(k["primary"]) + (255,), hex_rgb(k["secondary"]) + (255,)
    ink = hex_rgb(ink_hex) + (255,)
    outline = 3 * SS

    field = Image.new("RGBA", (w, h), primary)
    draw_band(ImageDraw.Draw(field), k["band"], w, h, secondary)

    emb = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    cx, cy = emblem_center(k["shape"], k["band"], w, h)
    draw_emblem(emb, k["emblem"], cx, cy, h * 0.26, secondary, primary, ink)
    emb_a = emb.getchannel("A")
    emb_outline = emb_a.filter(ImageFilter.MaxFilter(2 * outline + 1))

    body = Image.new("L", (w, h), 0)
    ImageDraw.Draw(body).polygon(body_polygon(k["shape"], w, h), fill=255)
    body_outline = body.filter(ImageFilter.MaxFilter(2 * outline + 1))

    out = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    out.paste(ink, (0, 0), body_outline)       # 旗身描边（在外）
    out.paste(field, (0, 0), body)
    out.paste(ink, (0, 0), emb_outline)        # 徽记描边
    out.paste(emb, (0, 0), emb_a)
    # 徽记连同描边不得越出旗身
    out.paste((0, 0, 0, 0), (0, 0), Image.eval(body, lambda v: 255 - v))
    return out.resize(cell, Image.LANCZOS)


def bake_atlas(table):
    atlas = table["atlas"]
    cell = tuple(atlas["cell"])
    cols = int(atlas["columns"])
    ks = table["kingdoms"]
    rows = (len(ks) + cols - 1) // cols
    sheet = Image.new("RGBA", (cell[0] * cols, cell[1] * rows), (0, 0, 0, 0))
    for i, k in enumerate(ks):
        sheet.paste(render_flag(k, cell, str(table.get("ink", INK))), ((i % cols) * cell[0], (i // cols) * cell[1]))
    rel = atlas["file"].replace("res://", "")
    path = os.path.join(REPO_ROOT, "stick-world", rel)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    sheet.save(path, optimize=True)
    return path, sheet.size


def main():
    ap = argparse.ArgumentParser(description="王国旗帜图集烘焙器")
    ap.add_argument("--data-root", default=DEFAULT_ROOT, help="worldgen/output 目录（只读；回填锚点用群系标签）")
    ap.add_argument("--table", default=TABLE_PATH, help="王国表（默认 = 运行时真相源）")
    args = ap.parse_args()
    with open(args.table, encoding="utf-8") as f:
        table = json.load(f)
    fill_anchors(table, args.data_root)
    with open(args.table, "w", encoding="utf-8", newline="\n") as f:
        json.dump(table, f, ensure_ascii=False, indent=2)
        f.write("\n")
    path, size = bake_atlas(table)
    print("旗帜图集 → %s（%d 面，%dx%d）" % (path, len(table["kingdoms"]), size[0], size[1]))


if __name__ == "__main__":
    main()
