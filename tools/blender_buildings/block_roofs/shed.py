# -*- coding: utf-8 -*-
"""shed.py —— 单坡（词表 `shed`）：`shed_line`（定屋面线）→ `shed_shell`（墙顶顺坡收口）→
`shed_frame`（前脸木骨）→ `shed_roof`，`block.build_block` 依次调。

单坡的屋面线（`shed_line`）
    高压边在贴主导块一侧的墙皮处、不出檐；低侧是檐口，出檐走 `B.eave_over`；前后是坡边不是檐口，
    取短檐 `VERGE`（同 `roof_gable_y` 的坡缘口径）。三个约束定一条线：
      ① 高压边不高于主导块的墙顶（`spec["shed_cap"]`）——再高就穿主导块的屋面；
      ② 低侧外墙处屋面要装得下本块的开口——矩形墙带顶（开口顶 + 2）最高做到屋面板里、不露出板面；
      ③ 离低侧最近的那扇窗，靠外一侧的洞沿处屋面要高出窗楣 `CLEAR_H` 再加坡缘出檐的遮挡量
         （窗楣不被自家坡缘压住）。
    能多陡就多陡（≤ 材质的 rise）。主导块只有一层、附属也是一层时（cottage / smithy / barn 的一层
    主块），②③ 把线压到近乎水平：附属的窗顶离主导块墙顶只剩 20~36 px，放不下带坡的屋面——
    要坡度就得改配方（附属用更矮的层高或更小的窗），不在屋顶子域里硬凑。
"""

import math

from mathutils import Vector

import buildings as B
from .kit import (BAND_ABOVE_OPENING, BOARD_GAP, CAM_TILT_TAN, CLEAR_H, LINTEL_H, RAFTERS, VERGE,
                  _Y, clip_under, profile_y)


def shed_line(m, W, eave, items, wins, s, cap=None):
    """单坡屋面线：返回 dict(z_out, z_in, zb)。

    z_out / z_in = 屋面中面在低侧外墙 / 高压边一侧墙皮处的高；zb = 前 / 后墙矩形墙带（开口都在带里）
    的顶。三个约束见模块头注；`cap` = 高压边的上限（主导块墙顶），None 表示不限。
    `items` / `wins` = `block_openings.ground_layout` 的非窗开口与首层窗；`s` 低侧方向。
    上限低到屋面压住开口时抛 ValueError（不静默出一张窗被埋的卡）。"""
    rise, t, over = m["rise"], m["roof_thickness"], B.eave_over(W)
    z_in = eave + rise if cap is None else min(eave + rise, float(cap))
    tops = [z1 + LINTEL_H for (_k, _x, _w, _z0, z1) in items]
    tops += [w["z1"] + max(w.get("head", 0.0), LINTEL_H) for w in wins]
    z_open = max(tops) if tops else eave
    # 离低侧外墙最近的洞沿（距外墙的 x 距离）
    near = [(W / 2.0 - s * cx - ow / 2.0) for (_k, cx, ow, _z0, _z1) in items]
    near += [(W / 2.0 - s * w["cx"] - w["ow"] / 2.0) for w in wins]
    x_near = max(1.0, min(near)) if near else W / 2.0
    x_near = min(x_near, W - 1.0)
    z_need = z_open + CLEAR_H + VERGE * CAM_TILT_TAN
    # 先按最陡估板厚方向，定下坡度后再按实际坡角复核一遍
    r_vis = (z_in - z_need) * W / (W - x_near)
    drop = min(rise, max(0.0, r_vis))
    for _ in range(2):
        ca = math.cos(math.atan2(drop, W + over))
        # 墙带顶最多做到屋面板里（不露出板面）：低侧外墙处的屋面中面至少要这么高
        r_band = z_in - (z_open + BAND_ABOVE_OPENING + 1.0 - t / (2.0 * ca))
        drop = min(rise, max(0.0, r_vis), max(0.0, r_band))
    z_out = z_in - drop
    ca = math.cos(math.atan2(drop, W + over))
    zb = max(z_open + BAND_ABOVE_OPENING, z_out - t / (2.0 * ca) - BOARD_GAP)
    if zb > z_out + t / (2.0 * ca) - 1.0 + 0.5:      # 半像素容差：②绑死时两条界重合
        raise ValueError("单坡块：屋面线压到开口——高压边上限 %.1f 太低（开口顶 %.1f）"
                         % (z_in, z_open))
    return {"z_out": z_out, "z_in": z_in, "zb": zb}


