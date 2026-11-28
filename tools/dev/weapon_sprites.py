#!/usr/bin/env python3
"""武器贴图生成器 —— 用代码画装备线五类新武器与两种弹体的贴图。

为什么是代码：本项目禁止 AI 生图；现役武器贴图（`stick-world/modules/stick_rig/
assets/textures/weapons/`）是一门既定的手绘剪影语言——纯黑杆身 + 少量灰钢头件，
无描边无渐变（剑 = 黑色带钉棒刃、矛 = 黑杆灰尖、镐 = 黑 T、弓 = 细黑弧、杖 = 黑杆
黑五角头）。本脚本用 PIL 多边形 / 胶囊 / 圆按同一门语言画，产物入库可重复生成。

美术语言落点：
- 杆身 / 皮革 = 纯黑手绘剪影，中段带轻微抖动（不是机加工直线）；
- 钢件 = 中灰竖直渐变（亮 200 → 暗 112），无描边；
- 石弹 = 深灰渐变（118 → 68）带一处亮面；
- 3 倍超采样 + 预乘 alpha 的 LANCZOS 缩回目标尺寸，得到与现役贴图同档的
  抗锯齿边缘（直接缩非预乘图会在灰钢边缘留黑圈）。

姿态与握点：动画仍是占位动画（`stickman_anims_weapons.gd`：斧 / 锤用镐的挥法、
戟用矛的、弩 / 投石索用弓的），所以每张图在贴图坐标系里的姿态照各自的占位画
（镐 / 矛 = 竖直、头在顶端，弓 = 竖直弧），组件场景的 rotation / scale 起步值抄
占位场景，GripPoint 按新贴图重定（见各 weapon_*.tscn 头注）。

用法（仓库根，Git Bash）：
  python tools/dev/weapon_sprites.py              # 画全部武器 + 弹体
  python tools/dev/weapon_sprites.py axe sling    # 只画其中几张
产物目录：stick-world/modules/stick_rig/assets/textures/weapons/
"""
from __future__ import annotations

import random
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
OUT_DIR = ROOT / "stick-world" / "modules" / "stick_rig" / "assets" / "textures" / "weapons"

## 超采样倍数（多边形先画在放大画布上，缩回时自然出抗锯齿边）
SS = 3
BLACK = (0, 0, 0, 255)
LEATHER = (22, 19, 17, 255)
STRING = (62, 60, 58, 235)
STEEL_TOP = (202, 202, 202, 255)
STEEL_BOTTOM = (112, 112, 112, 255)
STONE_TOP = (120, 118, 114, 255)
STONE_BOTTOM = (68, 66, 64, 255)


# ─────────────────────────────── 画布与基础图元 ────────────────────────────────

def _canvas(w: int, h: int) -> tuple[Image.Image, ImageDraw.ImageDraw]:
    img = Image.new("RGBA", (w * SS, h * SS), (0, 0, 0, 0))
    return img, ImageDraw.Draw(img)


def _s(pt: tuple[float, float]) -> tuple[float, float]:
    """终尺寸坐标 → 超采样画布坐标。"""
    return (pt[0] * SS, pt[1] * SS)


def _quad(p0, p1, p2, n: int = 28) -> list[tuple[float, float]]:
    """二次贝塞尔采样（曲线段用）。"""
    out = []
    for i in range(n + 1):
        t = i / n
        u = 1.0 - t
        out.append((u * u * p0[0] + 2 * u * t * p1[0] + t * t * p2[0],
                    u * u * p0[1] + 2 * u * t * p1[1] + t * t * p2[1]))
    return out


def _wobble(pts: list[tuple[float, float]], amp: float, rng: random.Random,
            lock_ends: bool = True) -> list[tuple[float, float]]:
    """手绘抖动：逐点小位移，端点锁死（接头位置不能漂）。"""
    out = []
    for i, (x, y) in enumerate(pts):
        if lock_ends and (i == 0 or i == len(pts) - 1):
            out.append((x, y))
            continue
        out.append((x + rng.uniform(-amp, amp), y + rng.uniform(-amp, amp)))
    return out


