# -*- coding: utf-8 -*-
"""portal.py —— 拱门与台阶（部件 arch）：定位（纯函数）+ 几何（函数内才导入 buildings）。

设计依据：docs/技术/架构/建筑管线/块组合装配器.md §2.3（部件）、
docs/设计/系统/19-建筑规制与模块化拼接.md §十四（市政厅 / 小教堂 / 大教堂的「大门」标志件）。
`attach.plan` 调 `arch_site` 算实做坐标（不 import bpy——单测在系统 Python 里跑），
`attach.attach_parts` 调 `draw` 落笔。坐标口径同 `attach.py`：一律组合坐标。

挂在 at 点名的 door / gate 开口上。块生成器已经给这间开了矩形洞、画了平楣门套（门框 8 厚、
楣 8 高；大门是 18 高的过梁），那部分几何不动（单块指纹不许变）——拱门是**贴在墙前的一圈
拱券板**，把它盖掉：
  拱券板   `buildings.arch_wall1`（真洞 + 平滑拱腹），板厚 `PLATE_D`（前探 14、后埋 2）；
           洞比旧门洞每侧宽 `ARCH_REVEAL`（让开旧门框与大门扇的外框），板的两翼各宽
           `JAMB_W`——窄塔（西塔那种门贴着角部隅石的）收到 `JAMB_MIN`，板不超出塔身；
  楣石     白石横梁，高 `LINTEL_H`（门 14 / 大门 22）：整根压过旧的平楣门套；
  拱腹暗腔 楣石顶到拱腹之间的半月形，凹进板面 8 的近黑暗板——读作门洞上方的深门楣腔；
  拱券石   沿拱腹外沿排一圈料石，正中一块拱顶石略大；起拱线上一对拱脚托石；
  大台阶   3 级（门）/ 4 级（大门），踏面 `STAIR_TREAD`，宽 = 拱洞 + 两侧各一级；顶与门口
           踏步石同高 `STAIR_TOP`——门洞开在离地 8 px 处，台阶再高就埋门扇。踢面压一条
           深色石带（上沿略高出踏面）：一级一明一暗，26° 俯视下才读得出是一级级台阶。
拱形 style（配方透传）：`round` 半圆（起拱线到二层窗台放不下半圆时自动压成弧拱）/
`point` 尖拱（哥特式）。板顶上限 = 二层窗台唇之下（`WINDOW_ZONE`）——拱券不得切上层的窗；
拱券顶落在层间腰线带里时抬到腰线顶（只抬不压）。
门开间前立着柱廊门厅（PB-6b 的 porch）时不画：它的檐枋底在门楣之上 ~40 px，26° 俯角下
把门上方整段墙挡掉，拱头一寸也露不出来。
"""

import math

#: 拱洞比旧门洞每侧宽出多少：让开旧门框（8）与大门扇的外框（9）
ARCH_REVEAL = 11.0
#: 拱券板两翼宽（= 台阶一级的进深）与下限
JAMB_W, JAMB_MIN = 20.0, 8.0
#: 块正面两角的隅石带宽（`block_trim.quoins`：22 宽 + 外探）——钟面（belfry）也让开它
QUOIN_ZONE = 46.0
#: 拱券板厚：前探 14、后埋 2
PLATE_D = 16.0
#: 尖拱矢高 / 跨（灯亭的尖拱头也按它）
POINT_RISE = 0.72
#: 台阶：踏面进深、顶面高（= 门口踏步石 `step_stone` 的 10）
STAIR_TREAD, STAIR_TOP = 20.0, 10.0
#: 新楣石高：盖过旧门楣（8）与旧大门过梁（18）
LINTEL_H = {"door": 14.0, "gate": 22.0}
#: 二层窗台唇以下（石窗台 62 − 唇 10 − 余 4）：拱券板的顶不许进来
WINDOW_ZONE = 48.0
ARCH_STYLES = ("round", "point")

#: 本文件接的部件名（`attach._SITE` 里对应的 `_*` 只做定位，几何从这里走）
PARTS = ("arch",)