def shed_shell(b, m, W, D, z0, wt, front_openings, s, line):
    """单坡块的四面墙：前 / 后墙 = 矩形墙带（开口在带里）+ 顺坡补到屋面的墙；两侧墙各自到本侧屋面。

    `s` 低侧方向；`line` = `shed_line` 的返回值。墙带的顶在屋面下皮之下，补的那块顶 = 屋面中面
    （墙顶埋进屋面板里，不留缝）：屋面低于矩形墙顶处等于把墙切齐，高于处等于补齐。"""
    z_out, z_in, zb = line["z_out"], line["z_in"], line["zb"]
    wall = m["walls"]

    def zr(x):                                   # 屋面中面在 x 处的高
        return z_out + (z_in - z_out) * (W / 2.0 - s * x) / W

    xa, xb = -W / 2.0 + wt, W / 2.0 - wt
    ztop = max(zr(xa), zr(xb)) + 1.0
    filler = clip_under([(xa, zb), (xb, zb), (xb, ztop), (xa, ztop)], (xa, zr(xa)), (xb, zr(xb)))
    for (y, ops) in ((-D / 2.0 + wt / 2.0, front_openings), (D / 2.0 - wt / 2.0, ())):
        B.wall_panel(b, W - 2.0 * wt, zb - z0, wt, wall, 0.0, y, z0, openings=ops)
        if len(filler) >= 3:
            profile_y(b, y, wt, filler, wall)
    for sx in (-1.0, 1.0):
        B.wall_panel(b, D, zr(sx * W / 2.0) - z0, wt, wall, sx * (W / 2.0 - wt / 2.0), 0.0, z0,
                     axis="Y")


def shed_frame(b, m, W, z0, s, line, yf, bays, openings):
    """单坡块首层前脸的木骨：`B.timber_frame` 的顶带落到矩形墙带顶（屋面最低处的下皮之下），
    再沿坡加一根坡梁（屋面下皮之上贴着屋面的那根木料）。入参同 `block.build_block` 首层木骨那一句。"""
    zb = line["zb"]
    B.timber_frame(b, W, zb - z0, m["frame"], (0.0, yf), z0, depth=7.0, post=15.0,
                   top_band=18.0, bays=bays, braces=True, side_braces=True, openings=openings)
    rise = line["z_in"] - line["z_out"]
    ln = math.hypot(W, rise)
    if ln < 1e-6:
        return
    d = Vector((s * W, 0.0, -rise)) / ln         # 顺坡向下
    n = d.cross(_Y)
    bh = 13.0
    off = m["roof_thickness"] / 2.0 + bh / 2.0   # 梁心到屋面中面的垂距
    c = Vector((0.0, yf - 0.5, (line["z_in"] + line["z_out"]) / 2.0)) - n * off
    b.box_oriented(c, (d, _Y, n), (ln / 2.0, 3.5, bh / 2.0), m["frame"], bevel=B.BEV_MID)


