# -*- coding: utf-8 -*-
"""kit.py —— 屋顶子域（`block_roofs` 包）的共用件：常量与三种屋顶都要用的小工具。

坐标约定同 `buildings.py`：正面朝 -Y、+Z 向上；`s = +1` 表示低侧 / 敞开侧在 +X（右），`-1` 在左。
"""

import math

from mathutils import Vector

import buildings as B

#: 坡缘出檐（px）：山墙朝街的前后坡边、单坡的前后坡边。坡缘不是檐口，取 `roof_gable_y` 的短檐口径
#: （行会堂 16、`roof_gable_y` 缺省 18）；檐口出檐仍走 `B.eave_over`
VERGE = 16.0
#: 烘卡俯角（`blender_proto.TILT` = 26°）下坡缘出檐在墙面上遮掉的高度比例
CAM_TILT_TAN = math.tan(math.radians(26.0))
#: 窗楣高（`buildings.window` 的平楣压在洞口顶沿上 8）与窗楣到坡缘遮挡线的净空
LINTEL_H = 8.0
CLEAR_H = 4.0
#: 屋面下皮到矩形墙带顶的余量；矩形墙带顶高出开口顶的量
BOARD_GAP = 3.0
BAND_ABOVE_OPENING = 2.0
#: 山墙朝街、木族前脸：阁楼窗相对 `garret` 档窗台再抬的高（让开山墙底部的系梁）
GARRET_LIFT = 6.0
#: 山墙三角的墙厚（同 `gable_infill`）
GABLE_T = 14.0
#: 檩条端头每端的根数与出挑范围（同 `roof_gable` 缺省）
RAFTERS = (3, (6.0, 14.0))

#: Y 轴单位向量（顺坡方向的叉乘用）
_Y = Vector((0.0, 1.0, 0.0))


def profile_y(b, cy, thickness, prof, mat):
    """沿 Y 拉伸的多边形板：prof = XZ 平面多边形 [(x, z), ...]（逆时针、闭合）。

    `Builder.profile_x` 的换轴写法——那个沿 X 拉、给左右两侧的山墙用；这个沿 Y 拉，给朝 -Y 的
    前脸（山墙朝街的三角、单坡顺坡补的墙）用。"""
    y0, y1 = cy - thickness / 2.0, cy + thickness / 2.0
    n = len(prof)
    b.poly([(p[0], y0, p[1]) for p in prof], mat, outward=(0.0, -1.0, 0.0))
    b.poly([(p[0], y1, p[1]) for p in prof], mat, outward=(0.0, 1.0, 0.0))
    for i in range(n):
        p0, p1 = prof[i], prof[(i + 1) % n]
        dx, dz = p1[0] - p0[0], p1[1] - p0[1]
        ln = math.hypot(dx, dz)
        if ln < 1e-9:
            continue
        b.poly([(p0[0], y0, p0[1]), (p1[0], y0, p1[1]), (p1[0], y1, p1[1]),
                (p0[0], y1, p0[1])], mat, outward=(dz / ln, 0.0, -dx / ln))


def clip_under(poly, a, b):
    """多边形裁到有向直线 a→b 的下方（x 向右时 z 较小的一侧）；Sutherland–Hodgman 单边裁剪。"""
    ax, az = a
    bx, bz = b

    def side(p):
        return (bx - ax) * (p[1] - az) - (bz - az) * (p[0] - ax)

    out = []
    n = len(poly)
    for i in range(n):
        p, q = poly[i], poly[(i + 1) % n]
        sp, sq = side(p), side(q)
        if sp <= 0.0:
            out.append(p)
        if (sp < 0.0 < sq) or (sq < 0.0 < sp):
            t = sp / (sp - sq)
            out.append((p[0] + (q[0] - p[0]) * t, p[1] + (q[1] - p[1]) * t))
    return out


def eave_ao_band(b, rise, overhang, z_edge, x_center, width, fy, sign):
    """檐下 AO 暗带的一条（`roof_gable` ② 的那一行 box）：顶面压到出檐遮挡线之下，高 10~14。"""
    ah = max(10.0, min(14.0, 7.0 + rise * 0.06))
    top = z_edge - overhang * B.AO_TILT_TAN - 2.0
    b.box_bottom((width, 9.0, ah), (x_center, fy - sign * 1.5), top - ah, "shadow_ao")