def r1(v):
    """实做表里的浮点收到 0.1（同 `attach._r`）。"""
    return round(float(v), 1)


def style_error(style, allowed, what):
    return "不认识的%s %r（%s）" % (what, style, " / ".join(allowed))


def porch_in_front(rows, h, x):
    """门开间前有没有柱廊门厅：role=porch 的块，x 范围盖住开口中心、背面贴着本块前脸。"""
    y_w = h["spec"]["y_face"][0] + h["dy"]
    for g in rows:
        if g["blk"].get("role") != "porch":
            continue
        sp = g["spec"]
        if (g["dx"] - sp["W"] / 2.0 <= x <= g["dx"] + sp["W"] / 2.0
                and abs(g["dy"] + sp["D"] / 2.0 - y_w) <= 2.0):
            return True
    return False


def arch_site(h, op, style, porch=False):
    """拱门 + 大台阶的实做坐标。`op` = 挂点开间的开口 `(kind, x, w, z0, z1)`（块内坐标）。"""
    if porch:
        return None, "门开间前有柱廊门厅，拱头会被它的檐枋挡住"
    if h["dz"]:
        return None, "拱门只挂落地块"
    if style is not None and style not in ARCH_STYLES:
        return None, style_error(style, ARCH_STYLES, "拱形")
    kind, lx, ow, _z0, z1 = op
    sp = h["spec"]
    profile = style or "round"
    aw = ow + 2.0 * ARCH_REVEAL
    jw = max(JAMB_MIN, min(JAMB_W, sp["W"] / 2.0 - aw / 2.0 - QUOIN_ZONE))
    pw = aw + 2.0 * jw
    y_w = sp["y_face"][0] + h["dy"]
    z_lintel = z1 - 2.0
    z_spring = z_lintel + LINTEL_H[kind]
    multi = len(sp["floor_z"]) > 1
    z_limit = sp["floor_z"][1] + WINDOW_ZONE if multi else sp["eave_h"] - 6.0
    head = aw / 2.0 if profile == "round" else aw * POINT_RISE
    head = min(head, z_limit - jw - z_spring)
    if head < aw * 0.3:
        return None, "门楣之上到二层窗台之间放不下拱"
    z_cap = z_spring + head + jw
    if multi and sp["floor_z"][1] - 14.0 < z_cap < sp["floor_z"][1]:
        z_cap = sp["floor_z"][1]            # 拱券顶落在腰线带里：抬到腰线顶（只抬不压）
    steps = 4 if kind == "gate" else 3
    return dict(px=r1(lx + h["dx"]), y=r1(y_w), aw=r1(aw), jw=r1(jw), pw=r1(pw),
                z_step=STAIR_TOP, z_lintel=r1(z_lintel), lintel_h=LINTEL_H[kind],
                z_spring=r1(z_spring), head=r1(head), z_crown=r1(z_spring + head),
                z_cap=r1(z_cap), profile=profile, steps=steps, tread=STAIR_TREAD,
                stair_w=r1(aw + 2.0 * STAIR_TREAD),
                stair_y=r1(y_w - steps * STAIR_TREAD),
                mat=h["m"]["walls"], trim="white_stone"), ""


# ---------------------------------------------------------------------------
# 几何（要 bpy：`buildings` 在函数里导入；坐标一律照实做表）
# ---------------------------------------------------------------------------


def arch_curve(half, head, profile, steps=16):
    """拱腹曲线上的点 [(u, z)]：右拱脚 → 拱顶 → 左拱脚，与 `buildings.arch_wall1` 同一条式子。"""
    out = []
    for k in range(steps + 1):
        th = math.pi * k / float(steps)
        u = half * math.cos(th)
        c = head * math.sin(th) if profile == "round" else head * (1.0 - abs(u) / half) ** 0.62
        out.append((u, c))
    return out


