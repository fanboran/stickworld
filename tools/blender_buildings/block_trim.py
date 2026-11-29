# -*- coding: utf-8 -*-
"""block_trim.py —— 块生成器的块体收边件：石勒脚 `footing` / 层间腰线 `belt` / 隅石 `quoins` /
窗顶横楣 `bay_rails` / 挑台托架 `jetty_corbel`（`block.build_block` 调）。

带 `closed`（贴建侧）入参的三样（勒脚 / 腰线 / 隅石）：abut 的相邻块零缝相接，收边件在贴建侧**不外扩**
——外扩的 4~6 px 会探到邻块立面上，成一个小凸头；同材质两块的隅石还在缝上共面重叠（屋面的收法在
`block_roofs.eave`）。`closed` 为空的敞开块，几何与 `buildings` 里的同名件逐一对应（`buildings.quoins`
是 front + sides 两端同画，这里逐侧照搬一遍，好跳过贴建侧）。
"""

import buildings as B


def footing(b, W, D, h, mat, gaps=(), closed=()):
    """石勒脚：贴地深色石带（不是灰白台基平台）。

    HD-2D 烘卡端关了 `buildings.plinth()`（创始人：地面灰白台基别烘进卡），
    但木/石/砖族的外观识别需要"石勒脚"——这里用**深色石带 + 小外扩**直接砌，
    不依赖 PLINTH_ENABLED，也不会读成悬浮台基。

    `gaps` = 门口 / 大门口的 (x0, x1) 让位段（给踏步留口）；空 = 整圈不断。
    `closed` = 贴建侧：那一侧不外扩（外扩的 5 px 会探到邻块立面上，成一个小凸头）。
    """
    if h <= 0.0:
        return
    lip = 5.0
    span = (-W / 2.0 - lip, W / 2.0 + lip)
    if closed:                                  # 贴建侧收到墙皮
        span = (-W / 2.0 if "left" in closed else span[0],
                W / 2.0 if "right" in closed else span[1])
    if not gaps:
        if closed:
            b.box_bottom((span[1] - span[0], D + 2.0 * lip, h),
                         ((span[0] + span[1]) / 2.0, 0.0), 0.0, mat, bevel=B.BEV_BIG)
            return
        b.box_bottom((W + 2.0 * lip, D + 2.0 * lip, h), (0.0, 0.0), 0.0, mat,
                     bevel=B.BEV_BIG)
        return
    for (x0, x1) in B._solid_segments(span, list(gaps)):
        b.box_bottom((x1 - x0, D + 2.0 * lip, h), ((x0 + x1) / 2.0, 0.0), 0.0,
                     mat, bevel=B.BEV_BIG)


def belt(b, m, W, depth, z, yc, closed=()):
    """层间腰线：一整套外扩压条（正面/背面/两侧都能读到）。贴建侧不外扩（同 `footing`）。

    木族是深色木带（中心随外挑后的体块），石 / 砖是白石压条；都倒角。"""
    if m["belt"] == "timber":
        mat, out = "timber", 4.0
    elif m["belt"]:
        mat, out, yc = m["belt"], 5.0, 0.0
    else:
        return
    lo = -W / 2.0 - (0.0 if "left" in closed else out)
    hi = W / 2.0 + (0.0 if "right" in closed else out)
    b.box_bottom((hi - lo, depth + 2.0 * out, 14.0), ((lo + hi) / 2.0, yc), z - 14.0, mat,
                 bevel=B.BEV_BIG)


