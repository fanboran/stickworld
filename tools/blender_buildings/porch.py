# -*- coding: utf-8 -*-
"""porch.py —— 柱廊门厅：role="porch" 的 `front` 块，画成密列柱 + 檐部 + 单坡屋面 + 踏步台。

设计依据：docs/技术/架构/建筑管线/块组合装配器.md §2.1（块）/ §三（Blender 侧施工）、
任务书 PB-6b 第 2 条。组合器把 porch 块落成「宿主临街面之前、占宿主一个开间」的一格宽块
（`placement.D_PORCH` 进深），块生成器不把它当实墙小房——本文件是这类块的几何出口，
`composed.build_composition` 见 `role == "porch"` 就调 `build_porch`，不走 `block.build_block`。

几何（坐标 = 块内坐标，组合平移由 `placement.placement_of` 给；相机在 -Y）
    踏步台  上层石台（`W+16` 宽，顶 = 柱脚高 `STEP_TOP`），前缘再压一级低踏步；台面向宿主方向
            多伸 8px 埋进前墙，接缝不露空。
    柱列    沿块宽等距 4~6 根（按块宽定，`_column_count`）：方柱 18×18（`block.py` 敞口段前柱
            同一做法：`B.post(size=18, mat="timber")`），柱脚落在踏步台顶。
    檐部    柱顶一道通长檐枋（architrave）+ 其上外挑一道檐口板（cornice）；檐口板前脸就是
            单坡屋面的低侧檐边。
    屋面板  单坡沿 **Y**（与附属块的 X 向单坡不同）：高压边贴宿主前脸（埋进墙 4px），低侧落在
            檐口板上。坡度 `ROOF_RISE / run` ≈ 29°，比烘焙相机俯角（20°/26°）陡——坡角贴着
            俯角时只看得到一块边板（PB-5c 门斗的同一条经验）。
    贴墙檐枋 高压边下一道木枋压在前墙上（后脸埋进墙 4px），读作「檐部贴着主楼」。

柱高 / 檐口高度为什么是这几个数
    柱高取木族一层净高再收一点（195 vs 205），让檐口板顶 + 单坡升到宿主墙前时落在主楼
    一层腰线之上、二层窗台之下（石主楼二层窗台 ≈ 299px）：柱廊顶不切二层窗，也不压一层腰线
    看不见。`_column_count` 的间距按 48px 一档，224px 的 7 格开间得 5 根，密列感足。
"""

import math

from mathutils import Vector

import buildings as B
from placement import D_PORCH

#: 踏步台：上层台顶（= 柱脚高）、前缘低踏步高
STEP_TOP = 10.0
STEP_LOW = 5.0

#: 柱（方柱边长 / 柱高）与檐部（檐枋高厚、檐口板高厚）
COL_SIZE = 18.0
COL_H = 195.0
BEAM_H = 18.0
BEAM_D = 24.0
CORNICE_H = 8.0
CORNICE_D = 30.0

#: 单坡屋面：高压边（贴宿主）相对低侧的升高、埋进宿主前墙的深度、两端出挑
ROOF_RISE = 48.0
ROOF_EMBED = 4.0
SIDE_OVER = 12.0

#: 柱列根数的目标间距（px）与上下限（任务书：4~6 根）
COL_PITCH = 48.0
COL_MIN, COL_MAX = 4, 6


def _column_count(W):
    """沿块宽等距布几根柱：按 48px 间距取整、夹进 4~6 根，再退到偶数。

    柱列必须对称且**正中不开柱**——5 根时正中一根正对门洞，把入口挡住；4 / 6 根时门落在
    中间两柱之间，视线直通门扇。"""
    n = max(COL_MIN, min(COL_MAX, int(round(W / COL_PITCH))))
    return n if n % 2 == 0 else n - 1


def _column_xs(W, n):
    """n 根柱的 x：两端各内缩 16px，其余等距。"""
    inset = 16.0
    if n == 1:
        return [0.0]
    lo, hi = -W / 2.0 + inset, W / 2.0 - inset
    return [lo + (hi - lo) * i / float(n - 1) for i in range(n)]