def _thick_polyline(d: ImageDraw.ImageDraw, pts: list[tuple[float, float]],
                    width: float, rng: random.Random, wobble: float = 0.5) -> None:
    """带圆头的粗折线（胶囊链）：左右两侧按法线外扩，端点补圆。"""
    p = _wobble(pts, wobble, rng)
    half = width * 0.5
    left: list[tuple[float, float]] = []
    right: list[tuple[float, float]] = []
    for i, (x, y) in enumerate(p):
        p0 = p[max(i - 1, 0)]
        p1 = p[min(i + 1, len(p) - 1)]
        dx, dy = p1[0] - p0[0], p1[1] - p0[1]
        ln = max((dx * dx + dy * dy) ** 0.5, 1e-6)
        nx, ny = -dy / ln, dx / ln
        left.append((x + nx * half, y + ny * half))
        right.append((x - nx * half, y - ny * half))
    d.polygon([_s(q) for q in left + list(reversed(right))], fill=BLACK)
    for q in (p[0], p[-1]):
        cx, cy = _s(q)
        r = half * SS
        d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=BLACK)


def _shape_mask(size: tuple[int, int], pts: list[tuple[float, float]],
                rounded_box: tuple[float, float, float, float] | None = None,
                radius: float = 0.0) -> Image.Image:
    """形状遮罩（超采样尺寸）；给 rounded_box 时用圆角矩形，否则用多边形。"""
    mask = Image.new("L", (size[0] * SS, size[1] * SS), 0)
    md = ImageDraw.Draw(mask)
    if rounded_box is not None:
        x0, y0, x1, y1 = rounded_box
        md.rounded_rectangle([x0 * SS, y0 * SS, x1 * SS, y1 * SS],
                             radius=radius * SS, fill=255)
    else:
        md.polygon([_s(q) for q in pts], fill=255)
    return mask


def _gradient(size: tuple[int, int], top: tuple[int, int, int, int],
              bottom: tuple[int, int, int, int], bbox: tuple[int, int, int, int]) -> Image.Image:
    """bbox（终尺寸）范围的竖直渐变图（超采样），其余透明。"""
    img = Image.new("RGBA", (size[0] * SS, size[1] * SS), (0, 0, 0, 0))
    x0, y0, x1, y1 = bbox
    px0, py0 = int(x0 * SS), int(y0 * SS)
    pw, ph = max(int((x1 - x0) * SS), 1), max(int((y1 - y0) * SS), 1)
    if ph == 1:
        img.paste(top, (px0, py0))
        return img
    ramp = np.zeros((ph, 1, 4), dtype=np.uint8)
    for j in range(ph):
        t = j / (ph - 1)
        for c in range(3):
            ramp[j, 0, c] = int(round(top[c] + (bottom[c] - top[c]) * t))
        ramp[j, 0, 3] = 255
    grad = Image.fromarray(np.repeat(ramp, pw, axis=1), "RGBA")
    img.paste(grad, (px0, py0))
    return img


def _steel(img: Image.Image, size: tuple[int, int], mask: Image.Image,
           bbox: tuple[int, int, int, int], top=STEEL_TOP, bottom=STEEL_BOTTOM) -> None:
    """把渐变填进遮罩（灰钢头件）。"""
    grad = _gradient(size, top, bottom, bbox)
    img.paste(grad, (0, 0), mask)


def _downsample(img: Image.Image, size: tuple[int, int]) -> Image.Image:
    """预乘 alpha 的 LANCZOS 缩回终尺寸：灰钢边缘不出黑圈。"""
    arr = np.asarray(img).astype(np.float32)
    a = arr[..., 3:4] / 255.0
    arr[..., :3] *= a
    pre = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGBA")
    pre = pre.resize(size, Image.LANCZOS)
    out = np.asarray(pre).astype(np.float32)
    aa = out[..., 3:4] / 255.0
    out[..., :3] = np.where(aa > 1e-4, out[..., :3] / np.maximum(aa, 1e-4), 0.0)
    return Image.fromarray(np.clip(out, 0, 255).astype(np.uint8), "RGBA")