def quoins(b, W, D, h, mat, yf0, z, wt, closed):
    """隅石的贴建版：`buildings.quoins`（front + sides）逐块照搬，跳过贴建侧那一对角。

    隅石在墙角外探约 6 px，贴建侧那一对会探到邻块立面上——同材质两块的隅石还在缝上共面重叠。"""
    n = max(1, int(h / 46.0))
    for i in range(n):
        zz = z + i * 46.0
        hh = min(46.0 * 0.58, z + h - zz)
        if hh < 6.0:
            break
        for sx in (-1.0, 1.0):
            if (sx < 0.0 and "left" in closed) or (sx > 0.0 and "right" in closed):
                continue
            b.box_bottom((22.0, 14.0, hh),
                         (sx * (W / 2.0 - wt - 22.0 * 0.24), yf0 + wt / 2.0 - D / 2.0 + 3.0),
                         zz, mat, bevel=B.BEV_BIG)
            b.box_bottom((14.0, 22.0, hh),
                         (sx * (W / 2.0 - wt - 3.0), yf0 + wt / 2.0 - D / 2.0 + D * 0.18),
                         zz, mat, bevel=B.BEV_BIG)


def bay_rails(b, W, bays, wins, y_face, post=16.0, x=0.0):
    """窗顶横楣贯通到所在开间两侧柱子的内皮（只画有窗的开间）。

    单扇窗自带的木楣只比洞口宽一点，两头悬在灰泥上像一片帽檐；接到柱子上才读得出
    木骨架的「梁」。柱位公式与 `timber_frame` 的竖柱同一条，别各算各的。

    `x` / `W` = 这一段的墙心与宽（`_seg` 的 u 相对墙心，窗位置也一并换算到段心系）：
    木骨按非敞口段分调用时（`block_openings.ground_layout` 的 `wall_segs`），横楣跟着段走，
    不按整块宽摆。"""
    n = bays + 1
    xs = [-W / 2.0 + post / 2.0 + (W - post) * i / float(n - 1) for i in range(n)]
    for w in wins:
        cu = w["cx"] - x
        for i in range(n - 1):
            if xs[i] - 1.0 <= cu <= xs[i + 1] + 1.0:
                B._seg(b, "X", (x, y_face), -1.0, xs[i] + post / 2.0,
                       xs[i + 1] - post / 2.0, -3.0, 5.0, w["z1"] - 2.0, w["z1"] + 8.0,
                       "timber", bevel=B.BEV_MID)
                break


#: 挑台托架的高 / 宽（px）：14 ≈ 18 cm 见方的一根短梁
JETTY_CORBEL_W, JETTY_CORBEL_H = 14.0, 14.0
#: 腰线的厚（`belt` 的 14）：托架顶贴在它的底面
BELT_T = 14.0


def jetty_corbel(b, x, y_wall, y_face, z, w=JETTY_CORBEL_W, h=JETTY_CORBEL_H):
    """挑台下的木托架：从下层墙面探出、托住外挑层腰线的一根短梁（通体深色 timber，同木梁口径）。

    腰线（`belt`）是外挑层的楼板边梁：z − BELT_T ~ z、前脸在 `y_face − 4`。托架紧贴它的底面
    （再往下 h 高），脚埋进下层墙面（`y_wall + 2`，不露缝），头顶到腰线前脸后退 3——不抢腰线
    这条横贯整幅立面的线。`y_face` = 外挑层前墙外皮、`y_wall` = 下层前墙外皮（外挑 = 两者之差）。

    为什么是横梁不是斜撑：下层的窗顶到腰线只有 28 px（窗顶横楣占 z − 30 ~ z − 20），塞不下一根
    45° 的撑——撑脚会踩在窗楣上。外挑 26 px 时墙面到腰线前脸有 30 px 水平净空，短梁正好填满；
    外挑很小时（从前的 8 px）这根梁几乎整个埋在腰线与墙带里，看不见——所以加大外挑后它才成景。
    26° 俯视下看得见的是它的前端面：比腰线底沿再往下约 h − 4 px。端面不走 `wood_end`（浅色年轮是
    原木墙的语汇）：深色骨架下挂一排浅方块读成钉子头，倒角吃光就够把它从腰线里分出来。"""
    y_back = y_wall + 2.0
    y_front = y_face - 3.0
    b.box_bottom((w, y_back - y_front, h), (x, (y_back + y_front) / 2.0),
                 z - BELT_T - h, "timber", bevel=B.BEV_MID)
