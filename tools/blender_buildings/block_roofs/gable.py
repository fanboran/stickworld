# -*- coding: utf-8 -*-
"""gable.py —— 山墙朝街（词表 `gable`）的屋顶 `gable_front`：屋脊沿 Y，临街看到山墙三角 + 阁楼小窗。

屋面走 `buildings.roof_gable_y`（行会堂的做法）；山墙三角的分解式同 `buildings.gable_infill`
（洞口下梯形 + 洞口左右两块 + 洞口上三角，斜边仍是整条直线），换成朝 -Y 的前脸。做法与收边的
缘由见 `gable_front`。`closed`（贴建侧）的收法只有一条：那一侧的檐口出檐取消、屋面收进邻块墙里
`GABLE_EMBED`——邻块比本块高时，出檐会横穿邻块立面（钟楼贴教堂主体右侧、西塔贴大教堂 nave
左侧都是这种组合）；山墙三角与腰线压顶照旧。"""

import buildings as B
from .kit import GABLE_T, GARRET_LIFT, VERGE, profile_y

#: 贴建侧屋面收进邻块墙里的深度（px）：不收到墙皮会与邻块墙皮共面打架，负出檐 4 藏在墙里
GABLE_EMBED = 4.0


def _holed_gable(b, half_w, rise, z, cy, mat, hole):
    """前脸山墙三角（底边 2×half_w、高 rise、底在 z），中间开一个矩形真洞 hole=(u, ow, z0, z1)。
    分解同 `buildings.gable_infill`：洞口下梯形 + 洞口左右两块 + 洞口上三角，斜边仍是整条直线。"""

    def hw(zz):
        return max(0.0, half_w * (1.0 - (zz - z) / rise))

    u, ow, z0, z1 = hole
    h0, h1 = u - ow / 2.0, u + ow / 2.0
    z0 = min(max(z0, z + 1.0), z + rise - 1.0)
    z1 = min(max(z1, z0 + 1.0), z + rise - 1.0)
    w0, w1 = hw(z0), hw(z1)
    profile_y(b, cy, GABLE_T, [(-half_w, z), (half_w, z), (w0, z0), (-w0, z0)], mat)
    if h0 > -w1:
        profile_y(b, cy, GABLE_T, [(-w0, z0), (h0, z0), (h0, z1), (-w1, z1)], mat)
    if h1 < w1:
        profile_y(b, cy, GABLE_T, [(h1, z0), (w0, z0), (w1, z1), (h1, z1)], mat)
    profile_y(b, cy, GABLE_T, [(-w1, z1), (w1, z1), (0.0, z + rise)], mat)


def gable_front(b, m, W, roof_depth, eave, yc, yf, yb, win_frame, closed=()):
    """山墙朝街：屋脊沿 Y，临街看到山墙三角 + 阁楼小窗（`garret` 档，挂前脸正中）。

    屋面 = `B.roof_gable_y`（做法同行会堂：檐口出檐 `B.eave_over`、坡缘出檐 `VERGE`）；后山墙封楼顶。
    `closed` 的贴建侧：那一侧檐口出檐取消、屋面收进邻块墙里 `GABLE_EMBED`（邻块比本块高时出檐
    会横穿邻块立面）；草檐卷也不落笔。
    山墙收边按材质：木族（`m["frame"]`）前脸加 `B.gable_timber`（系梁 + 两腰戗檐 + 领梁 + 领梁以上
    的中柱——整根中柱会从阁楼窗中间穿过去，所以下半截不画）；砖石沿两腰压顶石，料取材质行的 `rake`
    （没写回落 `m["quoins"]`——石砖 / 砖族的隅石料是白石，压顶也是白石，行为不变；乱石琢石族不出隅石，
    压顶是蓝灰小石，所以单独给 `rake`），也盖住屋面下皮与山墙斜边之间的楔形缝。"""
    rise, t, over = m["rise"], m["roof_thickness"], B.eave_over(W)
    over_l = -GABLE_EMBED if "left" in closed else over
    over_r = -GABLE_EMBED if "right" in closed else over
    mat, fam = m["roof"], B._roof_family(m["roof"])
    gable_mat = m.get("walls_upper") or m["walls"]
    rake_mat = m.get("rake") or m["quoins"]       # 山墙压顶料：两腰都没有就不画
    ridge = eave + rise
    span_y = roof_depth + 2.0 * VERGE
    kw = dict(thickness=t, over_y=VERGE,
              mat_under=m.get("roof_under") or "wood_dark", cap_size=m["roof_cap"],
              cap_mat=m.get("roof_cap_mat") or ("stone_dark" if fam == "tile" else
                                                 "iron" if fam == "glass" else "wood_dark"),
              board_mat=m.get("roof_under") or "wood_dark", board_h=m["roof_board"])
    if fam == "thatch":
        kw["eave_board"] = False                # 草顶的檐口是草檐卷，不是封檐板
    B.roof_gable_y(b, W, roof_depth, rise, over, mat, x=0.0, y=yc, z=eave,
                   over_x_left=over_l, over_x_right=over_r, **kw)
    if fam == "thatch":
        roll_r = min(9.0, max(6.0, t * 0.35))
        for sign in (-1.0, 1.0):
            ox = over_l if sign < 0.0 else over_r
            if ox < 0.0:                        # 贴建侧的草檐卷收进邻块墙里，不落笔
                continue
            b.ellipse_prism((sign * (W / 2.0 + ox + 1.0), yc, eave - roll_r * 0.70),
                            roll_r * B.STRAW_ROLL_SQUASH, roll_r, span_y - 4.0, mat,
                            segments=9, axis="Y", jitter=0.10, seed=int(sign < 0.0))
    # ---- 后山墙（封楼顶）与前山墙（阁楼窗真洞）
    profile_y(b, yb - GABLE_T / 2.0, GABLE_T,
              [(-W / 2.0, eave), (W / 2.0, eave), (0.0, ridge)], gable_mat)
    gw = B.win_rect(B.WIN_GABLE, bay_w=roof_depth * 0.5, floor_z=eave)
    if m["frame"]:
        gw["z0"] += GARRET_LIFT                  # 窗台抬到系梁之上
    gw["z1"] = gw["z0"] + gw["oh"]
    gw["u"] = 0.0
    _holed_gable(b, W / 2.0, rise, eave, yf + GABLE_T / 2.0, gable_mat,
                 (0.0, gw["ow"], gw["z0"], gw["z1"]))
    B.put_window(b, gw, 0.0, yf, frame_mat=win_frame)
    # ---- 山墙收边
    if m["frame"]:
        collar = 0.55
        B.gable_timber(b, W, rise, m["frame"], (0.0, yf), eave, axis="X", face_dir=-1.0,
                       thick=11.0, king=False, collar=collar)
        zc = eave + rise * collar
        hgt = (ridge - 6.0) - (zc + 11.0 * 0.7)
        if hgt > 4.0:                            # 领梁以上的中柱（`gable_timber` 的 king 下半截会让窗洞，自己补上半截）
            b.box_bottom((11.0, 7.0, hgt), (0.0, yf - 0.5), zc + 11.0 * 0.7, m["frame"],
                         bevel=B.BEV_MID)
    elif rake_mat:
        for sx in (-1.0, 1.0):                   # 压顶石，顺两腰
            B.strut(b, (sx * (W / 2.0 - 12.0), yf - 1.0,
                        ridge - rise * (W / 2.0 - 12.0) / (W / 2.0) + 3.0),
                    (0.0, yf - 1.0, ridge - 2.0), 19.0, rake_mat)
    return {"ridge_z": ridge, "gable_w": gw}