def _bbox(pts: list[tuple[float, float]], pad: float = 2.0) -> tuple[int, int, int, int]:
    xs = [p[0] for p in pts]
    ys = [p[1] for p in pts]
    return (int(min(xs) - pad), int(min(ys) - pad),
            int(max(xs) + pad), int(max(ys) + pad))


def _save(img: Image.Image, name: str) -> None:
    path = OUT_DIR / name
    img.save(path)
    print(f"[weapon_sprites] {path}  {img.width}x{img.height}")


# ─────────────────────────────── 斧（照镐：柄竖直、头在顶端） ────────────────────────────────

def draw_axe() -> None:
    """黑柄 + 单侧灰钢月牙刃（刃口朝右）。与镐的对称黑 T 一眼可分。"""
    w, h = 113, 190
    img, d = _canvas(w, h)
    rng = random.Random(1007)
    # 柄：竖直微弓，下端略细（握把段）；顶端藏在刃根箍里（斧柄不冒出头顶）
    _thick_polyline(d, [(56, 20), (55, 76), (55, 122), (54, 162), (53, 187)],
                    width=14, rng=rng, wobble=0.55)
    d.rectangle([_s((49.5, 176)), _s((57.5, 187))], fill=BLACK)   # 柄尾略收
    # 刃：贴柄一侧竖直、刃口凸向**左**（月牙＝上下两尖收在柄侧、中段最厚），
    # 下端带一个内凹的「胡子」缺口。画在柄的左侧是因为占位动画把武器向右前方
    # 甩——刃在右会被持械手臂整片挡住（实跑出图核实），在左才露在剪影外。
    # 整块压在贴图上半段：握点在下段时刃离手约 105 贴图 px（与镐头 128 同档）
    outer_a = _quad((58, 10), (-37, 40), (13, 70), 18)
    outer_b = _quad((13, 70), (29, 80), (51, 88), 10)
    inner = _quad((51, 88), (65, 48), (58, 10), 22)
    blade = _wobble(outer_a + outer_b[1:] + inner[1:], 0.7, rng, lock_ends=False)
    mask = _shape_mask((w, h), blade)
    _steel(img, (w, h), mask, _bbox(blade))
    # 刃根箍（黑）：头件与柄的接合处
    d.rectangle([_s((50, 8)), _s((65, 24))], fill=BLACK)
    _save(_downsample(img, (w, h)), "axe.png")


# ─────────────────────────────── 锤（照镐：柄竖直、头在顶端） ────────────────────────────────

def draw_hammer() -> None:
    """黑柄 + 灰钢方头（圆角块）。与镐的细黑横杆、斧的月牙都不同。"""
    w, h = 113, 190
    img, d = _canvas(w, h)
    rng = random.Random(2008)
    _thick_polyline(d, [(56, 48), (55, 84), (55, 124), (54, 162), (53, 187)],
                    width=15, rng=rng, wobble=0.55)
    d.rectangle([_s((49.5, 176)), _s((57.5, 187))], fill=BLACK)
    # 方头：略带抖动的圆角块（手绘感）
    head_pts = [(22, 14), (92, 13), (99, 20), (98, 50), (94, 58), (20, 59), (14, 52), (15, 20)]
    head_pts = _wobble(head_pts, 0.8, rng, lock_ends=False)
    mask = _shape_mask((w, h), head_pts)
    _steel(img, (w, h), mask, (14, 13, 99, 59))
    # 头根箍（黑）：把钢头钉在柄上的观感
    d.rectangle([_s((48, 55)), _s((64, 63))], fill=BLACK)
    _save(_downsample(img, (w, h)), "hammer.png")


# ─────────────────────────────── 戟（照矛：杆竖直、尖朝上） ────────────────────────────────

