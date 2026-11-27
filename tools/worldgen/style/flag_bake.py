#!/usr/bin/env python3
"""王国旗帜图集烘焙器（tools/worldgen/style/）。

十大王国/势力的旗帜、徽记、主辅色的唯一真相源是
stick-world/modules/world_map/data/kingdoms.json；本脚本把表里每行画成一面旗
（旗形 shape × 分格 band × 徽记 emblem × 主辅色），拼成图集 kingdom_flags.png，运行时
MapStyleKingdoms 按 atlas.cell / atlas.columns 取格（格序 = 表里 kingdoms 的数组序；
格子尺寸与排列是运行时契约，不要改）。改表重跑即可，无手绘资产。

纹章语法（一行 = 一面旗，2~3 个要素：主色块 + 分色 + 偏置的徽记）：
  shape  旗身轮廓：rectangle 长方 / swallowtail 燕尾 / doubletail 双燕尾 / pointed 尖角三角
  band   分格（辅色落在旗面的哪一块；'+' 组合，按序叠画）：
         cross 偏旗杆十字 · chevron 山形带 · waves 浪底 · dune 横分带沙丘托 · bend 斜分 ·
         pale 旗杆竖带 · pale_fly 竖分（辅色在旗尾侧）· chief 旗顶带 · canton 旗角方 ·
         roundel 圆徽（徽记画进圆徽里、取主色）· bordure 边框 · none 不分格
  emblem 徽记母题（见 EMBLEMS）：落在「分格让出来的那一块」上，一律偏置不居中

画法 = 手绘墨线：
  · 路径扰动——轮廓与分色线沿法向做小幅扰动（与游戏 UI 的 SketchDraw.wobble 同一公式
    sin(i*127.1 + seed*0.3117) * 43758.5453 取小数减 0.5），角点只挪一次不被磨圆；
  · 马克笔笔画——宽度沿线缓变的实心折线带 + 逐点圆片（圆头圆角）；
  · 填色与描边取同一条扰动路径（Path）——颜色永远压不出墨线，露出来的线宽不匀就是手涂感；
  · 旗面叠一层极淡的布纹（纯平涂 = 塑料感）。
徽记按纹章画法：左右对称（写半边、镜像另一半），由外到内 2~3 层（填色 / 墨线轮廓 /
内层线与排线）。母题全部是游戏内元素 / 自然物，不用狮子鹰十字一类现成纹章图案
（口径见 docs/设计/系统/11-构筑谱系系统.md）。4 倍超采样后缩小抗锯齿。

用法：
  python style/flag_bake.py                       # 画图集 + 回填表里的派生锚点
  python style/flag_bake.py --preview <png>       # 另存一张 4 倍放大的图集（自检看局部用）
  python style/flag_bake.py --data-root <dir>     # 群系标签在别的 worldgen/output 下时指过去
锚点：无领地的行会（regions 为空、带 anchor_from_biome）取该群系最密处的格中心，
写回表的 anchor_2048（[x, y]，2048 级）；缺群系标签时告警并保留表里的现值。
"""
import argparse
import json
import math
import os
import zlib

import numpy as np
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
REPO_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(HERE)))
DEFAULT_ROOT = os.path.join("F:/VSCode/stickworld", "tools", "worldgen", "output")
TABLE_PATH = os.path.join(REPO_ROOT, "stick-world", "modules", "world_map", "data", "kingdoms.json")
## 描边墨色的回退值（正常从王国表的 ink 读，与 style_bake.py 的 coast.ink 同色——两面系统一张图上不打架）
INK = "#1F3347"
## 超采样倍数
SS = 4

## ── 墨线规格（图格像素）。运行时整格画到 44 像素宽 ≈ 图格的 0.34 倍：外轮廓落在 1.2 像素上下，
## 与 UI 手绘描边（SketchDraw.OUTLINE_WIDTH 1.6）同一档的马克笔粗线
OUTLINE_W = 3.6    ## 旗身外轮廓
DIV_W = 2.8        ## 分色线 / 圆徽 / 旗角方
FINE_W = 1.2       ## 圆徽内圈细环
## ── 扰动：低频（每 WOBBLE_SEG 一段，同 UI 的 SEG_LEN）+ 高频（逐点小抖）。UI 是 0.95 像素 / 18 像素一段，
## 按运行时 0.34 倍折算到图格；细线的扰动按线宽同比收小，免得短线被扭出形
WOBBLE_AMP = 2.0
WOBBLE_SEG = 44.0
JITTER_AMP = 0.5
JITTER_SEG = 6.0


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


# ══════════════════════════ 手绘墨线：路径扰动 + 马克笔笔画 ══════════════════════════

def wobble(i, seed):
    """SketchDraw.wobble 同公式：-0.5~0.5 的确定性伪噪声（同一条路径永远同一个抖法，重烘不漂）"""
    v = math.sin(i * 127.1 + seed * 0.3117) * 43758.5453
    return v - math.floor(v) - 0.5


def _walk(pts, closed, fine):
    """沿路径等距取样（角点必取）。返回 (取样列, v)：取样列 = [(x, y, s)]，s = 自起点累加的弧长；
    v[i] = 原第 i 个顶点落在取样列里的下标"""
    n = len(pts)
    out, v, s = [], [], 0.0
    for i in range(n if closed else n - 1):
        ax, ay = pts[i]
        bx, by = pts[(i + 1) % n]
        seg = math.hypot(bx - ax, by - ay)
        v.append(len(out))
        k = max(1, int(round(seg / fine)))
        for j in range(k):
            t = j / k
            out.append((ax + (bx - ax) * t, ay + (by - ay) * t, s + seg * t))
        s += seg
    if not closed:
        out.append((pts[-1][0], pts[-1][1], s))
        v.append(len(out) - 1)
    return out, v


