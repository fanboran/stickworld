# -*- coding: utf-8 -*-
"""tiers.py —— 宽度档表与任意块宽的档位行（纯数据 + 纯函数，不依赖 Blender，可直接单测）。

宽度档行 = 进深 D（px）+ 门宽 door_w（px）+ 开间数，块生成器 `block.build_block(spec, m, t)`
按它定进深与门洞宽。两个来源：

* 五个宽度档（`SHELL_TIERS`）是单块壳体卡的矩阵——卡库就烘这五种宽，开间数由档给。
* 组合建筑的块是 1~5 开间 × 6/7/8 格（块组合装配器 §2.1），宽度多半不落在这五档上；
  这时用 `tier_for(width_cells, bays)`：落在档上原样返回档位行，落在档之间按拐点分段线性
  插值进深、两端夹住，门宽 18 格起用宽门。开间数由调用方给（组合块的开间数来自配方）。
"""

#: 宽度档：D = 进深、door_w = 门宽、bays = 开间数（与 buildings.py 的尺度口径一致）。
SHELL_TIERS = {
    12: dict(D=192.0, door_w=52.0, bays=2),   # 5.0 米：2 开间 × 6 格
    16: dict(D=208.0, door_w=52.0, bays=2),   # 6.7 米：2 开间 × 8 格
    18: dict(D=224.0, door_w=56.0, bays=3),   # 7.6 米：3 开间 × 6 格
    20: dict(D=224.0, door_w=56.0, bays=3),   # 8.4 米：3 开间
    24: dict(D=240.0, door_w=56.0, bays=3),   # 10.1 米：3 开间 × 8 格
}

#: 窄于最窄档不再变浅（一开间的附属块照样是「一间深」的厢房，不做薄纸片）
#: 宽于最宽档每格加深 4 px（约 0.17 米），封顶 _MAX_DEPTH
_WIDE_STEP = 4.0
_MAX_DEPTH = 272.0

#: 用宽门的起始块宽（格）
_WIDE_DOOR_FROM = 18


def tier_for(width_cells, bays):
    """任意块宽的档位行 `dict(D, door_w, bays)`（见模块头注）。"""
    w = int(width_cells)
    pts = sorted((k, row["D"]) for k, row in SHELL_TIERS.items())
    if w <= pts[0][0]:
        depth = pts[0][1]
    elif w >= pts[-1][0]:
        depth = min(pts[-1][1] + _WIDE_STEP * (w - pts[-1][0]), _MAX_DEPTH)
    else:
        depth = pts[-1][1]
        for (w0, d0), (w1, d1) in zip(pts, pts[1:]):
            if w0 <= w <= w1:
                depth = d0 + (d1 - d0) * (w - w0) / float(w1 - w0)
                break
    return dict(D=depth, door_w=56.0 if w >= _WIDE_DOOR_FROM else 52.0, bays=int(bays))
