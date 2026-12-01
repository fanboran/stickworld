# -*- coding: utf-8 -*-
"""round.py —— 圆润厚重茅草（PB-12g）：`roof_shape="round"` 的檐口朝街屋顶。

规格（任务书 PB-12g「胖墩墩的拱形轮廓、垂坠草须」）
    普通茅草顶是两块平板 + 檐缘草卷；这一版把整片屋顶做成**一个圆胖的草罩子**：
    * 顺坡截面是一段**向上鼓**的弧（近檐陡、近脊平），不是直线三角；
    * 屋脊沿街是一条**拱起的圆肩**——中间最高、两端低约四成（`END_DROP`），正面的
      上轮廓因此是一道宽拱，而不是一条直脊；
    * 整片屋顶是**实心厚料**（截面从拱面一直填到墙顶以下），比普通草顶厚一倍不止——
      胖墩墩的体量来自厚度与拱顶，不是把坡度改陡；
    * 檐口外缘再卷一道更粗的草檐卷（半径 11~17 px），檐下挂**两排**垂坠草须：
      粗草束 22~40 px 长，间着 2~3 px 宽的细长草须 30~48 px，近乎垂直下垂、微微外撇。
      普通草顶的草束只有 14~20 px 齐刷刷一排，长度差别是两种形制最主要的识别点。

贴建侧（`closed`）与檐口朝街屋顶同一套收法
    贴建侧的屋面在共用墙处收平（不出檐、端面埋进邻块墙里），敞开侧照常出檐；
    两块都贴建时屋面恰好盖满块宽。两端的草罩端面只在敞开侧画（贴建侧埋进邻块墙里）。

为什么不并进 `buildings.roof_gable`
    那个函数被单块壳体卡与所有既有组合配方共用，必须逐像素不动；胖拱是**另一种屋顶形制**
    （曲面草罩 + 拱脊 + 两排草须），走独立函数、只在块 spec 写了 `roof_shape` 时进来。
"""

import math

from mathutils import Vector

import buildings as B
from .kit import eave_ao_band

#: 顺坡截面采样段数（每坡）：6 段在 26° 俯角下已经读不出折线，再多只费面
SEG = 6

#: 沿街方向采样段数（拱脊的弧度）：按块宽自适应，每段约 40 px
SEG_X_TARGET = 40.0

#: 屋脊两端相对中间的下沉比例（0 = 直脊；0.52 = 两端脊高只有中间的 48%）
END_DROP = 0.52

#: 檐口外卷：截面外伸 / 下沉量（px）
CURL_OUT = 10.0
CURL_DOWN = 13.0

#: 拱面下皮压进墙顶的深度（px）：屋面与墙顶之间不露缝
UNDER = 6.0

#: 檐缘草卷半径上下限
ROLL_MIN, ROLL_MAX = 13.0, 21.0


def _arch(t):
    """顺坡截面高函数：t=0 檐口 → 1 屋脊；近檐陡、近脊平（正弦四分之一弧）。"""
    return math.sin(0.5 * math.pi * max(0.0, min(1.0, t)))


def _end_scale(s):
    """沿街方向的脊高系数：s=0 块心 → 1 端头；两端下沉 `END_DROP`。"""
    return 1.0 - END_DROP * (max(0.0, min(1.0, s)) ** 1.35)


