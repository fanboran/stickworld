# -*- coding: utf-8 -*-
"""ground_rules.py —— 首层逐开间开口（`ground`）的摆法规则：块生成器与组合器共用的单一出处。

纯函数、纯数据，不 import bpy（组合器 `compose.py` 在 Blender 之外跑，也要读同一份规则）。
规则的用户有两处：块生成器 `block_openings.check_ground`（不合规抛 `ValueError`）、组合器
`compose.validate` 的规制条（不合规抛 `CompositionError`）。两边规则写两份就会漂：组合器放行的
摆法块生成器不认，变体一路过到 Blender 才被拒（`docs/技术/架构/建筑管线/块组合装配器.md` §2.1
`ground` 字段、§四「规制」条）。

判定规则（`violation` 返回空串即合规，否则是给人看的原因）
    1. 长度等于开间数；
    2. 每个元素在 `GROUND_KINDS` 里；
    3. 大门至多一座、可落任意开间；门宽取 `gate_width`，下限 `GATE_W_MIN` 要放得进所在开间；
    4. 敞口（stall）整面开与混排开都合规——每个敞口开间是一整开间洞（勒脚顶到檐枋底），
       开间之内由前柱 / 柜台 / 檐枋构成店面。
"""

#: 1 格 = 32 px（Godot 侧 PlacementGrid.CELL_SIZE；与 `buildings.CELL` / `block.CELL` 同源）
CELL_PX = 32.0

#: 首层逐开间开口的种类（`ground` 列表的合法元素）
GROUND_KINDS = ("door", "win", "forge", "gate", "stall", "blank")

#: 大门门宽：按整块宽取式的上下限（px），与所在开间两侧各留的墙垛（px）
GATE_W_MIN = 110.0
GATE_W_MAX = 168.0
GATE_BAY_MARGIN = 24.0


def gate_width(block_px, bay_px):
    """大门门宽（px）：按整块宽取的既有口径，再夹进所在开间（两侧各留 `GATE_BAY_MARGIN`）。

    按整块宽取是为了让大门压得住立面；偏置到非正中开间时开间可能比整块窄，门再宽就会
    压到邻间的窗——所以还要按本开间收窄。开间窄到放不下下限时由 `violation` 报错。
    """
    return min(max(GATE_W_MIN, min(block_px * 0.58, GATE_W_MAX)),
               bay_px - GATE_BAY_MARGIN)


def violation(ground, bays, bay_px):
    """首层摆法合规性：空串 = 合规，否则一句原因（不静默降级成别的开口）。"""
    if bays < 1:
        raise ValueError("块的开间数必须 ≥ 1，收到 %d" % bays)
    if len(ground) != bays:
        return "ground 长度 %d 必须等于开间数 %d" % (len(ground), bays)
    bad = [g for g in ground if g not in GROUND_KINDS]
    if bad:
        return "未知首层开口: %s" % bad
    n_gate = ground.count("gate")
    if n_gate > 1:
        return "大门至多一座，收到 %d 座" % n_gate
    if n_gate and bay_px - GATE_BAY_MARGIN < GATE_W_MIN:
        return ("大门开间太窄：开间宽 %.0f px 留出两侧各 %.0f px 墙垛后，放不下门宽下限 %.0f"
                % (bay_px, GATE_BAY_MARGIN, GATE_W_MIN))
    return ""