def _perturb(w, seed, closed, amp_scale, jit_scale):
    """取样列沿法向小幅扰动：低频段（按弧长取噪声）+ 逐点高频抖。角点处法向取两邻边的角平分方向、
    只挪一次——角还是角，不会被撕开或磨圆。amp_scale / jit_scale < 1 是给细线用的减幅"""
    m = len(w)
    if m < 2:
        return [(p[0], p[1]) for p in w]
    seg = WOBBLE_SEG * SS
    out = []
    for j in range(m):
        x, y, s = w[j]
        if closed:
            p0, p1 = w[(j - 1) % m], w[(j + 1) % m]
        else:
            p0, p1 = w[max(j - 1, 0)], w[min(j + 1, m - 1)]
        tx, ty = p1[0] - p0[0], p1[1] - p0[1]
        n = math.hypot(tx, ty) or 1.0
        o = (amp_scale * WOBBLE_AMP * wobble(int(s / seg), seed)
             + jit_scale * JITTER_AMP * wobble(j, seed + 101)) * SS
        out.append((x - ty / n * o, y + tx / n * o))
    return out


class Path:
    """扰动过的一条路径：pts = 密集点列（画布坐标），v = 原顶点在 pts 里的下标。
    填色与描边取同一条 Path——描边可以只取「原顶点 a → b」的那一段，颜色永远压不出线"""

    def __init__(self, pts, v, closed):
        self.pts, self.v, self.closed = pts, v, closed

    def arc(self, a, b):
        """原顶点 a → b 的一段点列（沿路径方向；a 在 b 之后时倒着取）"""
        ia, ib = self.v[a], self.v[b]
        if ia <= ib:
            return self.pts[ia:ib + 1]
        return self.pts[ib:ia + 1][::-1]


def _grain(w, h, seed):
    """布纹：极淡的低频明暗（纯平涂 = 塑料感）。运行时缩到 44 像素宽时被平均掉，只在放大看时给材质"""
    rng = np.random.default_rng(seed + 4242)

    def blob(nx, ny):
        a = np.asarray(Image.fromarray(rng.standard_normal((ny, nx)).astype(np.float32), "F")
                       .resize((w, h), Image.BICUBIC), dtype=np.float32)
        return a / (a.std() + 1e-6)

    return (0.012 * blob(4, 3) + 0.010 * blob(12, 8) + 0.008 * blob(56, 38))[..., None]