def round_eave(b, m, W, roof_depth, over, eave, yc, closed=(), ao_faces=(), ao=True):
    """圆润厚重茅草屋顶（檐口朝街）。入参与 `block_roofs.eave.eave_joined` 的同一组，
    另加 `closed` 贴建侧。

    返回与 `buildings.roof_gable` 同键的 dict（檐口 / 屋脊高、坡长、坡度角）。
    """
    left, right = "left" in closed, "right" in closed
    if left and right:
        w, x = float(W), 0.0
    elif not left and not right:
        w, x = float(W) + 2.0 * over, 0.0
    else:
        s = -1.0 if right else 1.0            # 敞开侧的方向（右侧贴建 → 敞开侧在左）
        w, x = float(W) + over, s * over / 2.0
    rise = float(m["rise"])
    mat = m["roof"]
    half = float(roof_depth) / 2.0 + float(over)
    nx = max(6, min(48, int(round(w / SEG_X_TARGET))))

    def surf(u, sign, t):
        """草罩上表面：u 沿街坐标、sign=-1 前坡 / +1 后坡、t=0 檐口 → 1 屋脊。"""
        s = abs(u) / max(1e-6, w / 2.0)
        z = eave + rise * _arch(t) * _end_scale(s)
        yy = yc + sign * half * (1.0 - t)
        return Vector((x + u, yy, z))

    # ---- 草罩上表面：两块曲面网格（前坡 / 后坡），拱脊在中间相接
    for sign in (-1.0, 1.0):
        outward = (0.0, float(sign) * 0.45, 1.0)
        for i in range(nx):
            u0 = -w / 2.0 + w * i / float(nx)
            u1 = -w / 2.0 + w * (i + 1) / float(nx)
            for j in range(SEG):
                t0, t1 = j / float(SEG), (j + 1) / float(SEG)
                pts = [surf(u0, sign, t0), surf(u1, sign, t0),
                       surf(u1, sign, t1), surf(u0, sign, t1)]
                b.poly([tuple(p) for p in pts], mat, outward=outward)
        # 檐下封口（eave 到墙顶下 UNDER）：檐口卷后面不露空心
        for i in range(nx):
            u0 = -w / 2.0 + w * i / float(nx)
            u1 = -w / 2.0 + w * (i + 1) / float(nx)
            zt = eave
            y_in = yc + sign * (half - 2.0)
            y_out = yc + sign * half
            b.poly([(x + u0, y_out, zt), (x + u1, y_out, zt),
                    (x + u1, y_in, eave - UNDER), (x + u0, y_in, eave - UNDER)],
                   mat, outward=(0.0, float(sign) * -0.2, -1.0))

    # ---- 两端的草罩端面（敞开侧；贴建侧埋进邻块墙里）
    for sx in (-1.0, 1.0):
        if (sx < 0.0 and left) or (sx > 0.0 and right):
            continue
        x_end = x + sx * (w / 2.0)
        g = _end_scale(1.0)
        prof = []
        for sign in (-1.0, 1.0):
            ts = range(0, SEG + 1) if sign < 0 else range(SEG, -1, -1)
            for j in ts:
                t = j / float(SEG)
                yy = yc + sign * half * (1.0 - t)
                prof.append((yy, eave + rise * _arch(t) * g))
        prof.append((yc + half, eave - UNDER))
        prof.append((yc - half, eave - UNDER))
        b.poly([(x_end, p[0], p[1]) for p in prof], mat, outward=(sx, 0.0, 0.0))

    # ---- 檐缘草卷：更粗的压扁束状截面（前 / 后檐），逐段半径微抖 → 参差感
    roll_r = min(ROLL_MAX, max(ROLL_MIN, float(m["roof_thickness"]) * 1.10))
    for sign in (-1.0, 1.0):
        b.ellipse_prism((x, yc + sign * (half + CURL_OUT * 0.35),
                         eave - CURL_DOWN * 0.55),
                        roll_r, roll_r * B.STRAW_ROLL_SQUASH, w - 4.0, mat,
                        segments=10, axis="X", jitter=0.12,
                        seed=int(sign < 0.0))

    # ---- 拱脊：沿脊线（随 u 起拱）压一道粗草卷，脊两侧披长草穗
    ridge_r = min(28.0, max(16.0, rise * 0.20))
    n_r = max(4, int(round(w / 36.0)))
    for i in range(n_r):
        u0 = -w / 2.0 + w * i / float(n_r)
        u1 = -w / 2.0 + w * (i + 1) / float(n_r)
        s0 = abs(u0) / max(1e-6, w / 2.0)
        s1 = abs(u1) / max(1e-6, w / 2.0)
        z0 = eave + rise * _end_scale(s0)
        z1 = eave + rise * _end_scale(s1)
        seg = math.hypot(u1 - u0, z1 - z0)
        ax = Vector(((u1 - u0) / max(1e-6, seg), 0.0, (z1 - z0) / max(1e-6, seg)))
        ay = Vector((0.0, 1.0, 0.0))
        c = Vector((x + (u0 + u1) / 2.0, yc, (z0 + z1) / 2.0 - ridge_r * 0.20))
        b.box_oriented(c, (ax, ay, ax.cross(ay).normalized()),
                       (seg / 2.0 + 1.0, ridge_r, ridge_r * 0.58), mat)
    n_s = max(6, min(30, int(round(w / 16.0))))
    ax0 = Vector((1.0, 0.0, 0.0))
    for sgn in (-1.0, 1.0):
        for i in range(n_s):
            u = -w / 2.0 + w * (i + 0.5) / n_s
            s = abs(u) / max(1e-6, w / 2.0)
            z_ridge = eave + rise * _end_scale(s)
            j0, j1 = B._jit(i, 61), B._jit(i, 83)
            ln = 20.0 + 12.0 * j0
            tilt = 0.62 + 0.22 * (0.5 + 0.5 * j1)
            d = Vector((0.0, sgn * math.sin(tilt), -math.cos(tilt)))
            c = (Vector((x + u, yc + sgn * ridge_r * 0.58, z_ridge + ridge_r * 0.18))
                 + d * (ln * 0.5))
            b.box_oriented(c, (ax0, d, ax0.cross(d).normalized()),
                           (4.6, ln / 2.0, 3.8), "straw")

    # ---- 垂坠草须：前 / 后檐各两排——粗草束（长 22~40）+ 间插细长草须（30~48）
    n_b = max(10, min(52, int(round(w / 12.0))))
    ax0 = Vector((1.0, 0.0, 0.0))
    for sign in (-1.0, 1.0):
        y_lip = yc + sign * (half + CURL_OUT * 0.70)
        z_lip = eave - CURL_DOWN * 0.90
        for i in range(n_b):
            u = -w / 2.0 + w * (i + 0.5) / n_b
            j0, j1, j2 = B._jit(i, 5), B._jit(i, 17), B._jit(i, 29)
            # 粗草束
            bw_ = 6.0 + 2.0 * j0
            ln_ = 22.0 + 18.0 * j1
            bt_ = 4.6 + 1.3 * j2
            tilt = 0.10 + 0.26 * (0.5 + 0.5 * j0)
            d = Vector((0.0, sign * math.sin(tilt), -math.cos(tilt)))
            c = Vector((x + u, y_lip, z_lip)) + d * (ln_ * 0.5)
            b.box_oriented(c, (ax0, d, ax0.cross(d).normalized()),
                           (bw_ / 2.0, ln_ / 2.0, bt_ / 2.0), "straw")
            # 细长草须（隔一棵插一根：长度与下垂都更放得开）
            if i % 2 == 0:
                ln2 = 30.0 + 18.0 * j2
                tilt2 = 0.05 + 0.20 * (0.5 + 0.5 * j1)
                d2 = Vector((0.0, sign * math.sin(tilt2), -math.cos(tilt2)))
                c2 = Vector((x + u + (j0 - 0.5) * 5.0, y_lip + sign * 2.0,
                             z_lip - 1.0)) + d2 * (ln2 * 0.5)
                b.box_oriented(c2, (ax0, d2, ax0.cross(d2).normalized()),
                               (1.4, ln2 / 2.0, 1.2), "straw")

    # ---- 檐下 AO 暗带：贴前 / 后墙皮（与普通草顶同一做法，位置按出檐遮挡线）
    if ao:
        lo = -W / 2.0 - (0.0 if left else 1.0)
        hi = W / 2.0 + (0.0 if right else 1.0)
        for k, fy in enumerate(ao_faces):
            if fy is None:
                continue
            eave_ao_band(b, rise, over, eave, (lo + hi) / 2.0, hi - lo, fy,
                         -1.0 if k == 0 else 1.0)

    slope = math.hypot(half, rise)
    return {"ridge_len": w, "half_span": half, "slope_len": slope,
            "angle_deg": math.degrees(math.atan2(rise, half)),
            "eave_z": eave, "ridge_z": eave + rise, "shape": "round"}