def _voussoirs(b, cx, y, z_spring, half, head, profile, mat, nb):
    """沿拱腹外沿排一圈料石（拱券石），正中一块拱顶石略大、多探出 2。"""
    import buildings as B
    pts = arch_curve(half, head, profile, nb)
    for k, (p0, p1) in enumerate(zip(pts, pts[1:])):
        ax, az = cx + p0[0], z_spring + p0[1]
        bx, bz = cx + p1[0], z_spring + p1[1]
        ln = math.hypot(bx - ax, bz - az)
        if ln < 1e-6:
            continue
        t = ((bx - ax) / ln, (bz - az) / ln)
        mx, mz = (ax + bx) / 2.0 - cx, (az + bz) / 2.0 - z_spring
        nx, nz = -t[1], t[0]                       # 取背离洞心的那一条法线
        if nx * mx + nz * mz < 0.0:
            nx, nz = -nx, -nz
        key = (nb % 2 == 1 and k == nb // 2)
        thick = 12.0 + (2.0 if key else 0.0)
        c = (mx + cx + nx * thick / 2.0, y, mz + z_spring + nz * thick / 2.0)
        b.box_oriented(c, ((nx, 0.0, nz), (0.0, 1.0, 0.0), (t[0], 0.0, t[1])),
                       (thick / 2.0, 10.0, max(4.0, ln / 2.0 * (1.15 if key else 1.04))),
                       mat, bevel=B.BEV_SMALL)


def draw_arch(b, s):
    """拱门 + 大台阶（`s` = `arch_site` 的返回值经实做表）。"""
    import buildings as B
    x, yw = s["px"], s["y"]
    aw, jw, pw, half = s["aw"], s["jw"], s["pw"], s["aw"] / 2.0
    z0, zl, zs = s["z_step"], s["z_lintel"], s["z_spring"]
    mat, trim = s["mat"], s["trim"]
    # ---- 大台阶：落地实心箱（顶 = z_step × 已升级数），踢面压深色石带
    n, tread, w = s["steps"], s["tread"], s["stair_w"]
    for i in range(n):                            # i = 0 最下一级
        top = z0 * (i + 1) / n
        y_out = yw - tread * (n - i)              # 这一级的前缘
        depth = tread + (2.0 if i == n - 1 else 0.0)
        b.box_bottom((w, depth, top), (x, y_out + depth / 2.0), 0.0, "stone",
                     bevel=B.BEV_BIG)
        b.box_bottom((w, 2.5, top - z0 / n + 0.6), (x, y_out - 0.75), top - z0 / n,
                     "stone_dark")
    # ---- 拱券板：真洞 + 平滑拱腹（前探 14、后埋 2）
    B.arch_wall1(b, pw, s["z_cap"] - z0, PLATE_D, mat, x, yw - PLATE_D / 2.0 + 2.0, z0,
                 ow=aw, z0=z0, z1=zs, head=s["head"], profile=s["profile"], steps=16)
    # ---- 楣石：整根压过旧的平楣门套
    b.box_bottom((aw + 8.0, 20.0, s["lintel_h"]), (x, yw - 8.0), zl, trim, bevel=B.BEV_BIG)
    # ---- 拱腹暗腔：楣石顶到拱腹的半月形，凹进板面 8
    y_t = yw - 6.0
    pts = [(x + u, y_t, zs + c) for (u, c) in arch_curve(half, s["head"], s["profile"])]
    b.poly(pts, "cavity", outward=(0.0, -1.0, 0.0))
    # ---- 拱券石 + 拱脚托石
    _voussoirs(b, x, yw - 8.0, zs, half, s["head"], s["profile"], trim,
               9 if s["profile"] == "round" else 13)
    for sx in (-1.0, 1.0):
        b.box_bottom((jw + 6.0, 20.0, 10.0), (x + sx * (half + jw / 2.0), yw - 8.0),
                     zs - 5.0, trim, bevel=B.BEV_BIG)


def draw(part, b, s, h=None):
    """按部件名落笔（`attach.attach_parts` 调）：`s` = 实做表那一项。"""
    draw_arch(b, s)