def draw_halberd() -> None:
    """黑长杆 + 单侧灰钢斧刃 + 顶端灰钢尖刺。与矛（细杆纯尖）靠侧刃与杆粗可分。"""
    w, h = 44, 380
    img, d = _canvas(w, h)
    rng = random.Random(3009)
    # 杆：竖直微弓，比矛杆粗一档（长柄重兵器）
    _thick_polyline(d, [(15, 28), (14, 120), (14, 220), (14, 310), (15, 378)],
                    width=10, rng=rng, wobble=0.55)
    # 尖刺：窄三角，坐在杆顶
    spike = _wobble([(15, 0), (8, 30), (15, 34), (22, 30)], 0.5, rng)
    mask = _shape_mask((w, h), spike)
    _steel(img, (w, h), mask, _bbox(spike))
    # 侧刃：贴杆侧竖直、刃口凸向右（单侧月牙，戟的识别点）
    outer = _quad((16, 24), (64, 54), (22, 108))
    inner = _quad((22, 108), (10, 62), (16, 24))
    blade = _wobble(outer + inner[1:], 0.6, rng, lock_ends=False)
    mask = _shape_mask((w, h), blade)
    _steel(img, (w, h), mask, _bbox(blade))
    # 刃根箍（黑）：刃与杆的接合
    d.rectangle([_s((8, 26)), _s((21, 36))], fill=BLACK)
    _save(_downsample(img, (w, h)), "halberd.png")


# ─────────────────────────────── 弩（照弓：竖直弧） ────────────────────────────────

def draw_crossbow() -> None:
    """黑弩身 + 细黑横弓臂 + 一支灰尖短矢。横弓臂是它与弓（单弧）的区别。"""
    w, h = 100, 200
    img, d = _canvas(w, h)
    rng = random.Random(4010)
    # 弩身：竖直粗杆（枪托；顶端留给短矢露头）
    _thick_polyline(d, [(50, 26), (50, 66), (50, 112), (49, 160), (49, 196)],
                    width=15, rng=rng, wobble=0.5)
    # 弓臂：横向细杆，两端上翘（横弓是它与弓「单弧」的区别）
    _thick_polyline(d, [(6, 36), (15, 50), (50, 54), (85, 50), (94, 36)],
                    width=8, rng=rng, wobble=0.6)
    # 弦：两段深灰细线，从弓臂端头挂到矢尾（张弦状态）
    for tip in ((6, 38), (94, 38)):
        d.line([_s(tip), _s((50, 104))], fill=STRING, width=max(1, int(2.4 * SS)))
    # 短矢：黑杆 + 灰钢尖 + 尾部羽片（矢尖朝上、露出弩身顶端，一看就有箭搭在槽里）
    _thick_polyline(d, [(50, 106), (50, 66), (50, 26)], width=5.5, rng=rng, wobble=0.35)
    tip = _wobble([(50, 4), (43, 30), (57, 30)], 0.4, rng)
    mask = _shape_mask((w, h), tip)
    _steel(img, (w, h), mask, _bbox(tip))
    for sx in (-1, 1):
        d.polygon([_s((50 + sx * 2, 96)), _s((50 + sx * 9, 103)), _s((50 + sx * 2, 110))],
                  fill=LEATHER)
    # 扳机（黑）：弩身下侧的小凸
    d.rectangle([_s((57, 118)), _s((69, 130))], fill=BLACK)
    _save(_downsample(img, (w, h)), "crossbow.png")


# ─────────────────────────────── 投石索（照弓：竖直弧） ────────────────────────────────

