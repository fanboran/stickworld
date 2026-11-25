# -*- coding: utf-8 -*-
"""siege_assets.py —— 攻城资产建模 + 样图渲染（战斗线·攻城视觉第二轮）

产物（战斗线攻城视觉升级）：城墙段（标准 8 格 / 端头段 / 门洞变体）与攻城塔的
程序化装配 + 样图渲染。材质/光照语言与建筑管线 v3 同源（materials.py 石砌/
木骨/锻铁 + bake_export 的 daylight 日光组合），相机俯角对齐 HD-2D 契约 26°。

世界坐标：1 单位 = 1px；1 格 = 32；底 z=0；立面宽沿 X；正面朝 -Y；相机 -Y 侧。

跑法（Blender headless 渲染样图）：
    "F:/SteamLibrary/steamapps/common/Blender/blender.exe" -b --factory-startup \
        -P tools/blender_buildings/siege_assets.py
    SIEGE_ONLY=wall,gate,end,tower      只出这些资产（默认全出）
输出：
    stick-world/temp/bake/siege/<name>/albedo.png（2px/单位样图）
    stick-world/temp/bake/siege/index.json        （清单 + units 尺寸卡元数据）
"""

import math
import os
import sys
import json

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
REPO = os.path.abspath(os.path.join(HERE, "..", ".."))
TEMP = os.path.join(REPO, "stick-world", "temp")

import bpy  # noqa: E402

import buildings as B        # noqa: E402  （Builder/measure/shape_points/CELL）
import bake_export as BE     # noqa: E402  （相机/取景/日光组合——只读复用）
import daynight as DN        # noqa: E402  （太阳/世界天空）

import materials as MATS     # noqa: E402  （石砌/木/铁材质节点图）

# HD-2D 俯角契约（hd2d_world.TILT_DEG=26；对齐 gatehouse_w8 现有卡读法）
BE.TILT = 26.0

OUT_ROOT = os.path.join(TEMP, "bake", "siege")

#: 石砌墙身身位（对齐 building_gen wall_tier 身位比：tier2=128 墙身 + 24 垛口 + 18 基座）
WALL_W = 256          # 标准段 8 格
WALL_D = 72           # 墙厚（2.25 格——够开拱洞）
MERLON_H = 24         # 垛口高
MERLON_W = 30         # 垛齿宽
MERLON_GAP = 24       # 垛口间隙（30+24 = 54px ≈ 1.7 格节奏，与生产墙 1.7 格同拍）
#: tier 三档全高（含墙基，px）＝ 2.7 / 5.3 / 8.0 格（对齐 building_gen wall_tier 身位）
TIER_TOTAL_H = {1: 86.0, 2: 170.0, 3: 256.0}
BASE_H = 20           # 墙基收分高（三档同值）
MERLON_H_T1 = 0       # tier1 夯土矮墙无垛口（同 building_gen 语义）
GATE_W = 96           # 门洞宽
GATE_H = 112          # 门洞高（直壁 + 半圆拱）
TOWER_W = 192         # 攻城塔宽 6 格
TOWER_D = 110         # 塔进深
TOWER_H = 236         # 塔架总高（压过墙头一截，含顶垛口）


# ================================================================ 材质（v3 名）

def _setup_materials():
    """materials.py 接管装配层材质名解析（stone/timber/iron/rope/...）。"""
    B.set_material_resolver(MATS.get)


def b_contact_shadow(b, w, d, spread=26.0):
    """贴地接触阴影踏板（buildings 模块级函数；卡观感与 v3 管线一致）。"""
    B.contact_shadow(b, w, d, x=0.0, y=0.0, spread=spread)


# ================================================================ 装配器