class Canvas:
    """一面旗的画布（超采样坐标）。填色与墨线都走「掩膜 → 合成」，所以谁后画谁在上（帆船压住浪线、
    日轮被沙丘挡住下半，都靠这个次序）；填色乘布纹，墨线不乘——线要实。"""

    def __init__(self, w, h, seed, ink):
        self.w, self.h, self.seed, self.ink = w, h, seed, ink
        self.rgb = np.zeros((h, w, 3), np.float32)
        self.grain = _grain(w, h, seed)
        self.n = 0

    def _key(self):
        self.n += 1
        return self.seed + self.n * 37

    def _composite(self, mask, col, textured):
        m = (np.asarray(mask, dtype=np.float32) / 255.0)[..., None]
        c = np.array(col, np.float32)
        if textured:
            c = c[None, None, :] * (1.0 + self.grain)
        self.rgb = self.rgb * (1.0 - m) + np.clip(c, 0.0, 255.0) * m

    def path(self, pts, closed, amp_scale=1.0, jit_scale=1.0):
        """把一条折线扰动成手绘路径（噪声键取自画布的流水号）"""
        w, v = _walk([(float(x), float(y)) for x, y in pts], closed, JITTER_SEG * SS)
        return Path(_perturb(w, self._key(), closed, amp_scale, jit_scale), v, closed)

    def paint(self, path, col):
        """填一个路径围住的区域，返回同一条路径（接着描边用）"""
        mask = Image.new("L", (self.w, self.h), 0)
        ImageDraw.Draw(mask).polygon(path.pts, fill=255)
        self._composite(mask, col, True)
        return path

    def stroke(self, pts, width, col, closed=False, textured=False):
        """马克笔笔画：按已扰动好的点列描粗——宽度沿线缓变的实心折线带 + 逐点圆片（圆头圆角，
        同 SketchDraw._stroke）。返回笔画的掩膜"""
        n = len(pts)
        mask = Image.new("L", (self.w, self.h), 0)
        d = ImageDraw.Draw(mask)
        sd = self.seed + 77
        hw = [width * 0.5 * (1.0 + 0.18 * wobble(i // 4 + 3, sd)) for i in range(n)]
        for i in range(n if closed else n - 1):
            (x0, y0), (x1, y1) = pts[i], pts[(i + 1) % n]
            dx, dy = x1 - x0, y1 - y0
            seg = math.hypot(dx, dy) or 1.0
            nx, ny = -dy / seg, dx / seg
            a, b = hw[i], hw[(i + 1) % n]
            d.polygon([(x0 + nx * a, y0 + ny * a), (x1 + nx * b, y1 + ny * b),
                       (x1 - nx * b, y1 - ny * b), (x0 - nx * a, y0 - ny * a)], fill=255)
        pad = width + 2.0
        for (x, y), a in zip(pts, hw):
            if -pad < x < self.w + pad and -pad < y < self.h + pad:
                d.ellipse([x - a, y - a, x + a, y + a], fill=255)
        self._composite(mask, col, textured)
        return mask

    def line(self, pts, width, col, closed=False, textured=False):
        """独立的一笔（不依附任何填色形）：自己扰动再描；细线按线宽同比收小扰动"""
        k = min(1.0, max(0.45, width / (DIV_W * SS)))
        return self.stroke(self.path(pts, closed, k, k).pts, width, col, closed, textured)


def smooth(pts, closed=False, n=6):
    """Catmull-Rom 样条过控制点：有机轮廓（焰 / 叶 / 水滴 / 船身 / 浪）。首尾就是控制点本身——
    分几段拼时接点保持尖锐（焰的舌尖与谷底、叶尖就是尖的）"""
    p = list(pts)
    m = len(p)
    if m < 3:
        return p
    segs = m if closed else m - 1

    def at(i):
        return p[i % m] if closed else p[max(0, min(m - 1, i))]

    out = []
    for i in range(segs):
        p0, p1, p2, p3 = at(i - 1), at(i), at(i + 1), at(i + 2)
        for k in range(n):
            t = k / n
            t2, t3 = t * t, t * t * t
            out.append(tuple(0.5 * (2 * p1[d] + (-p0[d] + p2[d]) * t
                                    + (2 * p0[d] - 5 * p1[d] + 4 * p2[d] - p3[d]) * t2
                                    + (-p0[d] + 3 * p1[d] - 3 * p2[d] + p3[d]) * t3) for d in (0, 1)))
    if not closed:
        out.append((p[-1][0], p[-1][1]))
    return out


def mirror(pts):
    return [(-x, y) for x, y in pts]


def sym(left):
    """左半轮廓（自上而下到底）拼成左右对称的闭合轮廓。返回 (轮廓, M, Mm)：M(k) / Mm(k) =
    左半第 k 点 / 它的镜像在轮廓里的下标"""
    n = len(left)
    return left + mirror(left)[::-1], (lambda k: k), (lambda k: 2 * n - 1 - k)


def circle(cx, cy, r, n=40):
    return [(cx + math.cos(2 * math.pi * i / n) * r, cy + math.sin(2 * math.pi * i / n) * r) for i in range(n)]


def ellipse(cx, cy, rx, ry, n=40):
    return [(cx + math.cos(2 * math.pi * i / n) * rx, cy + math.sin(2 * math.pi * i / n) * ry) for i in range(n)]


def zigzag(x0, x1, y, teeth, depth):
    """雪线：沿 y 从 x0 到 x1 的锯齿（下尖 = depth）"""
    return [(x0 + (x1 - x0) * i / (2 * teeth), y + (depth if i % 2 else 0.0)) for i in range(2 * teeth + 1)]


def star(x, y, s, t):
    """四角星（尖芒长 s、腰 t）"""
    return [(x, y - s), (x + t, y - t), (x + s, y), (x + t, y + t), (x, y + s), (x - t, y + t), (x - s, y), (x - t, y - t)]


# ══════════════════════════ 徽记（纹章画法） ══════════════════════════

class Charge:
    """徽记画笔：坐标 = 中心 + 单位向量 × r，线宽按 r 等比（轮廓 / 内层线 / 细部三档）"""
    OW, IW, FW = 0.095, 0.068, 0.050

    def __init__(self, cv, cx, cy, r, main, alt):
        self.cv, self.cx, self.cy, self.r = cv, cx, cy, r
        self.main, self.alt = main, alt

    def T(self, pts):
        return [(self.cx + x * self.r, self.cy + y * self.r) for x, y in pts]

    def poly(self, pts, col=None):
        """只填色的闭合形，返回它的路径"""
        path = self.cv.path(self.T(pts), True)
        self.cv.paint(path, self.main if col is None else col)
        return path

    def shape(self, pts, w=OW, col=None):
        """填色 + 整圈描边的闭合形"""
        path = self.poly(pts, col)
        self.cv.stroke(path.pts, w * self.r, self.cv.ink, True)
        return path

    def outlined(self, pts, arcs, w=OW, col=None):
        """填色 + 只描 arcs 那几段边的闭合形：arcs = [(顶点 a, 顶点 b), …]，下标按传入的点计"""
        path = self.poly(pts, col)
        for a, b in arcs:
            self.cv.stroke(path.arc(a, b), w * self.r, self.cv.ink)
        return path

    def edge(self, path, a, b, w):
        """给已填色的形补描一段边"""
        self.cv.stroke(path.arc(a, b), w * self.r, self.cv.ink)

    def line(self, pts, w, col=None, closed=False):
        """独立的一笔（叶脉 / 排线 / 桅杆 / 风线……）"""
        self.cv.line(self.T(pts), w * self.r, self.cv.ink if col is None else col, closed, textured=col is not None)


def _emblem_ring_cities(c, slot=None):
    """八城环：城墙环带（环心透出旗底色）+ 外沿八座带垛口的城塔 + 两塔之间八道墙段分界线 + 圆心一粒"""
    ro, ri, s = 0.78, 0.45, 0.165
    c.shape(circle(0, 0, ro))
    c.shape(circle(0, 0, ri), c.IW, c.alt)
    for k in range(8):
        a = math.radians(45 * k - 90)
        ux, uy = math.cos(a), math.sin(a)           # 径向 / 切向
        nx, ny = -uy, ux

        def pt(rad, tan, ux=ux, uy=uy, nx=nx, ny=ny):
            return (ux * rad + nx * tan, uy * rad + ny * tan)

        # 城塔：方塔身，塔顶正中开一个垛口（两枚城垛）；塔底那道边埋在环带里不描
        tower = [pt(ro - 0.10, -s), pt(ro + 0.15, -s), pt(ro + 0.15, -0.33 * s), pt(ro + 0.05, -0.33 * s),
                 pt(ro + 0.05, 0.33 * s), pt(ro + 0.15, 0.33 * s), pt(ro + 0.15, s), pt(ro - 0.10, s)]
        c.outlined(tower, [(0, 7)], c.FW)
        b = math.radians(45 * k - 67.5)             # 两塔之间的墙段分界
        c.line([(math.cos(b) * ri, math.sin(b) * ri), (math.cos(b) * ro, math.sin(b) * ro)], c.IW * 0.8)
    c.poly(circle(0, 0, 0.12))


def _emblem_flame(c, slot=None):
    """三舌焰：火山口（墨色扁椭圆，口沿一道主色高光）+ 外焰（主色，中舌高两侧舌低）+ 焰心（辅色单舌）+ 两道焰纹"""
    c.poly(ellipse(0, 0.75, 0.56, 0.14), c.cv.ink)
    c.line(smooth([(-0.36, 0.81), (-0.12, 0.85), (0.16, 0.85), (0.38, 0.81)]), c.FW, c.main)
    # 外焰左半：中舌左腰（尖 → 谷）→ 左舌（谷 → 舌尖）→ 左舌外缘（舌尖 → 左下）
    waist = [(0.0, -1.0), (-0.07, -0.82), (-0.18, -0.64), (-0.26, -0.46), (-0.30, -0.28), (-0.305, -0.14)]
    tongue = [(-0.305, -0.14), (-0.43, -0.30), (-0.56, -0.56)]
    edge = [(-0.56, -0.56), (-0.64, -0.38), (-0.72, -0.20), (-0.78, -0.02), (-0.76, 0.18), (-0.66, 0.42), (-0.54, 0.70)]
    w_s, t_s, e_s = smooth(waist), smooth(tongue), smooth(edge)
    left = w_s + t_s[1:] + e_s[1:]
    i1, i2, i3 = len(w_s) - 1, len(w_s) + len(t_s) - 2, len(left) - 1
    outline, m, mm = sym(left)
    c.outlined(outline, [(m(0), m(i1)), (m(i1), m(i2)), (m(i2), m(i3)),
                         (mm(i2), mm(i1)), (mm(i1), mm(0)), (mm(i3), mm(i2)), (m(i3), mm(i3))])
    core_r = [(0.0, -0.62), (0.10, -0.42), (0.19, -0.16), (0.21, 0.12), (0.13, 0.44), (0.0, 0.58)]
    core_s = smooth(core_r)
    j = len(core_s) - 1
    outline, m, mm = sym(core_s)
    c.outlined(outline, [(m(0), m(j)), (mm(j), mm(0))], c.IW, c.alt)
    streak = [(-0.50, 0.36), (-0.57, 0.17), (-0.59, 0.00)]
    c.line(smooth(streak), c.FW)
    c.line(smooth(mirror(streak)), c.FW)


def _emblem_sail(c, slot=None):
    """帆船：船身（主色弧底、两端上翘 + 甲板线）+ 桅杆横桁 + 比高还宽的方帆（上沿平直挂在横桁下、下沿鼓肚、
    两道缝线）+ 两根帆索 + 桅顶圆珠；船下两道辅色浪线"""
    hull = smooth([(-1.0, 0.12), (-0.94, 0.36), (-0.68, 0.56), (-0.34, 0.66), (0.0, 0.69), (0.34, 0.66),
                   (0.68, 0.56), (0.94, 0.36), (1.0, 0.12)], n=5)
    c.outlined(hull, [(0, len(hull) - 1)])            # 只描弧底，甲板边另画
    c.line([(-0.94, 0.27), (0.94, 0.27)], c.IW)
    c.line([(0.0, 0.30), (0.0, -0.95)], c.IW * 1.15)
    c.line([(-0.70, -0.90), (0.70, -0.90)], c.IW)
    side = [(0.68, -0.80), (0.73, -0.44), (0.75, -0.06), (0.44, 0.12), (0.0, 0.19)]    # 右帆角 → 帆肚底心
    side_s = smooth(side)
    c.shape([(-0.68, -0.80)] + side_s + mirror(side_s)[::-1][1:])                      # 上沿直线、两个帆角是尖的
    for x in (-0.36, 0.36):
        c.line(smooth([(x, -0.76), (x * 1.03, -0.34), (x, 0.11)]), c.FW)               # 帆布缝线
    for sgn in (-1, 1):
        c.line([(sgn * 0.67, 0.10), (sgn * 0.92, 0.28)], c.FW)                         # 帆索
    c.shape(circle(0.0, -1.0, 0.075), c.FW)                                            # 桅顶圆珠
    for yy, ph in ((0.86, 0.6), (1.06, 1.9)):
        c.line([(x, yy + 0.06 * math.sin(x * 5.2 + ph)) for x in np.linspace(-1.06, 1.06, 26)], 0.085, c.alt)


def _emblem_peak(c, slot=None):
    """双尖峰：左右对称的两座主色实心峰（墨线勾坡、中谷相接）+ 各一道雪线锯齿 + 外坡排线 + 山脚线"""
    right = [(0.0, 0.16), (0.46, -0.80), (0.72, -0.10), (1.0, 0.82)]                   # 谷 → 右峰顶 → 右坡脚
    ridge = mirror(right)[::-1] + right[1:]                                             # 左坡脚 → 左峰顶 → 谷 → 右峰顶 → 右坡脚
    c.outlined(ridge, [(0, len(ridge) - 1)])
    c.line([(-1.0, 0.82), (1.0, 0.82)], c.IW)
    snow = zigzag(0.30, 0.59, -0.46, 2, 0.12)                                          # 右峰雪线（两坡 y=-0.46 处）
    c.line(snow, c.IW)
    c.line(mirror(snow), c.IW)                                                         # 左峰雪线
    for a, b in (((0.56, -0.20), (0.66, 0.08)), ((0.50, 0.02), (0.62, 0.34)), ((0.42, 0.06), (0.56, 0.44))):
        c.line([a, b], c.FW)                                                           # 右峰外坡排线（顺坡的短撇）
        c.line(mirror([a, b]), c.FW)                                                   # 左峰外坡排线


def _emblem_snowstar(c, slot=None):
    """六芒雪晶：六支主臂（菱形）+ 各臂两根 60° 斜出的侧枝 + 中心六边形环与晶心"""
    for k in range(6):
        a = math.radians(60 * k - 90)
        ux, uy = math.cos(a), math.sin(a)
        nx, ny = -uy, ux

        def pt(rad, tan, ux=ux, uy=uy, nx=nx, ny=ny):
            return (ux * rad + nx * tan, uy * rad + ny * tan)

        arm = [pt(0.05, -0.075), pt(0.60, -0.12), pt(0.98, 0.0), pt(0.60, 0.12), pt(0.05, 0.075)]
        c.outlined(arm, [(0, 4)])
        for sgn in (-1, 1):
            b = a + sgn * math.radians(60)
            vx, vy = math.cos(b), math.sin(b)
            root = pt(0.60, 0.0)
            wx, wy = -vy, vx

            def bt(rad, tan, root=root, vx=vx, vy=vy, wx=wx, wy=wy):
                return (root[0] + vx * rad + wx * tan, root[1] + vy * rad + wy * tan)

            c.outlined([bt(-0.06, -0.065), bt(0.16, -0.09), bt(0.36, 0.0), bt(0.16, 0.09), bt(-0.06, 0.065)],
                       [(0, 4)], c.IW * 0.8)
        c.line([pt(0.26, 0.0), pt(0.50, 0.0)], c.FW)                                   # 臂面棱线
    c.line(circle(0, 0, 0.20, 6), c.IW, closed=True)
    c.poly(circle(0, 0, 0.065))


def _emblem_sun_dune(c, slot=None):
    """日轮：十六道尖芒（八长八短相间）+ 内环 + 辅色圆心（沙丘由 dune 分格在后景托住）"""
    rays = []
    for i in range(16):
        a = math.radians(22.5 * i - 90)
        rr = 0.98 if i % 2 == 0 else 0.64
        rays.append((math.cos(a) * rr, math.sin(a) * rr))
    c.shape(rays)
    c.line(circle(0, 0, 0.42), c.IW, closed=True)
    c.shape(circle(0, 0, 0.19), c.IW, c.alt)


def _emblem_leaves(c, slot=None):
    """三片叶：中叶直立、两侧叶左右对称斜出。每叶 = 主色叶身 + 墨线轮廓 + 主脉 + 三对侧脉；下方一截短梗"""
    base = (0.0, 0.80)
    c.line([(0.0, 0.99), base], c.IW)
    for ang, length, wd in ((-90, 1.76, 0.30), (-142, 1.12, 0.26), (-38, 1.12, 0.26)):
        a = math.radians(ang)
        ux, uy = math.cos(a), math.sin(a)
        nx, ny = -uy, ux

        def pt(t, o, ux=ux, uy=uy, nx=nx, ny=ny, length=length):
            return (base[0] + ux * length * t + nx * o, base[1] + uy * length * t + ny * o)

        rib = [(0.0, 0.0), (0.18, wd * 0.75), (0.50, wd), (0.80, wd * 0.55), (1.0, 0.0)]   # (沿轴 t, 半宽)：叶根 → 叶尖
        half = smooth([pt(t, o) for t, o in rib])
        other = smooth([pt(t, -o) for t, o in rib])
        outline = half + other[::-1][1:]                # 一侧进、另一侧出：叶根与叶尖都是尖的
        c.outlined(outline, [(0, len(half) - 1), (len(half) - 1, len(outline) - 1)])
        c.line([pt(0.05, 0.0), pt(0.95, 0.0)], c.IW)
        for t in (0.28, 0.50, 0.72):
            for sgn in (-1, 1):
                c.line([pt(t, 0.0), pt(min(t + 0.17, 0.95), sgn * wd * 0.60 * (1.0 - 0.3 * t))], c.FW)


def _emblem_wheat(c, slot=None):
    """麦穗：墨线穗茎 + 顶端一粒（带两根芒）+ 四层左右对称的麦粒（主色粒身、墨线轮廓、辅色高光、外甩的芒）
    + 两片旗叶"""
    c.line([(0.0, 1.0), (0.0, -0.42)], c.IW)
    c.shape(smooth([(0.0, -0.84), (0.12, -0.70), (0.14, -0.54), (0.0, -0.40), (-0.14, -0.54), (-0.12, -0.70)], closed=True))
    c.line([(0.0, -0.84), (0.13, -0.99)], c.FW)
    c.line([(0.0, -0.84), (-0.13, -0.99)], c.FW)
    for y in (0.40, 0.14, -0.12, -0.38):
        grain = smooth([(0.03, y + 0.14), (0.21, y + 0.10), (0.33, y - 0.05), (0.31, y - 0.22),
                        (0.17, y - 0.20), (0.06, y - 0.07)], closed=True)
        awn = smooth([(0.31, y - 0.22), (0.38, y - 0.48), (0.47, y - 0.74)])
        c.shape(grain)
        c.shape(mirror(grain))
        c.line(awn, c.FW)
        c.line(mirror(awn), c.FW)
        c.line([(0.10, y + 0.04), (0.22, y - 0.12)], c.FW, c.alt)                       # 高光
        c.line([(-0.10, y + 0.04), (-0.22, y - 0.12)], c.FW, c.alt)
    for sgn, y in ((1, 0.66), (-1, 0.84)):
        c.shape(smooth([(sgn * 0.02, y), (sgn * 0.24, y - 0.08), (sgn * 0.44, y - 0.30), (sgn * 0.38, y - 0.38),
                        (sgn * 0.18, y - 0.20), (sgn * 0.03, y - 0.12)], closed=True), c.IW)


def _emblem_tent_wind(c, slot=None):
    """帐篷与风：主色帐身（布面微凹、尖顶）+ 辅色门帘 + 两截缝饰线 + 交叉帐杆与杆顶小旗 + 两道卷梢风线"""
    side = smooth([(-0.80, 0.80), (-0.62, 0.38), (-0.36, -0.20), (0.0, -0.82)], n=5)      # 左坡脚 → 帐顶
    n = len(side)
    outline, m, mm = sym(side)
    c.outlined(outline, [(m(0), m(n - 1)), (mm(n - 1), mm(0))])
    c.line([(-0.80, 0.80), (0.80, 0.80)], c.IW)
    c.shape(smooth([(0.0, -0.04), (-0.13, 0.30), (-0.23, 0.80), (0.23, 0.80), (0.13, 0.30)], closed=True), c.IW, c.alt)
    c.line([(-0.60, 0.52), (-0.28, 0.52)], c.FW)
    c.line([(0.28, 0.52), (0.60, 0.52)], c.FW)
    c.line([(-0.12, -0.66), (0.17, -1.02)], c.IW)
    c.line([(0.12, -0.66), (-0.17, -1.02)], c.IW)
    c.shape([(0.17, -1.02), (0.42, -0.93), (0.11, -0.86)], c.FW)
    c.line(smooth([(0.68, -0.44), (0.96, -0.42), (1.14, -0.50), (1.20, -0.64)]), 0.105, c.main)
    c.line(smooth([(0.74, -0.12), (0.98, -0.10), (1.10, -0.17), (1.14, -0.29)]), 0.105, c.main)


def _emblem_drop_star(c, slot=None):
    """水滴与四角星：主色水滴（尖顶圆底）+ 辅色水深（右下鼓出的一团，受光面留白在左上）+ 水心高光点 +
    左上反光线；四角星落在分格给的旗角位（slot），没有旗角就贴在水滴右肩上"""
    right = [(0.0, -0.98), (0.15, -0.72), (0.36, -0.44), (0.52, -0.16), (0.55, 0.14), (0.44, 0.52), (0.20, 0.80), (0.0, 0.88)]
    right_s = smooth(right)
    n = len(right_s)
    outline, m, mm = sym(right_s)                      # 尖 → 右侧 → 底 → 左侧 → 尖
    c.outlined(outline, [(m(0), m(n - 1)), (mm(n - 1), mm(0))])
    c.shape(ellipse(0.12, 0.40, 0.25, 0.31), c.IW, c.alt)
    c.poly(circle(0.05, 0.50, 0.075))
    c.line(smooth([(-0.19, -0.52), (-0.35, -0.26), (-0.41, 0.00)]), c.FW)
    if slot is None:
        s = Charge(c.cv, c.cx + 0.74 * c.r, c.cy - 0.66 * c.r, 0.34 * c.r, c.alt, c.main)
    else:
        s = Charge(c.cv, *slot)
    s.shape(star(0, 0, 0.92, 0.30), s.IW)


EMBLEMS = {
    "ring_cities": _emblem_ring_cities, "flame": _emblem_flame, "sail": _emblem_sail, "peak": _emblem_peak,
    "snowstar": _emblem_snowstar, "sun_dune": _emblem_sun_dune, "leaves": _emblem_leaves, "wheat": _emblem_wheat,
    "tent_wind": _emblem_tent_wind, "drop_star": _emblem_drop_star,
}


def draw_emblem(cv, emblem, cx, cy, r, main, alt, slot=None):
    """徽记母题：画在 (cx, cy)，r = 单位圆半径。main = 主体色，alt = 内层 / 透底色（在辅色块上两者对调）；
    slot = 分格留给徽记里「次要图形」的落点（旗角方里的四角星），只有用得到它的母题读它"""
    fn = EMBLEMS.get(emblem)
    if fn is None:
        raise SystemExit("未知徽记 %s" % emblem)
    fn(Charge(cv, cx, cy, r, main, alt), slot)


# ══════════════════════════ 旗身与分格 ══════════════════════════

def body_polygon(shape, x0, y0, bw, bh):
    """旗身轮廓顶点（画布坐标；矩形带一点手绘圆角）。四种旗形：长方 / 燕尾 / 双燕尾 / 尖角三角"""
    x1, y1 = x0 + bw, y0 + bh
    if shape == "rectangle":
        r, pts = 4.0 * SS, []
        for cx, cy, a0 in ((x1 - r, y0 + r, -90.0), (x1 - r, y1 - r, 0.0), (x0 + r, y1 - r, 90.0), (x0 + r, y0 + r, 180.0)):
            for i in range(4):
                a = math.radians(a0 + 30.0 * i)
                pts.append((cx + math.cos(a) * r, cy + math.sin(a) * r))
        return pts
    if shape == "swallowtail":
        return [(x0, y0), (x1, y0), (x0 + bw * 0.64, y0 + bh * 0.5), (x1, y1), (x0, y1)]
    if shape == "doubletail":                               # 两个燕尾：尾尖在 1/4、3/4 高，中尾达旗尾
        return [(x0, y0), (x1, y0), (x0 + bw * 0.64, y0 + bh * 0.25), (x1, y0 + bh * 0.5),
                (x0 + bw * 0.64, y0 + bh * 0.75), (x1, y1), (x0, y1)]
    if shape == "pointed":
        return [(x0, y0), (x1, y0 + bh * 0.5), (x0, y1)]
    raise SystemExit("未知旗形 %s" % shape)


class Layout:
    """一面旗的构图状态：旗身矩形（图格去掉描边位）、主辅色、徽记落点。X / Y 把 0~1 的比例换算成画布坐标。
    分格块一律 poly → edge / ring：填色与分色线是同一条路径"""

    def __init__(self, cv, rect, primary, secondary):
        self.cv = cv
        self.x0, self.y0, self.bw, self.bh = rect
        self.p, self.s = primary, secondary
        self.charge = None      ## (cx, cy, r, main, alt)
        self.slot = None        ## 徽记里「次要图形」的落点（旗角方里的星）

    def X(self, f):
        return self.x0 + self.bw * f

    def Y(self, f):
        return self.y0 + self.bh * f

    def poly(self, pts, col):
        path = self.cv.path(pts, True)
        self.cv.paint(path, col)
        return path

    def edge(self, path, a, b):
        self.cv.stroke(path.arc(a, b), DIV_W * SS, self.cv.ink)

    def ring(self, path):
        self.cv.stroke(path.pts, DIV_W * SS, self.cv.ink, True)

    def line(self, pts, w=None, col=None, closed=False):
        self.cv.line(pts, DIV_W * SS if w is None else w, self.cv.ink if col is None else col, closed,
                     textured=col is not None)


## 分格块伸到旗身外的量：最后按旗身裁切，线头被裁得干净
BIG = 40 * SS


def band_none(L, phase):
    return


def band_cross(L, phase):
    """偏旗杆十字（联盟十字）：竖臂在 0.30~0.44 宽、横臂在 0.39~0.61 高，贯通旗面；徽记落在旗尾一侧"""
    if phase:
        return
    vx0, vx1, hy0, hy1 = L.X(0.30), L.X(0.44), L.Y(0.39), L.Y(0.61)
    top, bottom, left, right = L.y0 - BIG, L.y0 + L.bh + BIG, L.x0 - BIG, L.x0 + L.bw + BIG
    L.ring(L.poly([(vx0, top), (vx1, top), (vx1, hy0), (right, hy0), (right, hy1), (vx1, hy1),
                   (vx1, bottom), (vx0, bottom), (vx0, hy1), (left, hy1), (left, hy0), (vx0, hy0)], L.s))
    L.charge = (L.X(0.715), L.Y(0.50), L.bh * 0.30, L.s, L.p)


def band_chevron(L, phase):
    """山形带：平顶（火山锥顶的平台，托住火口）在 0.26~0.38 宽 0.60 高，两腿等斜率下落、带厚 0.24 高；焰从平台上升起"""
    if phase:
        return
    ax0, ax1, ay, far, slope = L.X(0.26), L.X(0.38), L.Y(0.60), L.bw * 1.6, 0.5
    th = L.bh * 0.24
    outer = [(ax0 - far, ay + far * slope), (ax0, ay), (ax1, ay), (ax1 + far, ay + far * slope)]
    inner = [(ax0 - far, ay + far * slope + th), (ax0, ay + th), (ax1, ay + th), (ax1 + far, ay + far * slope + th)]
    path = L.poly(outer + inner[::-1], L.s)
    L.edge(path, 0, 3)                                   # 上沿
    L.edge(path, 7, 4)                                   # 下沿
    r = L.bh * 0.275
    L.charge = ((ax0 + ax1) * 0.5, ay - 0.75 * r, r, L.s, L.p)


def _dune_y(L, x):
    """沙丘分色线：基准 0.64 高；日轮正下方（丘一）与其右侧（丘二）各隆起一弧，其余是直线——横分双色"""
    u = (x - L.X(0.33)) / L.bw
    return L.Y(0.64 - 0.115 * math.exp(-(u / 0.20) ** 2) - 0.075 * math.exp(-((u - 0.30) / 0.19) ** 2))


def band_dune(L, phase):
    """横分双色（商邦）：上主色下辅色，分色线见 _dune_y。后景画——日轮先画，下半被沙丘挡住 = 日落丘后"""
    if not phase:
        cx = L.X(0.33)
        r = L.bh * 0.265
        L.charge = (cx, _dune_y(L, cx) - 0.60 * r, r, L.s, L.p)
        return
    edge = [(float(x), _dune_y(L, float(x))) for x in np.linspace(L.x0 - 30, L.x0 + L.bw + 30, 90)]
    path = L.poly(edge + [(L.x0 + L.bw + 30, L.y0 + L.bh + 30), (L.x0 - 30, L.y0 + L.bh + 30)], L.s)
    L.edge(path, 0, len(edge) - 1)


def band_waves(L, phase):
    """浪底：下 1/3 是辅色白底，上缘三道浪峰的墨线；白底里再两道主色浪线（合上缘 = 三道浪）。帆船踩在靠旗杆的浪峰上"""
    if phase:
        return
    cx = L.X(0.36)
    ph = math.pi / 2 - 3 * 2 * math.pi * 0.36                # 让 x = 0.36 处正好是浪峰

    def wave(x, base, amp, dp):
        return float(L.Y(base + amp * math.sin(3 * 2 * math.pi * (x - L.x0) / L.bw + ph + dp)))

    xs = np.linspace(L.x0 - 30, L.x0 + L.bw + 30, 120)
    edge = [(float(x), wave(x, 0.665, 0.045, 0.0)) for x in xs]
    path = L.poly(edge + [(L.x0 + L.bw + 30, L.y0 + L.bh + 30), (L.x0 - 30, L.y0 + L.bh + 30)], L.s)
    L.edge(path, 0, len(edge) - 1)
    for base, dp in ((0.80, 0.25), (0.915, 0.55)):
        L.line([(float(x), wave(x, base, 0.035, dp)) for x in xs], L.bh * 0.075, L.p)
    r = L.bh * 0.30
    L.charge = (cx, wave(cx, 0.665, 0.045, 0.0) - 0.60 * r, r, L.s, L.p)


def band_bend(L, phase):
    """斜分双色：右下三角辅色、左上三角主色，分色线自旗尾上角到旗杆下角；徽记落在左上三角里"""
    if phase:
        return
    path = L.poly([(L.x0 - BIG, L.y0 + L.bh + BIG), (L.x0 + L.bw + BIG, L.y0 - BIG),
                   (L.x0 + L.bw + BIG, L.y0 + L.bh + BIG)], L.s)
    L.edge(path, 0, 1)
    L.charge = (L.X(0.235), L.Y(0.345), L.bh * 0.27, L.s, L.p)


def band_pale(L, phase):
    """旗杆竖带：0~0.30 宽是辅色带，其余主色；徽记落在主色那侧的正中（整旗看是偏旗尾）"""
    if phase:
        return
    vx = L.X(0.30)
    path = L.poly([(L.x0 - BIG, L.y0 - BIG), (vx, L.y0 - BIG), (vx, L.y0 + L.bh + BIG), (L.x0 - BIG, L.y0 + L.bh + BIG)], L.s)
    L.edge(path, 1, 2)
    L.charge = (L.X(0.655), L.Y(0.50), L.bh * 0.355, L.s, L.p)


def band_pale_fly(L, phase):
    """竖分双色、辅色在旗尾侧：0.42 宽以右是辅色（尖角三角旗上就是一个矛头）；徽记落在旗杆侧的主色块里"""
    if phase:
        return
    vx = L.X(0.42)
    path = L.poly([(vx, L.y0 + L.bh + BIG), (vx, L.y0 - BIG), (L.x0 + L.bw + BIG, L.y0 - BIG),
                   (L.x0 + L.bw + BIG, L.y0 + L.bh + BIG)], L.s)
    L.edge(path, 0, 1)
    L.charge = (L.X(0.255), L.Y(0.50), L.bh * 0.29, L.s, L.p)


def band_chief(L, phase):
    """旗顶带：上 0.215 高是辅色带（草原的天际线），其余主色；徽记落在带下的旗杆侧"""
    if phase:
        return
    hy = L.Y(0.215)
    path = L.poly([(L.x0 - BIG, L.y0 - BIG), (L.x0 + L.bw + BIG, L.y0 - BIG), (L.x0 + L.bw + BIG, hy),
                   (L.x0 - BIG, hy)], L.s)
    L.edge(path, 2, 3)
    L.charge = (L.X(0.335), L.Y(0.59), L.bh * 0.335, L.s, L.p)


def band_canton(L, phase):
    """旗角方：旗杆上角一块 0.47 旗高见方的辅色方（四角星的落点）；徽记主体落在旗尾侧"""
    if phase:
        return
    side = L.bh * 0.47
    path = L.poly([(L.x0 - BIG, L.y0 - BIG), (L.x0 + side, L.y0 - BIG), (L.x0 + side, L.y0 + side),
                   (L.x0 - BIG, L.y0 + side)], L.s)
    L.edge(path, 1, 3)
    L.charge = (L.X(0.64), L.Y(0.50), L.bh * 0.335, L.s, L.p)
    L.slot = (L.x0 + side * 0.5, L.y0 + side * 0.5, side * 0.30, L.p, L.s)


def band_bordure(L, phase):
    """边框：沿旗身一圈 0.085 旗高的辅色框（其余仍是主色）"""
    if phase:
        return
    t = L.bh * 0.085
    L.poly([(L.x0 - BIG, L.y0 - BIG), (L.x0 + L.bw + BIG, L.y0 - BIG), (L.x0 + L.bw + BIG, L.y0 + L.bh + BIG),
            (L.x0 - BIG, L.y0 + L.bh + BIG)], L.s)
    L.ring(L.poly(body_polygon("rectangle", L.x0 + t, L.y0 + t, L.bw - 2 * t, L.bh - 2 * t), L.p))


def band_roundel(L, phase):
    """圆徽（氏族徽）：0.365 旗高半径的辅色圆盘 + 内侧一圈细环；徽记画进圆徽里、取主色"""
    if phase:
        return
    cx, cy, r = L.X(0.44), L.Y(0.50), L.bh * 0.365
    L.ring(L.poly(circle(cx, cy, r), L.s))
    L.line(circle(cx, cy, r - L.bh * 0.045), FINE_W * SS, closed=True)
    L.charge = (cx, cy, L.bh * 0.29, L.p, L.s)


BANDS = {
    "none": band_none, "cross": band_cross, "chevron": band_chevron, "dune": band_dune, "waves": band_waves,
    "bend": band_bend, "pale": band_pale, "pale_fly": band_pale_fly, "chief": band_chief, "canton": band_canton,
    "bordure": band_bordure, "roundel": band_roundel,
}


def render_flag(k, cell, ink_hex=INK):
    """一面旗（RGBA，图格尺寸）。作画次序：主色满铺 → 分格 → 徽记 → 分格的后景 → 旗身裁切 + 外轮廓"""
    w, h = cell[0] * SS, cell[1] * SS
    primary, secondary, ink = hex_rgb(k["primary"]), hex_rgb(k["secondary"]), hex_rgb(ink_hex)
    cv = Canvas(w, h, zlib.crc32(str(k.get("id", "")).encode("utf-8")) % 9973, ink)
    margin = OUTLINE_W * SS * 0.5 + 0.6 * SS          # 给外轮廓的外半边留位，描边不出图格
    rect = (margin, margin, w - 2 * margin, h - 2 * margin)
    cv.paint(cv.path([(-BIG, -BIG), (w + BIG, -BIG), (w + BIG, h + BIG), (-BIG, h + BIG)], True), primary)

    lay = Layout(cv, rect, primary, secondary)
    bands = [BANDS.get(b) for b in str(k["band"]).split("+")]
    if any(b is None for b in bands):
        raise SystemExit("未知分格 %s" % k["band"])
    for b in bands:
        b(lay, 0)
    if lay.charge:
        draw_emblem(cv, k["emblem"], *lay.charge, slot=lay.slot)
    for b in bands:
        b(lay, 1)

    # 旗身裁切与外轮廓用同一条路径：露出来的填色不会跑到线外；透明度 = 旗身 ∪ 外轮廓（外半边在线外也留）
    body = cv.path(body_polygon(k["shape"], *rect), True)
    inside = Image.new("L", (w, h), 0)
    ImageDraw.Draw(inside).polygon(body.pts, fill=255)
    outline = cv.stroke(body.pts, OUTLINE_W * SS, ink, True)
    alpha = np.maximum(np.asarray(inside, np.float32), np.asarray(outline, np.float32)) / 255.0
    return _finish(cv.rgb, alpha, cell)


def _finish(rgb, alpha, cell):
    """预乘后缩小（透明处的 RGB 不往边缘渗）→ 反预乘回 RGBA"""
    pm = Image.fromarray(np.clip(rgb * alpha[..., None], 0, 255).astype(np.uint8)).resize(cell, Image.LANCZOS)
    a = np.asarray(Image.fromarray((alpha * 255.0).astype(np.uint8)).resize(cell, Image.LANCZOS), np.float32) / 255.0
    out = np.asarray(pm, np.float32)
    out = np.where(a[..., None] > 0.004, out / np.maximum(a[..., None], 0.004), 0.0)
    return Image.fromarray(np.dstack([np.clip(out, 0, 255), a * 255.0]).astype(np.uint8), "RGBA")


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


def save_preview(sheet, cols, rows, path):
    """图集 4 倍放大、衬在图板同色底上、格间画细线，另存一张——放大看每面旗的局部用"""
    bg = Image.new("RGBA", sheet.size, (94, 112, 124, 255))
    bg.alpha_composite(sheet)
    big = bg.resize((sheet.width * 4, sheet.height * 4), Image.LANCZOS)
    d = ImageDraw.Draw(big)
    cw, ch = sheet.width // cols * 4, sheet.height // rows * 4
    for i in range(1, cols):
        d.line([(i * cw, 0), (i * cw, big.height)], fill=(255, 255, 255, 70), width=2)
    for j in range(1, rows):
        d.line([(0, j * ch), (big.width, j * ch)], fill=(255, 255, 255, 70), width=2)
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    big.convert("RGB").save(path)


def main():
    ap = argparse.ArgumentParser(description="王国旗帜图集烘焙器")
    ap.add_argument("--data-root", default=DEFAULT_ROOT, help="worldgen/output 目录（只读；回填锚点用群系标签）")
    ap.add_argument("--table", default=TABLE_PATH, help="王国表（默认 = 运行时真相源）")
    ap.add_argument("--preview", default="", help="另存一张 4 倍放大的图集到这个 png（自检看局部）")
    args = ap.parse_args()
    with open(args.table, encoding="utf-8") as f:
        table = json.load(f)
    fill_anchors(table, args.data_root)
    with open(args.table, "w", encoding="utf-8", newline="\n") as f:
        json.dump(table, f, ensure_ascii=False, indent=2)
        f.write("\n")
    path, size = bake_atlas(table)
    if args.preview:
        cols = int(table["atlas"]["columns"])
        save_preview(Image.open(path).convert("RGBA"), cols, (len(table["kingdoms"]) + cols - 1) // cols, args.preview)
    print("旗帜图集 → %s（%d 面，%dx%d）" % (path, len(table["kingdoms"]), size[0], size[1]))


if __name__ == "__main__":
    main()
