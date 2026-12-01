# -*- coding: utf-8 -*-
"""eave.py —— 檐口朝街（词表 `eave`）的屋顶：贴建侧收檐 `eave_joined` 与单侧山墙 `gable_end`。

敞开块（没有贴建侧）的檐口朝街屋顶直接走 `buildings.roof_gable`——单块壳体卡的既有做法，在
`block.build_block` 里调，一笔不动，不进本文件。

贴建侧为什么要收檐
    abut 的相邻块在 x 上零缝相接（`compose.place`）。每块的山墙端出檐（`B.eave_over`，39~60 px）
    会整体探进邻块：邻块更高时，是插进人家立面的一截屋面「舌头」；同高时两块屋面在 2×出檐宽的
    带里共面重叠（花斑）。所以贴建侧的屋面在共用墙处收平（山墙端不出檐、不画那一侧的檩条端头），
    敞开侧照旧。`roof_gable` 的山墙端出檐两侧对称，这里用「屋面整体挪位 + 宽度补差」调出单侧出檐：
    w = W + over、x = ±over/2、gable_overhang = 0，屋面恰好落在〔贴建侧墙皮, 敞开侧墙皮 + over〕。
    被这个挪位带歪的两样（檐下 AO 暗带、檩条端头）在 `roof_gable` 里关掉，回到块的中心坐标重画，
    公式与 `roof_gable` 逐行相同。贴建侧的山墙不开阁楼窗洞、不加山墙木骨——窗台 / 窗楣 / 木骨
    外探 4~6 px，邻块更矮时会在它的屋面之上露出一排小凸头。勒脚 / 腰线 / 隅石在贴建侧的
    外扩由 `block_trim` 收。
"""

import math

import buildings as B
from .kit import GABLE_T, RAFTERS, eave_ao_band


def eave_joined(b, m, W, roof_depth, over, eave, yc, ao_faces, ao, closed):
    """檐口朝街的屋顶，山墙端只在敞开侧出檐（贴建侧在共用墙处收平）。

    `closed` = 贴建侧（"left" / "right" 的集合）；两侧都贴建时屋面恰好盖满块宽。
    屋面板 / 正脊压顶 / 檐口断面 / 封山板 / 茅草束仍由 `B.roof_gable` 画（出檐挪位见模块头注），
    檐下 AO 暗带与檩条端头在这里按块的墙角重画。其余入参与 `block.build_block` 调 `roof_gable` 的同名。"""
    left, right = "left" in closed, "right" in closed
    if left and right:
        w, x = W, 0.0
    else:
        s = -1.0 if right else 1.0            # 敞开侧的方向（右侧贴建 → 敞开侧在左）
        w, x = W + over, s * over / 2.0
    r = B.roof_gable(b, w, roof_depth, m["rise"], over, m["roof"], x=x, y=yc, z=eave,
                     thickness=m["roof_thickness"],
                     mat_under=m.get("roof_under") or "wood_dark",
                     gable_overhang=0.0, cap_size=m["roof_cap"],
                     cap_mat=m.get("roof_cap_mat"), board_h=m["roof_board"],
                     eave_ao=False, rafter_ends=0)
    rise, t, fam = m["rise"], m["roof_thickness"], B._roof_family(m["roof"])
    if ao:
        lo = -W / 2.0 - (0.0 if left else 1.0)
        hi = W / 2.0 + (0.0 if right else 1.0)
        for k, fy in enumerate(ao_faces):
            if fy is None:
                continue
            eave_ao_band(b, rise, over, eave, (lo + hi) / 2.0, hi - lo, fy,
                         -1.0 if k == 0 else 1.0)
    half, ca = r["half_span"], math.cos(math.radians(r["angle_deg"]))
    n_r, (lo, hi) = RAFTERS
    for sx in (-1.0, 1.0):
        if (sx < 0.0 and left) or (sx > 0.0 and right):
            continue
        for sign in (-1.0, 1.0):
            sal = int(sx * 3 + sign * 7)
            for i in range(n_r):
                f = 0.05 + 0.09 * (i / float(max(1, n_r - 1)))
                ext = lo + (hi - lo) * (0.5 + 0.5 * B._jit(i, 11 + sal))
                if fam == "thatch":             # 草檐半掩：出挑收敛
                    ext *= 0.6
                ln = 12.0 + ext
                yrc = yc + sign * (half * (1.0 - f))
                ztop = eave + rise * f - ca * t * 0.5 + 1.0       # 顶面贴屋面下皮
                zocc = eave - B.AO_TILT_TAN * (half * f) - ca * t * 0.5
                zbot = min(zocc - 12.0, ztop - 10.0)              # 露在遮挡线下
                b.box_bottom((ln, 10.0, ztop - zbot),
                             (sx * (W / 2.0 + ext - ln / 2.0), yrc), zbot, "wood_dark",
                             ends=((1, 0, 0), "wood_end"))
    return r


def gable_end(b, sx, W, span, rise, z, yc, mat, hole):
    """一侧山墙三角（檐口朝街屋顶的两端）：`buildings.gable_infill` 的单侧版——那个函数两端同画、
    两端共用一个洞，贴建侧要「有墙、不开阁楼窗洞」只能单侧画。敞开侧的分解式与它逐行相同。

    hole=None 画实心三角；hole=(u, ow, z0, z1) 开一个矩形真洞（u = 窗心的 y，z 绝对高度）。"""
    half = span / 2.0
    cx = sx * (W / 2.0 - GABLE_T / 2.0)
    if hole is None:
        b.profile_x(cx, GABLE_T, [(yc - half, z), (yc + half, z), (yc, z + rise)], mat)
        return

    def hw(zz):
        return max(0.0, half * (1.0 - (zz - z) / rise))

    u, ow, z0, z1 = hole
    h0, h1 = u - ow / 2.0, u + ow / 2.0
    z0 = min(max(z0, z + 1.0), z + rise - 1.0)
    z1 = min(max(z1, z0 + 1.0), z + rise - 1.0)
    w0, w1 = hw(z0), hw(z1)
    b.profile_x(cx, GABLE_T, [(yc - half, z), (yc + half, z), (yc + w0, z0), (yc - w0, z0)], mat)
    if h0 > yc - w1:                            # 洞口左右（贴洞沿的竖边 + 斜边）
        b.profile_x(cx, GABLE_T, [(yc - w0, z0), (h0, z0), (h0, z1), (yc - w1, z1)], mat)
    if h1 < yc + w1:
        b.profile_x(cx, GABLE_T, [(h1, z0), (yc + w0, z0), (yc + w1, z1), (h1, z1)], mat)
    b.profile_x(cx, GABLE_T, [(yc - w1, z1), (yc + w1, z1), (yc, z + rise)], mat)