def build_porch(spec, m, t):
    """柱廊门厅的块几何：返回 (object, block_spec)，block_spec 字段同 `block.build_block`。"""
    if int(spec["storeys"]) != 1:
        raise ValueError("柱廊门厅只支持 1 层，收到 %d 层" % int(spec["storeys"]))
    if spec.get("roof") != "shed":
        raise ValueError("柱廊门厅的屋面按单坡做，收到 roof=%r" % spec.get("roof"))
    W = int(spec["width_cells"]) * B.CELL
    D = D_PORCH
    frame = m["frame"] or "timber"
    roof_mat = m["roof"]
    rt = m["roof_thickness"]
    b = B.Builder(spec["name"])

    # ---- 踏步台（上层台顶 = 柱脚；前缘一级低踏步）
    b.box_bottom((W + 16.0, D + 16.0, STEP_TOP), (0.0, 4.0), 0.0,
                 m["footing"] or "stone_dark", bevel=B.BEV_MID)
    B.step_stone(b, w=W + 32.0, depth=16.0, h=STEP_LOW, x=0.0, y=-D / 2.0 - 8.0,
                 z=0.0, mat=m["footing"] or "stone_dark")

    # ---- 密列柱：柱脚在台顶，柱顶 = 檐口（eave）
    eave = STEP_TOP + COL_H
    y_col = -D / 2.0 + 11.0
    for px in _column_xs(W, _column_count(W)):
        B.post(b, COL_SIZE, COL_H, frame, px, y_col, STEP_TOP)

    # ---- 檐部：通长檐枋 + 外挑檐口板（檐口板前脸 = 屋面低侧檐边）
    B.beam(b, W + 12.0, BEAM_H, BEAM_D, frame, 0.0, y_col, eave)
    z_cornice = eave + BEAM_H
    B.beam(b, W + 2.0 * SIDE_OVER, CORNICE_H, CORNICE_D, frame, 0.0, y_col, z_cornice)

    # ---- 单坡屋面板：低侧檐边搭在檐口板前脸、高压边贴宿主前脸（埋 4px）
    y_low = y_col - CORNICE_D / 2.0
    y_wall = D / 2.0 + ROOF_EMBED
    run = y_wall - y_low
    ang = math.atan2(ROOF_RISE, run)
    ca, sa = math.cos(ang), math.sin(ang)
    z_low = z_cornice + CORNICE_H + (rt / 2.0) / ca     # 下皮正好落在檐口板顶
    z_wall = z_low + ROOF_RISE
    slope = math.hypot(run, ROOF_RISE)
    roof_w = W + 2.0 * SIDE_OVER
    center = Vector((0.0, (y_low + y_wall) / 2.0, (z_low + z_wall) / 2.0))
    down = Vector((0.0, -ca, -sa))                     # 顺坡向下（朝街）
    up = Vector((0.0, -sa, ca))                        # 屋面上法线
    axes = (Vector((1.0, 0.0, 0.0)), down, Vector((0.0, sa, -ca)))
    b.box_oriented(center, axes, (roof_w / 2.0, slope / 2.0, rt / 2.0), roof_mat,
                   uv_axes=(Vector((1.0, 0.0, 0.0)), down))
    # 檐底望板：出檐段从下往上看是同色木板，不是屋面底板
    b.box_oriented(center - up * (rt / 2.0 + 1.5), axes,
                   (roof_w / 2.0 - 2.0, slope / 2.0, 1.2), "wood_dark")

    # ---- 贴墙檐枋：高压边压在主楼前墙上（后脸埋进墙 4px），把屋面「挂」到墙上
    b.box_bottom((W + 8.0, 12.0, 16.0), (0.0, D / 2.0 - 2.0),
                 z_wall - rt / 2.0 - 14.0, frame, bevel=B.BEV_MID)

    block_spec = {
        "W": W, "D": D, "depth": D, "jetty": 0.0, "bays": 1,
        "plinth_h": STEP_TOP, "storey_h": [COL_H], "eave_h": eave,
        "overhang": SIDE_OVER, "floor_z": [STEP_TOP, eave], "y_face": [-D / 2.0],
        "door_w": t["door_w"], "openings": [], "windows": [],
        "chimney_x": None, "chimney_y": None, "chimney_w": 30.0,
        # 单坡沿 Y（不是附属块那种沿 X 的 shed_line），部件侧的口径不适用，留 None 不写第二份真相
        "roof": "shed", "shed_line": None, "stall_counter_top": None,
    }
    return b.to_object(), block_spec