def draw_sling() -> None:
    """短杆顶端皮兜兜一颗深灰石弹（杆式投石索，剪影比软索可读）。"""
    w, h = 55, 190
    img, d = _canvas(w, h)
    rng = random.Random(5011)
    # 杆：竖直微弓
    _thick_polyline(d, [(28, 84), (27, 118), (27, 152), (26, 187)],
                    width=9.5, rng=rng, wobble=0.5)
    # 兜：开口朝上的黑色厚 U（皮兜）；两端比石弹宽，兜沿在两侧露出
    _thick_polyline(d, [(12, 62), (17, 50), (28, 47), (39, 50), (44, 62)],
                    width=7.5, rng=rng, wobble=0.5)
    # 两条吊带：杆顶分出，挂住兜的左右两端（Y 形）
    _thick_polyline(d, [(28, 88), (20, 70), (15, 60)], width=4, rng=rng, wobble=0.45)
    _thick_polyline(d, [(28, 88), (36, 70), (41, 60)], width=4, rng=rng, wobble=0.45)
    # 石弹：兜里的深灰圆石（画在兜之后＝坐在兜上，兜沿在两侧露出来）
    stone_pts = [(28 + 14 * float(np.cos(t / 24 * np.pi * 2)),
                  40 + 14 * float(np.sin(t / 24 * np.pi * 2))) for t in range(25)]
    mask = _shape_mask((w, h), stone_pts)
    _steel(img, (w, h), mask, (14, 26, 42, 54), STONE_TOP, STONE_BOTTOM)
    _save(_downsample(img, (w, h)), "sling.png")


# ─────────────────────────────── 弹体（弩矢 / 石弹） ────────────────────────────────

def draw_crossbow_bolt() -> None:
    """弩矢：比箭短一截的粗矢（水平、矢尖朝右——与 arrow.png 同朝向，根节点按弹道转）。"""
    w, h = 80, 16
    img, d = _canvas(w, h)
    rng = random.Random(6012)
    # 矢杆（黑，略粗）
    _thick_polyline(d, [(8, 8), (34, 8), (58, 8)], width=5, rng=rng, wobble=0.35)
    # 钢尖（灰）
    tip = _wobble([(58, 2.5), (77, 8), (58, 13.5)], 0.4, rng)
    mask = _shape_mask((w, h), tip)
    _steel(img, (w, h), mask, _bbox(tip))
    # 尾羽（黑，两片三角）
    for sy in (-1, 1):
        d.polygon([_s((9, 8)), _s((20, 8 + sy * 2)), _s((20, 8 + sy * 7)), _s((11, 8 + sy * 4))],
                  fill=LEATHER)
    _save(_downsample(img, (w, h)), "crossbow_bolt.png")


def draw_sling_stone() -> None:
    """石弹：深灰圆石，带一处亮面（飞行中是唯一非杆状弹体，一眼认得出）。"""
    w, h = 28, 28
    img, d = _canvas(w, h)
    rng = random.Random(7013)
    pts = []
    for t in range(25):
        ang = t / 24 * np.pi * 2
        r = 12.0 + rng.uniform(-0.7, 0.7)   # 不规则石头的轮廓
        pts.append((14 + r * np.cos(ang), 14 + r * np.sin(ang)))
    mask = _shape_mask((w, h), pts)
    _steel(img, (w, h), mask, (1, 1, 27, 27), STONE_TOP, STONE_BOTTOM)
    # 亮面（左上小弧）
    d.arc([_s((5, 5)), _s((19, 19))], 190, 265, fill=(178, 176, 172, 255),
          width=max(1, int(2.0 * SS)))
    _save(_downsample(img, (w, h)), "sling_stone.png")


SPRITES = {
    "axe": draw_axe,
    "hammer": draw_hammer,
    "halberd": draw_halberd,
    "crossbow": draw_crossbow,
    "sling": draw_sling,
    "crossbow_bolt": draw_crossbow_bolt,
    "sling_stone": draw_sling_stone,
}


def main(argv: list[str]) -> int:
    names = [a for a in argv[1:] if not a.startswith("-")]
    todo = names or list(SPRITES)
    unknown = [n for n in todo if n not in SPRITES]
    if unknown:
        print(f"[weapon_sprites] 未知贴图名：{unknown}；可选：{list(SPRITES)}", file=sys.stderr)
        return 2
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    for n in todo:
        SPRITES[n]()
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