def shed_roof(b, m, W, roof_depth, s, line, yc, yf, yb, ao=True):
    """单坡屋面：一块顺 X 的斜板，高压边贴墙不出檐、低侧檐口出檐 `B.eave_over`、前后坡缘出檐 `VERGE`。

    构件对应 `roof_gable`：屋面板 / 望板 / 坡缘封山板 / 檐口断面（草檐卷或封檐板 + 瓦口瓦条 + 瓦当）/
    坡缘檩条端头 / 檐下 AO 暗带（顺坡的斜条）。没有正脊压顶。`s` 低侧方向；`line` = `shed_line` 的返回值；
    yc / yf / yb = 所在层的体块中心 y / 前墙外皮 / 后墙外皮。"""
    z_out, z_in = line["z_out"], line["z_in"]
    rise = z_in - z_out
    t, over, mat = m["roof_thickness"], B.eave_over(W), m["roof"]
    fam = B._roof_family(mat)
    run = W + over                                 # 檐口边到高压边的水平投影
    x_e, x_i = s * (W / 2.0 + over), -s * W / 2.0  # 檐口边 / 高压边
    z_e = z_out - rise * over / W                  # 檐口边处屋面中面高
    span_y = roof_depth + 2.0 * VERGE
    ang = math.atan2(z_in - z_e, run)
    ca, sa = math.cos(ang), math.sin(ang)
    ext_i = t * 0.5 * sa                           # 斜板端面不竖直：补这一点，下角才够得到贴建墙皮
    ln = math.hypot(run, z_in - z_e) + ext_i
    d = Vector((s * run, 0.0, -(z_in - z_e))).normalized()     # 顺坡向下
    n = d.cross(_Y)
    c = Vector(((x_e + x_i) / 2.0, yc, (z_e + z_in) / 2.0)) - d * (ext_i / 2.0)
    uvx = (_Y, d)
    b.box_oriented(c, (d, _Y, n), (ln / 2.0, span_y / 2.0, t / 2.0), mat, uv_axes=uvx)
    b.box_oriented(c - n * (t / 2.0 + 1.0), (d, _Y, n),
                   (ln / 2.0 - 2.0, span_y / 2.0 - 2.0, 1.0), "wood_dark", uv_axes=uvx)
    # ---- 坡缘封山板（前后各一条，同 `roof_gable` ①b）
    for sy in (-1.0, 1.0):
        b.box_oriented(Vector((c.x, yc + sy * (span_y / 2.0 - 7.0), c.z)), (d, _Y, n),
                       (ln / 2.0 - 2.0, 3.25, t / 2.0 + 1.5),
                       mat if fam == "thatch" else "wood_dark")
    # ---- 檐口断面（低侧，沿 Y；同 `roof_gable` ①）
    fmat = "wood_dark"
    if fam == "thatch":
        roll_r = min(9.0, max(6.0, t * 0.35))
        b.ellipse_prism((x_e + s * 1.0, yc, z_e - roll_r * 0.70), roll_r * B.STRAW_ROLL_SQUASH,
                        roll_r, span_y - 4.0, mat, segments=9, axis="Y", jitter=0.10, seed=1)
    else:
        bh = min(10.0, max(6.0, m["roof_board"] if m["roof_board"] else 8.5))
        b.box_bottom((9.0, span_y - 1.0, bh), (x_e + s * 1.0, yc), z_e - bh * 0.62, fmat,
                     bevel=B.BEV_MID, ends=((0, 1, 0), "wood_end"))
        nt = max(6, min(44, int(round(span_y / 15.0))))
        for i in range(nt):
            yu = yc - span_y / 2.0 + span_y * (i + 0.5) / nt
            bw_ = 12.5 + 2.5 * B._jit(i, 42)
            dp_ = 15.0 + 3.5 * B._jit(i, 74)
            hh_ = 7.0 + 1.6 * B._jit(i, 98)
            zt_ = z_e - 1.0 + 1.3 * B._jit(i, 132)
            x_out = x_e + s * (2.5 + dp_ * 0.5)  # 瓦条外端面 = 檐口外沿
            if fam == "tile":
                dp2 = dp_ - 2.6                 # 瓦条收短，最外一段让给瓦当圆盘
                b.box_bottom((dp2, bw_, hh_), (x_out - s * (dp2 * 0.5 + 2.6), yu), zt_, mat)
                b.cylinder((x_out - s * 1.6, yu, zt_ + hh_ * 0.5), hh_ * 0.46, 3.2, mat,
                           segments=6, axis="X", bevel=B.BEV_SMALL, bevel_threshold=70.0)
            else:
                b.box_bottom((dp_, bw_, hh_), (x_e + s * 2.5, yu), zt_, fmat)
    # ---- 檐下 AO 暗带（顺坡；顶面压到坡缘遮挡线之下）
    if ao:
        ah = max(10.0, min(14.0, 7.0 + m["rise"] * 0.06))
        ln_w = math.hypot(W, rise)
        drop = VERGE * B.AO_TILT_TAN + 2.0 + ah / 2.0
        for (fy, sgn) in ((yf, -1.0), (yb, 1.0)):
            b.box_oriented(Vector((0.0, fy - sgn * 1.5, (z_in + z_out) / 2.0 - drop)), (d, _Y, n),
                           (ln_w / 2.0, 4.5, ah * ca / 2.0), "shadow_ao")
    # ---- 坡缘檩条端头（前后坡缘各一排；同 `roof_gable` ③，出挑方向换成 Y）
    n_r, (lo, hi) = RAFTERS
    for (fy, sgn) in ((yf, -1.0), (yb, 1.0)):
        sal = int(s * 3 + sgn * 7)
        for i in range(n_r):
            f = 0.05 + 0.09 * (i / float(max(1, n_r - 1)))
            ext = lo + (hi - lo) * (0.5 + 0.5 * B._jit(i, 11 + sal))
            if fam == "thatch":
                ext *= 0.6
            lnr = 12.0 + ext
            xf = x_e - s * run * f
            zf = z_e + (z_in - z_e) * f
            ztop = zf - ca * t * 0.5 + 1.0
            zocc = zf - B.AO_TILT_TAN * (run * f) - ca * t * 0.5
            zbot = min(zocc - 12.0, ztop - 10.0)
            b.box_bottom((10.0, lnr, ztop - zbot), (xf, fy + sgn * (ext - 12.0) / 2.0), zbot,
                         fmat, ends=((0, 1, 0), "wood_end"))
    return {"z_out": z_out, "z_in": z_in, "angle_deg": math.degrees(ang)}