def _crenellations(b, W, D, z_top, mat="stone_dark", end_post=False,
        end_h=None):
    """垛口齿阵（1.7 格一齿节奏）；end_post=True 时两端加通高端柱（端头段
    语义，end_h=端柱顶 z；缺省 = 垛口顶）。"""
    n = int((W - MERLON_GAP) // (MERLON_W + MERLON_GAP))
    span = MERLON_W * n + MERLON_GAP * (n - 1)
    x0 = (W - span) * 0.5
    for i in range(n):
        x = x0 + i * (MERLON_W + MERLON_GAP)
        b.box((MERLON_W, D * 0.92, MERLON_H), (x + MERLON_W * 0.5 - W * 0.5,
               0, z_top + MERLON_H * 0.5), mat, bevel=B.BEV_SMALL)
    if end_post:
        top = end_h if end_h else (z_top + MERLON_H + 14.0)
        for sx in (-1.0, 1.0):
            b.box((34, D + 14, top),
                  (sx * (W * 0.5 - 17.0), 0, top * 0.5),
                  "stone_dark", bevel=B.BEV_BIG)


def assemble_siege_wall(width_cells=8, gate=False, end_post=False, tier=2):
    """城墙段：墙基收分（stone_dark 底座）+ 粗料石砌墙身（stone）+ 垛口齿阵
    （1.7 格一齿节奏）+ 箭缝窗（正面凹缝）。gate=True 时中央开拱门洞（真洞 +
    暗腔内衬 + 半开门板）；end_post=True 时两端加通高端柱（端头段）。
    tier 三档对齐现有身位（全高含基座）：1=2.7 格 / 2=5.3 格 / 3=8.0 格。"""
    W = width_cells * B.CELL
    D = WALL_D
    b = B.Builder("siege_wall_w%d" % width_cells)
    b_contact_shadow(b, W, D, spread=30.0)

    total_h = TIER_TOTAL_H.get(tier, TIER_TOTAL_H[2])
    wall_h = total_h - BASE_H
    has_merlon = tier >= 2
    # 墙基收分（底座宽出 14/进深宽出 10，stone_dark 压色）
    b.box((W + 14, D + 10, BASE_H), (0, 0, BASE_H * 0.5), "stone_dark",
          bevel=B.BEV_BIG)

    # 墙身（拱门变体：中央真洞——两段墙 + 洞上拱梁拼出）
    if gate:
        seg_w = (W - GATE_W) * 0.5
        gh = wall_h
        for sx in (-1.0, 1.0):
            b.box((seg_w, D, gh), (sx * (GATE_W * 0.5 + seg_w * 0.5), 0,
                   BASE_H + gh * 0.5), "stone", bevel=B.BEV_BIG)
        # 洞上拱梁（直壁上沿到墙顶整块，底缘中央挖半圆由两侧墙+梁底拼出）
        lintel_h = wall_h - GATE_H
        b.box((GATE_W + 24, D, lintel_h),
              (0, 0, BASE_H + GATE_H + lintel_h * 0.5), "stone", bevel=B.BEV_BIG)
        # 拱腹（半圆弧拼面：11 段折面近似，stone_dark 压暗读作洞深）
        arch_r = GATE_W * 0.5
        seg = 11
        prev = (-arch_r, BASE_H + GATE_H)
        for i in range(1, seg + 1):
            a = math.pi * float(i) / float(seg)
            cur = (-math.cos(a) * arch_r, BASE_H + GATE_H + math.sin(a) * 20.0)
            b.poly([
                (prev[0], -D * 0.5, prev[1]), (cur[0], -D * 0.5, cur[1]),
                (cur[0], -D * 0.5, cur[1] - 1.0), (prev[0], -D * 0.5, prev[1] - 1.0),
            ], "cavity", outward=(0.0, -1.0, 0.0))
            prev = cur
        # 暗腔衬板（门洞后壁压暗——读出洞深）
        b.box((GATE_W - 8.0, 6.0, GATE_H - 6.0), (0, D * 0.42,
              BASE_H + (GATE_H - 6.0) * 0.5), "cavity")
        # 半开木门板（wood_dark 斜置一扇 + 门轴柱）
        b.box((GATE_W * 0.55, 8.0, GATE_H - 14.0),
              (-GATE_W * 0.22, -D * 0.5 + 4.0, BASE_H + (GATE_H - 14.0) * 0.5),
              "wood_dark", rot=(0.0, 0.35, 0.0), bevel=B.BEV_MID)
        for iz in (0.3, 0.7):
            b.box((10, 10, 8), (-GATE_W * 0.5 + 4.0, -D * 0.5 + 2.0,
                  BASE_H + GATE_H * iz), "iron", bevel=B.BEV_SMALL)
    else:
        b.box((W, D, wall_h), (0, 0, BASE_H + wall_h * 0.5), "stone",
              bevel=B.BEV_BIG)
        # 箭缝窗（正面两条竖缝：cavity 内嵌 + stone_dark 框）
        for cx in (-W * 0.22, W * 0.22):
            b.box((10, 10, 40), (cx, -D * 0.5 - 1.0,
                  BASE_H + wall_h * 0.55), "cavity")
            b.box((18, 6, 8), (cx, -D * 0.5 - 0.5, BASE_H + wall_h * 0.55 + 26.0),
                  "stone_dark", bevel=B.BEV_SMALL)
    # 水平腰线石带（tier≥2：两层色带破单色）
    if tier >= 2:
        b.box((W + 6, D + 4, 10), (0, 0, BASE_H + wall_h * 0.36), "stone_dark",
              bevel=B.BEV_SMALL)

    # 垛口（tier≥2；gate 变体齿沿全宽——门洞在 z 低位不冲突）
    if has_merlon:
        _crenellations(b, W, D, BASE_H + wall_h, end_post=end_post,
                       end_h=tier == 3)

    ob = b.to_object()
    spec = {
        "def": "siege_wall", "width_cells": width_cells, "tier": tier,
        "grid_w": W, "depth": D, "base_h": BASE_H, "wall_h": wall_h,
        "total_h": total_h, "gate": gate, "end_post": end_post,
    }
    return ob, spec


def assemble_siege_wall_end(width_cells=8, tier=3):
    """端头段：tier3 大墙身 + 两端通高端柱（墙线端头收边读法）。"""
    return assemble_siege_wall(width_cells, gate=False, end_post=True, tier=tier)


def assemble_siege_wall_gate(width_cells=8):
    """门洞变体：标准段中央开拱门洞 + 半开门板 + 暗腔。"""
    return assemble_siege_wall(width_cells, gate=True, end_post=False)


def assemble_siege_tower(width_cells=6):
    """攻城塔：木骨塔架（四角柱 + 三层板 + 顶平台）+ 前桥（斜放待放平）+
    前护板条 + 双斜撑 + 四轮（铁箍木轮）+ 顶部垛口圈。宽度 6 格。"""
    W = TOWER_W
    D = TOWER_D
    H = TOWER_H
    b = B.Builder("siege_tower_w%d" % width_cells)
    b_contact_shadow(b, W, D, spread=34.0)

    # 四角柱（timber 竖纹，全高）
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            b.box((22, 22, H), (sx * (W * 0.5 - 11.0), sy * (D * 0.5 - 11.0),
                  H * 0.5), "timber", bevel=B.BEV_BIG)
    # 层板 ×3（plank_wall 横板，层间绳扎）
    for i, lz in enumerate((66, 132, 198)):
        b.box((W, D, 12), (0, 0, lz), "plank_wall", bevel=B.BEV_MID)
        for sx in (-1.0, 1.0):
            b.box((12, 12, 8), (sx * (W * 0.5 - 11.0), 0, lz + 9.0), "rope",
                  bevel=B.BEV_SMALL)
    # 顶平台（宽出 24 出檐读法）
    b.box((W + 24, D + 20, 14), (0, 0, H - 7.0), "plank_wall", bevel=B.BEV_BIG)
    # 顶部垛口圈（前/后各一排齿——塔上守兵的掩体读法）
    n = 5
    step = (W - 56.0) / float(n)
    for i in range(n):
        x = -W * 0.5 + 28.0 + float(i) * step
        b.box((26, D * 0.5, 22), (x, -D * 0.5 + 10.0, H + 4.0),
              "timber", bevel=B.BEV_SMALL)
        b.box((26, D * 0.5, 22), (x, D * 0.5 - 10.0, H + 4.0),
              "timber", bevel=B.BEV_SMALL)
    # 前护板（x+ 朝墙面三层横板——挡箭）
    for i in range(3):
        b.box((10, D - 8.0, 22), (W * 0.5 + 2.0, 0,
              H - 52.0 + float(i) * 26.0), "plank_wall", bevel=B.BEV_MID)
    # 双斜撑（后侧 45° 顶到二层板）
    for sy in (-1.0, 1.0):
        b.box((14, 12, 86), (W * 0.5 - 30.0, sy * (D * 0.5 - 12.0), 40.0),
              "timber", rot=(math.radians(32.0) * sy, 0.0, 0.0), bevel=B.BEV_MID)
    # 前桥（从顶平台前伸斜放向墙头——放桥态）
    b.box((118, 64, 10), (W * 0.5 + 56.0, 0, H - 42.0), "plank_wall",
          rot=(0.0, 0.0, math.radians(14.0)), bevel=B.BEV_MID)
    for sy in (-1.0, 1.0):
        b.box((10, 10, 8), (W * 0.5 + 8.0, sy * 24.0, H - 14.0), "rope",
              bevel=B.BEV_SMALL)
    # 四轮（铁箍木轮：timber 圆柱，轴沿 Y——行进方向 X）
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            b.cylinder((sx * (W * 0.5 - 16.0), sy * (D * 0.5 - 6.0), 30.0),
                       30.0, 14.0, "timber", segments=14, axis="Y")
            b.cylinder((sx * (W * 0.5 - 16.0), sy * (D * 0.5 - 6.0), 30.0),
                       8.0, 17.0, "iron", segments=10, axis="Y")

    ob = b.to_object()
    spec = {
        "def": "siege_tower", "width_cells": width_cells,
        "grid_w": W, "depth": D, "total_h": H, "wheels": 4,
    }
    return ob, spec


ASSEMBLERS = {
    "wall": assemble_siege_wall,
    "wall_end": assemble_siege_wall_end,
    "wall_gate": assemble_siege_wall_gate,
    "tower": assemble_siege_tower,
}


# ================================================================ 渲染（复用 bake_export 相机/日光）

def _render_samples():
    import numpy as np

    only = [s for s in os.environ.get("SIEGE_ONLY", "").split(",") if s]
    os.makedirs(OUT_ROOT, exist_ok=True)
    sc = bpy.context.scene
    BE._setup_engine(sc)
    cam = BE._camera()
    _setup_materials()

    suns = [DN._sun(sc, *s) for s in BE.DAY_SUNS]
    day_w = BE._world("siege_day", BE.DAY_SKY[0], BE.DAY_SKY[1], BE.DAY_SKY[2],
                      gradient=True)

    metas = []
    for name, asm in sorted(ASSEMBLERS.items()):
        if only and name not in only:
            continue
        try:
            ob, spec = asm()
        except Exception as exc:
            import traceback
            traceback.print_exc()
            print("!! %s 装配失败: %s" % (name, exc))
            continue
        folder = os.path.join(OUT_ROOT, name)
        os.makedirs(folder, exist_ok=True)
        pts = B.shape_points(ob, skip_ground=False)
        fr = BE._frame(pts)
        sc.world = day_w
        ppu = 2.0
        BE._place(cam, fr, ppu)
        albedo = os.path.join(folder, "albedo.png")
        BE._shoot(albedo)
        # 卡元数据（units = 1x 逻辑 px；anchor = 前墙基线落点，世界→像素）
        pm = BE._px_maps(fr, ppu)
        col = (0.0 - pm["u0"]) * ppu
        row = pm["ry"] + pm["v0"] * ppu   # 世界基线 z=0 → 自顶像素行
        meta = {
            "card": "siege_" + name,
            "def": "siege_" + name,
            "units": [float(pm["rx"] / ppu), float(pm["ry"] / ppu)],
            "px": [pm["rx"] * 2, pm["ry"] * 2],
            "anchor": [col, 0.0, float(pm["ry"] - row)],
            "base_row_px": row,
            "spec": {k: v for k, v in spec.items()},
            "albedo": albedo.replace("\\", "/"),
        }
        with open(os.path.join(folder, "meta.json"), "w", encoding="utf-8") as fh:
            json.dump(meta, fh, ensure_ascii=False, indent=1)
        metas.append(meta)
        print("== %s → %s（%dx%d @2x，基线行 %.0f）" % (name, albedo,
              pm["rx"] * 2, pm["ry"] * 2, row))
        BE._drop([ob])

    index = os.path.join(OUT_ROOT, "index.json")
    with open(index, "w", encoding="utf-8") as fh:
        json.dump({"root": OUT_ROOT.replace("\\", "/"), "count": len(metas),
                   "assets": metas}, fh, ensure_ascii=False, indent=1)
    print("样图 %d 个 → %s" % (len(metas), OUT_ROOT))
    print("SIEGE_BAKE_OK")


def main():
    if os.environ.get("SIEGE_PROBE_ONLY"):
        for name, asm in sorted(ASSEMBLERS.items()):
            ob, spec = asm()
            m = B.measure(ob)
            print("%-10s 格宽 %3d → x(%6.1f,%6.1f) y(%5.1f,%5.1f) z(%6.1f,%6.1f)"
                  % (name, spec["width_cells"], m["x"][0], m["x"][1],
                     m["y"][0], m["y"][1], m["z"][0], m["z"][1]))
        return
    _setup_materials()
    _render_samples()


if __name__ == "__main__":
    main()
